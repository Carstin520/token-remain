#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
PRODUCT_NAME="UsageDock"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
INSTALL_DIR="${USAGEDOCK_INSTALL_DIR:-/Users/jamesli/Applications}"
BROADCAST_BASE_URL="${TOKENREMAIN_BROADCAST_BASE_URL:-https://api.tokenremain.com}"
# A stable signature lets macOS retain the user's "Always Allow" choice for
# the Claude Code keychain item across UsageDock rebuilds.
SIGNING_IDENTITY="${USAGEDOCK_SIGNING_IDENTITY:-}"

# Future CloudKit distribution is deliberately opt-in. Normal local builds keep
# their Apple Development signing behavior and receive no CloudKit entitlement.
# To produce a profile-backed sync build, set all of:
#   USAGEDOCK_SYNC_RELEASE=1
#   USAGEDOCK_SYNC_PROVISIONING_PROFILE=/absolute/path/to/profile.provisionprofile
#   USAGEDOCK_SYNC_SIGNING_IDENTITY=<certificate SHA-1 or unambiguous common name>
#   USAGEDOCK_SYNC_ICLOUD_ENVIRONMENT=Production   # optional when profile type is unambiguous
# An Apple Development identity is also accepted for a profile-backed development
# build, but only a Developer ID identity receives a signing timestamp.
SYNC_RELEASE_MODE="${USAGEDOCK_SYNC_RELEASE:-0}"
SYNC_PROVISIONING_PROFILE="${USAGEDOCK_SYNC_PROVISIONING_PROFILE:-}"
SYNC_SIGNING_IDENTITY="${USAGEDOCK_SYNC_SIGNING_IDENTITY:-}"
SYNC_REQUESTED_ICLOUD_ENVIRONMENT="${USAGEDOCK_SYNC_ICLOUD_ENVIRONMENT:-}"
SYNC_ENTITLEMENTS_TEMPLATE="$ROOT_DIR/Resources/UsageDockSync.entitlements"
SYNC_WORK_DIR=""
SYNC_RESOLVED_ENTITLEMENTS=""
SYNC_EXPECTED_KEYCHAIN_GROUP=""
SYNC_EXPECTED_APPLICATION_IDENTIFIER=""
SYNC_EXPECTED_TEAM_IDENTIFIER=""
SYNC_EXPECTED_ICLOUD_ENVIRONMENT=""
SYNC_EXPECTED_APNS_ENVIRONMENT=""
SYNC_EXPECTED_GET_TASK_ALLOW="false"
SIGNING_COMMON_NAME=""
ARCHIVE_DIR="${USAGEDOCK_ARCHIVE_DIR:-$ROOT_DIR/dist-release}"

# A non-sync development build must never replace or stop the production sync
# app. It gets its own bundle, bundle identifier, executable/process name, and
# installed path. Only a profile-backed sync build may target TokenRemain.app.
if [[ "$SYNC_RELEASE_MODE" == "1" ]]; then
  APP_NAME="TokenRemain"
  EXECUTABLE_NAME="UsageDock"
  BUNDLE_ID="com.jamesli.usagedock"
  LEGACY_INSTALLED_APPS=(
    "$INSTALL_DIR/UsageDock.app"
    "$INSTALL_DIR/Token Remain.app"
  )
else
  # A second development line (1.5 beside the 1.4.x Dev build) installs next
  # to the default Dev app under its own name, bundle identifier and process
  # name, so neither build's pre-build stop or install replaces the other.
  APP_NAME="${USAGEDOCK_DEV_APP_NAME:-TokenRemain Dev}"
  EXECUTABLE_NAME="${USAGEDOCK_DEV_EXECUTABLE:-UsageDockDev}"
  BUNDLE_ID="${USAGEDOCK_DEV_BUNDLE_ID:-com.jamesli.usagedock.dev}"
  if [[ "$BUNDLE_ID" != com.jamesli.usagedock.dev* \
    || "$EXECUTABLE_NAME" == "UsageDock" || "$APP_NAME" == "TokenRemain" ]]; then
    echo "A development variant must keep a .dev bundle identifier and non-production names." >&2
    exit 1
  fi
  if [[ "$APP_NAME" != "TokenRemain Dev" \
    && ( "$EXECUTABLE_NAME" == "UsageDockDev" || "$BUNDLE_ID" == "com.jamesli.usagedock.dev" ) ]]; then
    echo "A development variant needs its own executable and bundle identifier as well as its own name." >&2
    exit 1
  fi
  LEGACY_INSTALLED_APPS=(
    "$INSTALL_DIR/UsageDock Dev.app"
  )
fi
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
INSTALLED_APP="$INSTALL_DIR/$APP_NAME.app"
STABLE_SYNC_APP="$INSTALL_DIR/TokenRemain.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
APP_RESOURCES="$APP_CONTENTS/Resources"
APP_FRAMEWORKS="$APP_CONTENTS/Frameworks"
APP_HELPERS="$APP_CONTENTS/Helpers"
APP_BINARY="$APP_MACOS/$EXECUTABLE_NAME"
# The shipped executable is stripped, so the only way to symbolicate a crash
# report is the archived companion dSYM. It sits beside the bundle rather than
# inside it: shipping 47 MB of DWARF to every user would defeat the strip.
APP_DSYM="$DIST_DIR/$APP_NAME.app.dSYM"
CCUSAGE_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :TokenRemainBundledCCUsageVersion' "$ROOT_DIR/Resources/Info.plist")"
CCUSAGE_RELATIVE_PATH="$CCUSAGE_VERSION/darwin-universal/ccusage"
CCUSAGE_SOURCE="$ROOT_DIR/Vendor/ccusage/$CCUSAGE_RELATIVE_PATH"
CCUSAGE_LICENSE="$ROOT_DIR/Vendor/ccusage/LICENSE"
CCUSAGE_CHECKSUM_FILE="$ROOT_DIR/Vendor/ccusage/SHA256"
CCUSAGE_EXPECTED_SHA256="$(/usr/bin/awk -v path="$CCUSAGE_RELATIVE_PATH" '$2 == path { print $1 }' "$CCUSAGE_CHECKSUM_FILE")"
CCUSAGE_HELPER="$APP_HELPERS/ccusage"

resolve_signing_common_name() {
  local selector="$1"
  local matches match_count
  matches="$(/usr/bin/security find-identity -v -p codesigning 2>/dev/null \
    | /usr/bin/grep -F -- "$selector" || true)"
  match_count="$(printf '%s\n' "$matches" | /usr/bin/sed '/^[[:space:]]*$/d' \
    | /usr/bin/wc -l | /usr/bin/tr -d '[:space:]')"
  if [[ "$match_count" != "1" ]]; then
    echo "Signing identity selector must match exactly one valid identity; use its SHA-1 when common names are duplicated." >&2
    return 1
  fi
  printf '%s\n' "$matches" | /usr/bin/sed -n 's/.*"\(.*\)".*/\1/p'
}

cleanup_build_artifacts() {
  if [[ -n "$SYNC_WORK_DIR" && -d "$SYNC_WORK_DIR" ]]; then
    rm -rf "$SYNC_WORK_DIR"
  fi
  # The staged bundle is only an intermediate. Keeping it under `dist/`
  # registers a second TokenRemain with LaunchServices and Developer Tools.
  # The signed installed copy under ~/Applications is the sole runnable app.
  if [[ -d "$APP_BUNDLE" ]]; then
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
      -u "$APP_BUNDLE" >/dev/null 2>&1 || true
    rm -rf "$APP_BUNDLE"
  fi
}
trap cleanup_build_artifacts EXIT

if [[ "$SYNC_RELEASE_MODE" != "0" && "$SYNC_RELEASE_MODE" != "1" ]]; then
  echo "USAGEDOCK_SYNC_RELEASE must be 0 or 1." >&2
  exit 2
fi
if [[ "$MODE" == "--archive" || "$MODE" == "archive" ]]; then
  if [[ "$SYNC_RELEASE_MODE" != "1" ]]; then
    echo "Archive mode requires USAGEDOCK_SYNC_RELEASE=1." >&2
    exit 2
  fi
  if [[ "$SYNC_REQUESTED_ICLOUD_ENVIRONMENT" != "Production" ]]; then
    echo "Archive mode requires USAGEDOCK_SYNC_ICLOUD_ENVIRONMENT=Production." >&2
    exit 2
  fi
fi
if [[ "$SYNC_RELEASE_MODE" == "0" \
  && ( -n "$SYNC_PROVISIONING_PROFILE" \
    || -n "$SYNC_SIGNING_IDENTITY" \
    || -n "$SYNC_REQUESTED_ICLOUD_ENVIRONMENT" ) ]]; then
  echo "Set USAGEDOCK_SYNC_RELEASE=1 to use sync signing or CloudKit environment options." >&2
  exit 2
fi
if [[ -n "$SYNC_REQUESTED_ICLOUD_ENVIRONMENT" \
  && "$SYNC_REQUESTED_ICLOUD_ENVIRONMENT" != "Development" \
  && "$SYNC_REQUESTED_ICLOUD_ENVIRONMENT" != "Production" ]]; then
  echo "USAGEDOCK_SYNC_ICLOUD_ENVIRONMENT must be Development or Production." >&2
  exit 2
fi

prepare_sync_signing() {
  if [[ ! -r "$SYNC_PROVISIONING_PROFILE" ]]; then
    echo "USAGEDOCK_SYNC_PROVISIONING_PROFILE must name a readable macOS provisioning profile." >&2
    exit 1
  fi
  if [[ -z "$SYNC_SIGNING_IDENTITY" ]]; then
    echo "USAGEDOCK_SYNC_SIGNING_IDENTITY is required when USAGEDOCK_SYNC_RELEASE=1." >&2
    exit 1
  fi
  SIGNING_COMMON_NAME="$(resolve_signing_common_name "$SYNC_SIGNING_IDENTITY")"
  if [[ -z "$SIGNING_COMMON_NAME" ]]; then
    echo "Could not resolve the requested signing identity." >&2
    exit 1
  fi
  if [[ ! -r "$SYNC_ENTITLEMENTS_TEMPLATE" ]]; then
    echo "Missing sync entitlement template: $SYNC_ENTITLEMENTS_TEMPLATE" >&2
    exit 1
  fi

  SYNC_WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/usagedock-sync.XXXXXX")"
  local profile_plist="$SYNC_WORK_DIR/profile.plist"
  if ! /usr/bin/security cms -D -i "$SYNC_PROVISIONING_PROFILE" > "$profile_plist"; then
    echo "Could not decode the sync provisioning profile." >&2
    exit 1
  fi

  local app_identifier_prefix
  app_identifier_prefix="$(/usr/libexec/PlistBuddy -c 'Print :ApplicationIdentifierPrefix:0' "$profile_plist" 2>/dev/null || true)"
  if [[ -z "$app_identifier_prefix" ]]; then
    echo "The sync provisioning profile has no ApplicationIdentifierPrefix." >&2
    exit 1
  fi
  if [[ "$app_identifier_prefix" != *. ]]; then
    app_identifier_prefix="${app_identifier_prefix}."
  fi

  local profile_container
  profile_container="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.developer.icloud-container-identifiers:0' "$profile_plist" 2>/dev/null || true)"
  if [[ "$profile_container" != "iCloud.com.jamesli.tokenremain" ]]; then
    echo "The sync provisioning profile does not authorize iCloud.com.jamesli.tokenremain." >&2
    exit 1
  fi

  local profile_cloudkit_service
  profile_cloudkit_service="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.developer.icloud-services:0' "$profile_plist" 2>/dev/null || true)"
  if [[ -z "$profile_cloudkit_service" ]]; then
    profile_cloudkit_service="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.developer.icloud-services' "$profile_plist" 2>/dev/null || true)"
  fi
  # Apple may encode this permission as the concrete service or as a wildcard
  # string in a development profile. The signed app still requests only CloudKit.
  if [[ "$profile_cloudkit_service" != "CloudKit" && "$profile_cloudkit_service" != "*" ]]; then
    echo "The sync provisioning profile does not authorize the CloudKit service." >&2
    exit 1
  fi

  local has_development_environment=false
  local has_production_environment=false
  local scalar_environment
  scalar_environment="$(/usr/libexec/PlistBuddy \
    -c 'Print :Entitlements:com.apple.developer.icloud-container-environment' \
    "$profile_plist" 2>/dev/null || true)"
  [[ "$scalar_environment" == "Development" ]] && has_development_environment=true
  [[ "$scalar_environment" == "Production" ]] && has_production_environment=true

  # Development profiles may encode the allowed environments as an array,
  # while Developer ID profiles commonly encode the sole Production value as
  # a scalar string. Accept both Apple-issued representations without
  # weakening the requested-environment check below.
  local environment_index=0
  while true; do
    local profile_environment
    profile_environment="$(/usr/libexec/PlistBuddy \
      -c "Print :Entitlements:com.apple.developer.icloud-container-environment:$environment_index" \
      "$profile_plist" 2>/dev/null || true)"
    [[ -n "$profile_environment" ]] || break
    [[ "$profile_environment" == "Development" ]] && has_development_environment=true
    [[ "$profile_environment" == "Production" ]] && has_production_environment=true
    environment_index=$((environment_index + 1))
  done

  SYNC_EXPECTED_ICLOUD_ENVIRONMENT="$SYNC_REQUESTED_ICLOUD_ENVIRONMENT"
  if [[ -z "$SYNC_EXPECTED_ICLOUD_ENVIRONMENT" ]]; then
    local first_provisioned_device provisions_all_devices
    first_provisioned_device="$(/usr/libexec/PlistBuddy -c 'Print :ProvisionedDevices:0' "$profile_plist" 2>/dev/null || true)"
    provisions_all_devices="$(/usr/libexec/PlistBuddy -c 'Print :ProvisionsAllDevices' "$profile_plist" 2>/dev/null || true)"
    if [[ -n "$first_provisioned_device" ]]; then
      SYNC_EXPECTED_ICLOUD_ENVIRONMENT="Development"
    elif [[ "$provisions_all_devices" == "true" ]]; then
      SYNC_EXPECTED_ICLOUD_ENVIRONMENT="Production"
    else
      echo "Could not infer the CloudKit environment; set USAGEDOCK_SYNC_ICLOUD_ENVIRONMENT explicitly." >&2
      exit 1
    fi
  fi
  if [[ "$SYNC_EXPECTED_ICLOUD_ENVIRONMENT" == "Development" \
    && "$has_development_environment" != "true" ]]; then
    echo "The sync provisioning profile does not authorize CloudKit Development." >&2
    exit 1
  fi
  if [[ "$SYNC_EXPECTED_ICLOUD_ENVIRONMENT" == "Production" \
    && "$has_production_environment" != "true" ]]; then
    echo "The sync provisioning profile does not authorize CloudKit Production." >&2
    exit 1
  fi
  SYNC_EXPECTED_APNS_ENVIRONMENT="$(
    printf '%s' "$SYNC_EXPECTED_ICLOUD_ENVIRONMENT" | /usr/bin/tr '[:upper:]' '[:lower:]'
  )"
  local profile_apns_environment
  profile_apns_environment="$(/usr/libexec/PlistBuddy \
    -c 'Print :Entitlements:com.apple.developer.aps-environment' \
    "$profile_plist" 2>/dev/null || true)"
  if [[ "$profile_apns_environment" != "$SYNC_EXPECTED_APNS_ENVIRONMENT" ]]; then
    echo "The sync provisioning profile does not authorize the required APNs environment." >&2
    exit 1
  fi

  SYNC_EXPECTED_GET_TASK_ALLOW="false"
  if [[ "$SYNC_EXPECTED_ICLOUD_ENVIRONMENT" == "Development" ]]; then
    SYNC_EXPECTED_GET_TASK_ALLOW="true"
    if [[ "$SIGNING_COMMON_NAME" != "Apple Development:"* ]]; then
      echo "CloudKit Development builds require an Apple Development identity." >&2
      exit 1
    fi
  fi
  if [[ "$SYNC_EXPECTED_ICLOUD_ENVIRONMENT" == "Production" \
    && "$SIGNING_COMMON_NAME" != "Developer ID Application:"*"(84397AQ22Y)" ]]; then
    echo "Production website distribution requires a Developer ID Application identity." >&2
    exit 1
  fi

  SYNC_RESOLVED_ENTITLEMENTS="$SYNC_WORK_DIR/UsageDockSync.resolved.entitlements"
  SYNC_EXPECTED_KEYCHAIN_GROUP="${app_identifier_prefix}com.jamesli.tokenremain.sync"
  SYNC_EXPECTED_APPLICATION_IDENTIFIER="${app_identifier_prefix}${BUNDLE_ID}"
  SYNC_EXPECTED_TEAM_IDENTIFIER="${app_identifier_prefix%.}"
  cp "$SYNC_ENTITLEMENTS_TEMPLATE" "$SYNC_RESOLVED_ENTITLEMENTS"
  /usr/libexec/PlistBuddy -c "Set :keychain-access-groups:0 $SYNC_EXPECTED_KEYCHAIN_GROUP" "$SYNC_RESOLVED_ENTITLEMENTS"
  /usr/libexec/PlistBuddy -c "Set :com.apple.application-identifier $SYNC_EXPECTED_APPLICATION_IDENTIFIER" "$SYNC_RESOLVED_ENTITLEMENTS"
  /usr/libexec/PlistBuddy -c "Set :com.apple.developer.team-identifier $SYNC_EXPECTED_TEAM_IDENTIFIER" "$SYNC_RESOLVED_ENTITLEMENTS"
  /usr/libexec/PlistBuddy -c "Set :com.apple.developer.icloud-container-environment $SYNC_EXPECTED_ICLOUD_ENVIRONMENT" "$SYNC_RESOLVED_ENTITLEMENTS"
  /usr/libexec/PlistBuddy -c "Set :com.apple.developer.aps-environment $SYNC_EXPECTED_APNS_ENVIRONMENT" "$SYNC_RESOLVED_ENTITLEMENTS"
  if [[ "$SYNC_EXPECTED_GET_TASK_ALLOW" == "true" ]]; then
    /usr/libexec/PlistBuddy -c 'Set :com.apple.security.get-task-allow true' "$SYNC_RESOLVED_ENTITLEMENTS"
  else
    /usr/libexec/PlistBuddy -c 'Delete :com.apple.security.get-task-allow' "$SYNC_RESOLVED_ENTITLEMENTS" 2>/dev/null || true
  fi
}

verify_sync_signature() {
  local signed_app="$1"
  local final_entitlements="$SYNC_WORK_DIR/final-entitlements.plist"
  /usr/bin/codesign --verify --deep --strict "$signed_app"
  /usr/bin/codesign -d --entitlements :- "$signed_app/Contents/MacOS/$EXECUTABLE_NAME" > "$final_entitlements" 2>/dev/null

  local container environment apns_environment service keychain_group application_identifier team_identifier get_task_allow
  container="$(/usr/libexec/PlistBuddy -c 'Print :com.apple.developer.icloud-container-identifiers:0' "$final_entitlements" 2>/dev/null || true)"
  environment="$(/usr/libexec/PlistBuddy -c 'Print :com.apple.developer.icloud-container-environment' "$final_entitlements" 2>/dev/null || true)"
  apns_environment="$(/usr/libexec/PlistBuddy -c 'Print :com.apple.developer.aps-environment' "$final_entitlements" 2>/dev/null || true)"
  service="$(/usr/libexec/PlistBuddy -c 'Print :com.apple.developer.icloud-services:0' "$final_entitlements" 2>/dev/null || true)"
  keychain_group="$(/usr/libexec/PlistBuddy -c 'Print :keychain-access-groups:0' "$final_entitlements" 2>/dev/null || true)"
  application_identifier="$(/usr/libexec/PlistBuddy -c 'Print :com.apple.application-identifier' "$final_entitlements" 2>/dev/null || true)"
  team_identifier="$(/usr/libexec/PlistBuddy -c 'Print :com.apple.developer.team-identifier' "$final_entitlements" 2>/dev/null || true)"
  get_task_allow="$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.get-task-allow' "$final_entitlements" 2>/dev/null || true)"
  if [[ "$container" != "iCloud.com.jamesli.tokenremain" \
    || "$environment" != "$SYNC_EXPECTED_ICLOUD_ENVIRONMENT" \
    || "$apns_environment" != "$SYNC_EXPECTED_APNS_ENVIRONMENT" \
    || "$service" != "CloudKit" \
    || "$keychain_group" != "$SYNC_EXPECTED_KEYCHAIN_GROUP" \
    || "$application_identifier" != "$SYNC_EXPECTED_APPLICATION_IDENTIFIER" \
    || "$team_identifier" != "$SYNC_EXPECTED_TEAM_IDENTIFIER" ]]; then
    echo "Final sync signature is missing a required CloudKit or shared-keychain entitlement." >&2
    exit 1
  fi
  if [[ "$SYNC_EXPECTED_GET_TASK_ALLOW" == "true" && "$get_task_allow" != "true" ]]; then
    echo "Development sync signature is missing get-task-allow from its profile." >&2
    exit 1
  fi
  if [[ "$SYNC_EXPECTED_GET_TASK_ALLOW" == "false" && "$get_task_allow" == "true" ]]; then
    echo "Production sync signature unexpectedly grants get-task-allow." >&2
    exit 1
  fi
  if /usr/libexec/PlistBuddy -c 'Print :com.apple.security.app-sandbox' "$final_entitlements" >/dev/null 2>&1 \
    || /usr/libexec/PlistBuddy -c 'Print :com.apple.security.application-groups' "$final_entitlements" >/dev/null 2>&1; then
    echo "Final sync signature unexpectedly grants App Sandbox or an App Group." >&2
    exit 1
  fi
  if [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$signed_app/Contents/Info.plist")" != "$BUNDLE_ID" \
    || "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$signed_app/Contents/Info.plist")" != "$EXECUTABLE_NAME" ]]; then
    echo "Final sync bundle has the wrong identifier or executable." >&2
    exit 1
  fi
  if ! /usr/bin/grep -aFq 'iCloud.com.jamesli.tokenremain' "$signed_app/Contents/MacOS/$EXECUTABLE_NAME" \
    || ! /usr/bin/grep -aFq 'Private sync source upload succeeded' "$signed_app/Contents/MacOS/$EXECUTABLE_NAME"; then
    echo "Final sync binary was built without the private CloudKit transport." >&2
    exit 1
  fi
}

verify_development_isolation() {
  local signed_app="$1"
  local entitlements
  if [[ "$INSTALLED_APP" == "$STABLE_SYNC_APP" ]]; then
    echo "A non-sync development build cannot target the stable sync app." >&2
    exit 1
  fi
  /usr/bin/codesign --verify --deep --strict "$signed_app"
  if [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$signed_app/Contents/Info.plist")" != "$BUNDLE_ID" \
    || "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$signed_app/Contents/Info.plist")" != "$EXECUTABLE_NAME" ]]; then
    echo "Development bundle isolation metadata is invalid." >&2
    exit 1
  fi
  entitlements="$(/usr/bin/codesign -d --entitlements :- "$signed_app" 2>/dev/null || true)"
  if [[ "$entitlements" == *"com.apple.developer.icloud-container-identifiers"* \
    || "$entitlements" == *"84397AQ22Y.com.jamesli.tokenremain.sync"* ]]; then
    echo "Development-only bundle unexpectedly carries production sync entitlements." >&2
    exit 1
  fi
}

sign_embedded_sparkle() {
  local framework="$APP_FRAMEWORKS/Sparkle.framework"
  local framework_version="$framework/Versions/B"
  local timestamp_option="--timestamp=none"

  [[ -d "$framework" ]] || {
    echo "The packaged application is missing Sparkle.framework." >&2
    exit 1
  }
  if [[ "$SIGNING_COMMON_NAME" == "Developer ID Application:"* ]]; then
    timestamp_option="--timestamp"
  fi

  # Sparkle's helpers have different entitlement requirements. Sign them
  # individually, from the innermost services out, exactly as Sparkle's
  # distribution guidance requires; do not use codesign --deep for mutation.
  /usr/bin/codesign --force --sign "$SIGNING_IDENTITY" --options runtime "$timestamp_option" \
    "$framework_version/XPCServices/Installer.xpc"
  /usr/bin/codesign --force --sign "$SIGNING_IDENTITY" --options runtime "$timestamp_option" \
    --preserve-metadata=entitlements \
    "$framework_version/XPCServices/Downloader.xpc"
  /usr/bin/codesign --force --sign "$SIGNING_IDENTITY" --options runtime "$timestamp_option" \
    "$framework_version/Autoupdate"
  /usr/bin/codesign --force --sign "$SIGNING_IDENTITY" --options runtime "$timestamp_option" \
    "$framework_version/Updater.app"
  /usr/bin/codesign --force --sign "$SIGNING_IDENTITY" --options runtime "$timestamp_option" \
    "$framework"
}

sign_embedded_ccusage() {
  local timestamp_option="--timestamp=none"

  [[ -x "$CCUSAGE_HELPER" ]] || {
    echo "The packaged application is missing its bundled ccusage helper." >&2
    exit 1
  }
  if [[ "$SIGNING_COMMON_NAME" == "Developer ID Application:"* ]]; then
    timestamp_option="--timestamp"
  fi
  /usr/bin/codesign --force --sign "$SIGNING_IDENTITY" --options runtime "$timestamp_option" \
    "$CCUSAGE_HELPER"
}

sign_outer_bundle() {
  local entitlements_path="${1:-}"
  local signing_options=(--force --sign "$SIGNING_IDENTITY")

  # Developer ID distribution requires both Hardened Runtime and a secure
  # timestamp. Decide from the resolved certificate common name so an explicit
  # SHA-1 selector cannot silently fall back to development signing behavior.
  if [[ "$SIGNING_COMMON_NAME" == "Developer ID Application:"* ]]; then
    signing_options+=(--options runtime --timestamp)
  else
    signing_options+=(--timestamp=none)
  fi
  if [[ -n "$entitlements_path" ]]; then
    signing_options+=(--entitlements "$entitlements_path")
  fi
  /usr/bin/codesign "${signing_options[@]}" "$APP_BUNDLE"
}

verify_embedded_sparkle() {
  local signed_app="$1"
  local executable="$signed_app/Contents/MacOS/$EXECUTABLE_NAME"
  local framework="$signed_app/Contents/Frameworks/Sparkle.framework"
  local framework_version="$framework/Versions/B"

  [[ -d "$framework" ]] || {
    echo "Signed application is missing Sparkle.framework." >&2
    exit 1
  }
  # Universal Mach-O output is large enough that grep -q can close the pipe
  # before otool finishes; with pipefail that looks like a false verification
  # failure. Read the complete output while discarding matching lines instead.
  /usr/bin/otool -L "$executable" \
    | /usr/bin/grep -F '@rpath/Sparkle.framework/Versions/B/Sparkle' >/dev/null
  /usr/bin/otool -l "$executable" \
    | /usr/bin/grep -F '@executable_path/../Frameworks' >/dev/null
  for universal_executable in \
    "$framework_version/Sparkle" \
    "$framework_version/Autoupdate" \
    "$framework_version/Updater.app/Contents/MacOS/Updater" \
    "$framework_version/XPCServices/Installer.xpc/Contents/MacOS/Installer" \
    "$framework_version/XPCServices/Downloader.xpc/Contents/MacOS/Downloader"; do
    { /usr/bin/lipo "$universal_executable" -verify_arch arm64 && /usr/bin/lipo "$universal_executable" -verify_arch x86_64; } || {
      echo "Sparkle contains a non-universal executable: $universal_executable" >&2
      exit 1
    }
  done
  /usr/bin/codesign --verify --strict "$framework_version/XPCServices/Installer.xpc"
  /usr/bin/codesign --verify --strict "$framework_version/XPCServices/Downloader.xpc"
  /usr/bin/codesign --verify --strict "$framework_version/Autoupdate"
  /usr/bin/codesign --verify --strict "$framework_version/Updater.app"
  /usr/bin/codesign --verify --strict "$framework"
}

verify_embedded_ccusage() {
  local signed_app="$1"
  local helper="$signed_app/Contents/Helpers/ccusage"
  local version

  [[ -x "$helper" ]] || {
    echo "Signed application is missing its bundled ccusage helper." >&2
    exit 1
  }
  { /usr/bin/lipo "$helper" -verify_arch arm64 && /usr/bin/lipo "$helper" -verify_arch x86_64; } || {
    echo "Signed application contains a non-universal ccusage helper." >&2
    exit 1
  }
  /usr/bin/codesign --verify --strict "$helper"
  version="$("$helper" --version)"
  [[ "$version" == "ccusage $CCUSAGE_VERSION" ]] || {
    echo "Signed application contains unexpected ccusage version: $version" >&2
    exit 1
  }
}

# Guards the download-size contract. A regression here is invisible in QA —
# the app behaves identically, it is just megabytes larger — so assert it.
verify_bundle_payload() {
  local signed_app="$1"
  local stray_svg
  stray_svg="$(/usr/bin/find "$signed_app/Contents/Resources" -name '*.svg' -print -quit)"
  [[ -z "$stray_svg" ]] || {
    echo "Bundle ships SVG regeneration sources that nothing loads: $stray_svg" >&2
    exit 1
  }
  for artwork in "$signed_app/Contents/Resources/TokenRemainHeadStates"/*.png \
    "$signed_app/Contents/Resources/TokenRemainFullBodyStates"/*.png; do
    local width
    width="$(/usr/bin/sips -g pixelWidth "$artwork" | /usr/bin/awk '/pixelWidth/ { print $2 }')"
    (( width <= 256 )) || {
      echo "Mascot artwork exceeds its 256px maximum consumer: $artwork is ${width}px." >&2
      exit 1
    }
  done
  if [[ "$SYNC_RELEASE_MODE" == "1" ]]; then
    # `strip -S` removes the debug stabs; their presence means the strip was
    # skipped and the executable carries ~7 MB of DWARF per architecture.
    local stabs
    stabs="$(/usr/bin/nm -arch arm64 -a "$signed_app/Contents/MacOS/$EXECUTABLE_NAME" 2>/dev/null \
      | /usr/bin/grep -c ' OSO ' || true)"
    (( stabs == 0 )) || {
      echo "Release executable still carries $stabs debug symbol entries; the strip did not run." >&2
      exit 1
    }
  fi
}

verify_bundle_for_mode() {
  local signed_app="$1"
  { /usr/bin/lipo "$signed_app/Contents/MacOS/$EXECUTABLE_NAME" -verify_arch arm64 && /usr/bin/lipo "$signed_app/Contents/MacOS/$EXECUTABLE_NAME" -verify_arch x86_64; } || {
    echo "Signed application executable is not universal." >&2
    exit 1
  }
  verify_bundle_payload "$signed_app"
  verify_embedded_sparkle "$signed_app"
  verify_embedded_ccusage "$signed_app"
  if [[ "$SYNC_RELEASE_MODE" == "1" ]]; then
    verify_sync_signature "$signed_app"
  else
    verify_development_isolation "$signed_app"
  fi
}

if [[ "$MODE" == "--print-install-contract" || "$MODE" == "print-install-contract" ]]; then
  printf 'sync_release=%s\napp_name=%s\nexecutable=%s\nbundle_id=%s\ninstalled_app=%s\nstable_sync_app=%s\n' \
    "$SYNC_RELEASE_MODE" "$APP_NAME" "$EXECUTABLE_NAME" "$BUNDLE_ID" "$INSTALLED_APP" "$STABLE_SYNC_APP"
  exit 0
fi

if [[ "$MODE" != "--archive" && "$MODE" != "archive" ]]; then
  pkill -x "$EXECUTABLE_NAME" >/dev/null 2>&1 || true
fi
cd "$ROOT_DIR"
SWIFT_BUILD_ARGS=(--product "$PRODUCT_NAME" --arch arm64 --arch x86_64)
if [[ "$MODE" == "--package" ]]; then
  SWIFT_BUILD_ARGS+=(--configuration release)
fi
if [[ "$SYNC_RELEASE_MODE" == "1" ]]; then
  SWIFT_BUILD_ARGS+=(--configuration release)
  SWIFT_BUILD_ARGS+=(-Xswiftc -DTOKENREMAIN_CLOUD_SYNC)
fi
swift build "${SWIFT_BUILD_ARGS[@]}"
BUILD_DIR="$(swift build "${SWIFT_BUILD_ARGS[@]}" --show-bin-path)"
BUILD_BINARY="$BUILD_DIR/$PRODUCT_NAME"
BUILD_SPARKLE_FRAMEWORK="$BUILD_DIR/Sparkle.framework"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_MACOS" "$APP_RESOURCES" "$APP_FRAMEWORKS" "$APP_HELPERS"
cp "$BUILD_BINARY" "$APP_BINARY"
# A release executable carries ~7 MB of symbol table per architecture, which is
# larger than its own __TEXT. Archive the DWARF first, verify it describes the
# binary we are about to ship, then strip. Development builds keep their
# symbols so lldb still works against a locally built app.
if [[ "$SYNC_RELEASE_MODE" == "1" ]]; then
  [[ -d "$BUILD_DIR/$PRODUCT_NAME.dSYM" ]] || {
    echo "Release build produced no $PRODUCT_NAME.dSYM; refusing to ship an unsymbolicatable binary." >&2
    exit 1
  }
  rm -rf "$APP_DSYM"
  /usr/bin/ditto "$BUILD_DIR/$PRODUCT_NAME.dSYM" "$APP_DSYM"
  # A stale dSYM symbolicates to the wrong source lines, which is worse than no
  # dSYM at all. Match the Mach-O UUIDs before trusting the archive.
  binary_uuids="$(/usr/bin/dwarfdump --uuid "$APP_BINARY" | /usr/bin/awk '{ print $2 }' | /usr/bin/sort)"
  dsym_uuids="$(/usr/bin/dwarfdump --uuid "$APP_DSYM" | /usr/bin/awk '{ print $2 }' | /usr/bin/sort)"
  [[ "$binary_uuids" == "$dsym_uuids" ]] || {
    echo "Archived dSYM does not match the built executable; refusing to strip." >&2
    exit 1
  }
  /usr/bin/strip -S -x "$APP_BINARY"
  { /usr/bin/lipo "$APP_BINARY" -verify_arch arm64 && /usr/bin/lipo "$APP_BINARY" -verify_arch x86_64; } || {
    echo "Stripping produced a non-universal executable." >&2
    exit 1
  }
fi
/usr/bin/ditto "$BUILD_SPARKLE_FRAMEWORK" "$APP_FRAMEWORKS/Sparkle.framework"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_CONTENTS/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleExecutable $EXECUTABLE_NAME" "$APP_CONTENTS/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$APP_CONTENTS/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleName $APP_NAME" "$APP_CONTENTS/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $APP_NAME" "$APP_CONTENTS/Info.plist"
if [[ -n "$BROADCAST_BASE_URL" ]]; then
  if [[ "$BROADCAST_BASE_URL" != https://* && "$BROADCAST_BASE_URL" != http://localhost* \
    && "$BROADCAST_BASE_URL" != http://127.0.0.1* ]]; then
    echo "TOKENREMAIN_BROADCAST_BASE_URL must use HTTPS (localhost HTTP is allowed for development)." >&2
    exit 2
  fi
  /usr/libexec/PlistBuddy \
    -c "Add :TokenRemainBroadcastBaseURL string $BROADCAST_BASE_URL" \
    "$APP_CONTENTS/Info.plist"
fi
cp "$ROOT_DIR/Sources/UsageDock/Resources/claude.png" "$APP_RESOURCES/claude.png"
# Model-vendor marks on multi-vendor pool rows (ModelVendorIcon).
cp "$ROOT_DIR/Sources/UsageDock/Resources/openai.png" "$APP_RESOURCES/openai.png"
# BrandIcon only ever resolves `withExtension: "png"`. The SVGs beside them are
# the regeneration sources described in ProviderIcons/README.md and stay in the
# repository, but shipping them to users is dead weight.
# `--delete-excluded` rather than plain `--delete`: rsync treats an excluded
# file as protected on the receiver, so `--delete` alone would leave stale SVGs
# behind in any destination that already had them.
mkdir -p "$APP_RESOURCES/ProviderIcons"
/usr/bin/rsync -a --delete --delete-excluded --exclude='*.svg' --exclude='README.md' \
  "$ROOT_DIR/Sources/UsageDock/Resources/ProviderIcons/" "$APP_RESOURCES/ProviderIcons/"
cp "$ROOT_DIR/Sources/UsageDock/Resources/TokenRemain.icns" "$APP_RESOURCES/TokenRemain.icns"
# macOS 26+ draws the Icon Composer icon; a release must never ship without it.
if [[ "$SYNC_RELEASE_MODE" == "1" ]]; then
  "$ROOT_DIR/script/compile_app_icon.sh" "$APP_RESOURCES" --required
else
  "$ROOT_DIR/script/compile_app_icon.sh" "$APP_RESOURCES"
fi
cp -R "$ROOT_DIR/Sources/UsageDock/Resources/TokenRemainHeadStates" "$APP_RESOURCES/"
cp -R "$ROOT_DIR/Sources/UsageDock/Resources/TokenRemainFullBodyStates" "$APP_RESOURCES/"
[[ -x "$CCUSAGE_SOURCE" ]] || {
  echo "Missing executable vendored ccusage $CCUSAGE_VERSION helper." >&2
  exit 1
}
[[ -r "$CCUSAGE_LICENSE" ]] || {
  echo "Missing vendored ccusage MIT license." >&2
  exit 1
}
[[ "$CCUSAGE_EXPECTED_SHA256" =~ ^[0-9a-f]{64}$ ]] || {
  echo "Missing universal ccusage checksum entry." >&2
  exit 1
}
CCUSAGE_ACTUAL_SHA256="$(/usr/bin/shasum -a 256 "$CCUSAGE_SOURCE" | /usr/bin/awk '{print $1}')"
[[ "$CCUSAGE_ACTUAL_SHA256" == "$CCUSAGE_EXPECTED_SHA256" ]] || {
  echo "Vendored ccusage checksum mismatch." >&2
  exit 1
}
cp "$CCUSAGE_SOURCE" "$CCUSAGE_HELPER"
chmod +x "$CCUSAGE_HELPER"
mkdir -p "$APP_RESOURCES/ThirdPartyLicenses"
cp "$CCUSAGE_LICENSE" "$APP_RESOURCES/ThirdPartyLicenses/ccusage.txt"
# Localized strings live in the app bundle so SwiftUI and NSLocalizedString
# automatically follow the system language or the per-app macOS language.
for localization in "$ROOT_DIR/Sources/UsageDock/Localization/"*.lproj; do
  cp -R "$localization" "$APP_RESOURCES/"
done
chmod +x "$APP_BINARY"

if [[ "$SYNC_RELEASE_MODE" == "1" ]]; then
  prepare_sync_signing
  SIGNING_IDENTITY="$SYNC_SIGNING_IDENTITY"
else
  if [[ -z "$SIGNING_IDENTITY" ]]; then
    SIGNING_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
      | sed -n 's/.*"\(Apple Development:.*\)"/\1/p' \
      | head -n 1)"
  fi
  if [[ -z "$SIGNING_IDENTITY" ]]; then
    echo "TokenRemain needs an Apple Development signing identity to preserve Keychain approval." >&2
    exit 1
  fi
  # "-" is ad-hoc signing for machines without a certificate (CI, --package).
  # macOS then asks for Keychain approval again after every rebuild.
  if [[ "$SIGNING_IDENTITY" != "-" ]]; then
    SIGNING_COMMON_NAME="$(resolve_signing_common_name "$SIGNING_IDENTITY")"
    if [[ -z "$SIGNING_COMMON_NAME" ]]; then
      echo "Could not resolve the requested signing identity." >&2
      exit 1
    fi
  fi
fi
# Finder/File Provider metadata can be copied onto a local bundle and invalidate
# its resource seal. These are metadata only; the signed app never relies on them.
for attribute in com.apple.FinderInfo com.apple.fileprovider.fpfs#P com.apple.macl com.apple.provenance com.apple.quarantine; do
  /usr/bin/xattr -dr "$attribute" "$APP_BUNDLE" 2>/dev/null || true
done
if [[ "$SYNC_RELEASE_MODE" == "1" ]]; then
  cp "$SYNC_PROVISIONING_PROFILE" "$APP_CONTENTS/embedded.provisionprofile"
  # Browser-downloaded profiles carry quarantine metadata. If it is copied into
  # the locally built bundle, Gatekeeper treats this development app as an
  # internet-distributed, unnotarized app and kills it before main() runs.
  /usr/bin/xattr -c "$APP_CONTENTS/embedded.provisionprofile" 2>/dev/null || true
  sign_embedded_ccusage
  sign_embedded_sparkle
  sign_outer_bundle "$SYNC_RESOLVED_ENTITLEMENTS"
else
  sign_embedded_ccusage
  sign_embedded_sparkle
  sign_outer_bundle
fi
# On File Provider-backed workspaces, codesign itself can cause provenance
# metadata to be re-applied to newly written signature files. Removing it after
# signing does not change the code signature and prevents dyld launch stalls.
/usr/bin/xattr -dr com.apple.provenance "$APP_BUNDLE" 2>/dev/null || true

verify_bundle_for_mode "$APP_BUNDLE"

if [[ "$MODE" == "--archive" || "$MODE" == "archive" ]]; then
  mkdir -p "$ARCHIVE_DIR"
  ARCHIVED_APP="$ARCHIVE_DIR/$APP_NAME.app"
  rm -rf "$ARCHIVED_APP"
  /usr/bin/ditto "$APP_BUNDLE" "$ARCHIVED_APP"
  /usr/bin/codesign --verify --deep --strict "$ARCHIVED_APP"
  verify_sync_signature "$ARCHIVED_APP"
  # Keep the DWARF with the release it describes. Crash reports arrive months
  # later and the build tree is long gone by then.
  if [[ -d "$APP_DSYM" ]]; then
    rm -rf "$ARCHIVE_DIR/$APP_NAME.app.dSYM"
    /usr/bin/ditto "$APP_DSYM" "$ARCHIVE_DIR/$APP_NAME.app.dSYM"
  fi
  printf '%s\n' "$ARCHIVED_APP"
  exit 0
fi

# Run from the stable installed location. LaunchServices can refuse or stall on
# app bundles inside File Provider-backed development folders, while the
# installed path also gives Keychain and notification permissions a stable home.
mkdir -p "$INSTALL_DIR"
INCOMING_APP="$INSTALL_DIR/.${APP_NAME}.incoming.$$"
PREVIOUS_APP="$INSTALL_DIR/.${APP_NAME}.previous.$$"
rm -rf "$INCOMING_APP" "$PREVIOUS_APP"
/usr/bin/ditto "$APP_BUNDLE" "$INCOMING_APP"
for attribute in com.apple.FinderInfo com.apple.fileprovider.fpfs#P com.apple.macl com.apple.provenance com.apple.quarantine; do
  /usr/bin/xattr -dr "$attribute" "$INCOMING_APP" 2>/dev/null || true
done
verify_bundle_for_mode "$INCOMING_APP"
if [[ -e "$INSTALLED_APP" ]]; then
  /bin/mv "$INSTALLED_APP" "$PREVIOUS_APP"
fi
if ! /bin/mv "$INCOMING_APP" "$INSTALLED_APP"; then
  if [[ -e "$PREVIOUS_APP" ]]; then
    /bin/mv "$PREVIOUS_APP" "$INSTALLED_APP"
  fi
  echo "Could not install the verified app; the previous app was restored." >&2
  exit 1
fi
rm -rf "$PREVIOUS_APP"
verify_bundle_for_mode "$INSTALLED_APP"
for legacy_app in "${LEGACY_INSTALLED_APPS[@]}"; do
  rm -rf "$legacy_app"
done

open_app() {
  # LaunchServices may have already restored the login item after the pre-build
  # stop. Reuse that instance so a verified rebuild never creates two competing
  # CloudKit publishers.
  /usr/bin/open "$INSTALLED_APP"
}

case "$MODE" in
  --package)
    # Install into USAGEDOCK_INSTALL_DIR without launching.
    ;;
  run)
    open_app
    ;;
  --debug|debug)
    lldb -- "$INSTALLED_APP/Contents/MacOS/$EXECUTABLE_NAME"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == '$EXECUTABLE_NAME'"
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem == '$BUNDLE_ID'"
    ;;
  --verify|verify)
    open_app
    for _ in {1..20}; do
      # Match the executable name exactly. A full-command-line search can match
      # the build shell itself because its arguments contain the app path,
      # producing a false-positive launch verification.
      if pgrep -x "$EXECUTABLE_NAME" >/dev/null; then
        exit 0
      fi
      sleep 0.5
    done
    echo "$APP_NAME did not remain running after launch." >&2
    exit 1
    ;;
  *)
    echo "usage: $0 [run|--debug|--logs|--telemetry|--verify|--package|--archive]" >&2
    exit 2
    ;;
esac
