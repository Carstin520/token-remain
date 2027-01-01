# Changelog

All notable product changes are recorded here. TokenRemain uses Semantic
Versioning for public releases.

## Unreleased

### Removed

- Remove the AI Feed from the Mac app: the Dashboard page, the Trending card on
  Overview, the menu bar panel's card, its notifications and its network
  requests. The Windows app keeps its feed.

### Changed

- Release the Dashboard, the floating window and, on macOS 14 and 15, the menu
  bar panel when they close, and return freed memory after each background
  refresh. The Dashboard reopens where it was on screen.
- Stay in the menu bar when macOS starts TokenRemain at login, instead of
  opening the Dashboard.

### Fixed

- Stop memory from growing by about 1 MB every half hour while Claude usage is
  read through the Keychain. TokenRemain checked the access rules of Claude
  Code's Keychain item on every refresh, and macOS leaks memory on each check;
  it now checks again only when the item changes.

## 1.5.4 (build 51) — 2026-12-14

### Fixed

- Show Antigravity quota again with Antigravity 2.34 and later. Those versions
  no longer pass their local access token on the command line, so TokenRemain
  reported Antigravity as not detected while it was running. It now reads the
  discovery record Antigravity writes for its own tools.
- Say that Antigravity is running when its quota cannot be read, instead of
  saying it was not detected.
- Read MiniMax quota for Token Plan keys. TokenRemain asks the Token Plan
  endpoint first and falls back to the Coding Plan endpoint, and names the plan
  that answered.
- Leave out a MiniMax window the plan does not limit instead of drawing it as
  a 0% meter.
- Report a network error, not a rejected key, when one MiniMax region cannot
  be reached and the other does not know the key.

### Added

- Read MiniMax Code local usage from its session histories. It appears as
  MiniMax Code in Trends and Data Sources, beside the MiniMax quota.
- Read WorkBuddy local usage from its session transcripts. It appears as
  WorkBuddy in Trends and Data Sources.
- Read DeepSeek Harness local usage through the bundled ccusage helper. It
  appears as DeepSeek Harness in Trends and Data Sources, and new sessions
  refresh local usage.

### Changed

- Update the bundled Universal ccusage helper to 20.1.3 with verified official
  package integrity, architecture and license metadata.

## 1.5.3 (build 50) — 2026-11-23

### Fixed

- Show Claude quota for plans without a five-hour session limit. Verified
  Claude Ultra accounts now report only a weekly limit and a weekly Fable
  limit; TokenRemain showed "Claude usage API returned an unrecognized
  response" for them and now shows those weekly windows.
- Follow whatever usage windows Claude reports. New window lengths, models and
  usage surfaces appear as Claude adds them, and a row TokenRemain cannot
  classify is skipped instead of failing the whole card.
- Name the right source when a claude.ai web session returns usage that cannot
  be read, and wait before retrying instead of asking claude.ai again on every
  refresh.
- Keep one window length in each Quota Trend row, so a plan change no longer
  joins five-hour and weekly readings into one line.

### Changed

- Update the bundled Universal ccusage helper to 20.0.51 with verified official
  package integrity, architecture and license metadata. It also reads Cline
  usage logs, and TokenRemain watches Cline's data directories so new Cline
  activity refreshes local usage.

## 1.5.2 (build 49) — 2026-11-10

### Fixed

- Stop the Dashboard from stuttering when switching pages from the sidebar.
  Figures roll up and bars sweep in when the Dashboard opens, not on every
  page switch, and sidebar rows no longer play a press ripple, so a switch
  takes about a quarter of the CPU time it did in 1.5.1.
- Keep figures in place when Reduce Motion is turned off while a page that
  opened under Reduce Motion is on screen; they no longer drop to zero.

### Changed

- Update the bundled Universal ccusage helper to 20.0.48 with verified official
  package integrity, architecture and license metadata.

## 1.5.1 (build 48) — 2026-11-01

### Added

- Redesign the Dashboard Overview around what runs out first: a summary strip
  (runs out first, lowest remaining quota, today's tokens and estimated cost)
  above one Quota Windows table that lists every official window, most urgent
  first, in two columns on wide windows, with each app's plan badge and data
  source.
- Add an Apps menu to the Daily Usage Trend for adding or removing apps. The
  choice is remembered; tools whose local logs TokenRemain reads stay
  selectable with no recent records, and apps with quota data only are listed
  with the reason they cannot be charted.
- Add motion: press springs, ripples that follow the pointer and elastic
  switches; figures roll and bars sweep in on first open; the menu bar panel
  fades in and out, its height follows expanding cards, and the Dashboard
  fades in when opened from it. All of it follows Reduce Motion.
- Name non-default accounts in small print above their rows in the menu bar
  panel when an app has several accounts.

### Changed

- Quota rows show only the pool and the full window length ("5 hours",
  "Fable · 7 days") in the menu bar panel, its alert banner and Limits cards.
  The data source (for example Claude Web) moves to the Dashboard's small
  print: the Limits card footer, under the app name in Quota Consumption
  Trend, and beside the plan badge on Overview.
- Plan badges on Overview and Limits follow the Subscriptions card.
- Show Claude's renamed plans, Max 5x as Max and Max 20x as Ultra, at the same
  prices; saved price overrides keep working.
- Show AI Feed posts in a narrower centered column instead of the full width,
  and more of each post in Overview's Trending card.
- Use less energy: far fewer background wake-ups while TokenRemain sits in the
  menu bar, and an idle Dashboard no longer redraws for the robot's bounce,
  which now runs on Core Animation.
- Update the bundled Universal ccusage helper to 20.0.46 with verified official
  package integrity, architecture and license metadata.

### Fixed

- Read Grok Bot usage through Cursor's encrypted login after the same one-time
  Keychain approval as Cursor, instead of reporting it as signed out.

## 1.4.7 (build 47) — 2026-10-31

### Fixed

- Stop the Dashboard from freezing with full CPU use and growing memory when
  the Limits page is scrolled. Cards in a row still share one height and show
  their full content; the row heights are now computed in a single layout
  pass instead of being measured and fed back into the grid.

## 1.4.7 (build 46) — 2026-10-30

### Fixed

- Read Cursor 3.27's encrypted login after a one-time Keychain approval
  instead of reporting expired credentials; the encrypted value is never sent
  and only the access token is decrypted.
- Stop an empty "TokenRemain Settings" window from appearing at launch or on
  reopen; Settings in the app menu and Command-comma open the Dashboard.
- Keep the menu-bar popover anchored while widgets expand or collapse,
  removing the up-and-down twitch.
- Show every Limits card's full content and give cards in a row one height,
  instead of clipping cards with three or more quota windows.
- Update the bundled Universal ccusage helper to 20.0.45 with verified official
  package integrity, architecture and license metadata.

## 1.4.7 — 2026-10-30

### Added

- Show monthly subscription costs on the Dashboard, with per-account price and
  plan overrides, employer-paid exclusions, and usage-based tier suggestions.
- Show model-vendor logos and usage details for supported multi-model pools,
  OpenRouter management keys and compatible new-api relay accounts.

### Fixed

- Show the actual Cursor refresh failure instead of a generic login hint;
  distinguish HTTP 403 from expired credentials and reuse a valid same-account
  CLI token when the IDE token has expired, without refreshing credentials.
- Let users choose Cursor Models, Other Models or the lowest remaining pool for
  menu-bar and Dock headlines while retaining all pools on the quota card.
- Label an exhausted quota window as used up rather than about to run out.
- Verify Universal release architectures separately for compatibility with
  Xcode 27's lipo argument parsing.

## 1.4.6 — 2026-10-27

### Added

- Sync sanitized per-tool and per-model usage details to compatible iPhone
  clients, while retaining compatibility with older snapshots and clients.
- Introduce the dot-ring head app icon and a quota meter when one app is selected.

### Improved

- Rerun only the Codex or non-Codex half of local usage collection when its
  inputs change; explicit refreshes still collect both halves.
- Improve Dashboard readability with dark cards on Tinted glass, identify the
  app with the lowest remaining quota, and simplify usage trend visuals.
- Refresh the website with an interactive menu-bar demo, a calmer palette and
  an updated overview of supported providers.

## 1.4.5 — 2026-10-25

### Added

- Reuse supported DeepSeek Harness credentials for the DeepSeek balance card,
  with read-only access and conservative endpoint checks.
- Name Antigravity, Grok Build CLI and ZCode local usage sources consistently.

### Improved

- Reuse recent local usage snapshots when watched logs and configuration are
  unchanged; explicit refreshes still run the bundled helper.
- Release the closed Dashboard view tree, avoid repeated credential reads and
  feed ranking, and reduce redundant private-sync requests and zone writes.
- Batch quota-history writes for up to five minutes and flush on normal
  termination. A crash can lose the latest unsaved history samples; displayed
  quota values remain current. Unchanged sync records deleted elsewhere are
  restored by the existing heartbeat within fifteen minutes.

### Fixed

- Reject unreadable, special and oversized Harness configuration files rather
  than reusing credentials with an uncertain route or blocking a read.
- Update the bundled Universal ccusage helper to 20.0.44 with verified official
  package integrity, architecture and license metadata.

## 1.4.4 (build 42) — 2026-10-15

### Fixed

- Restore the menu-bar layout from before 1.4.4: monospaced numerals and
  appearance-adaptive icons instead of the uniform blue glyphs. Icons are
  slightly larger, centered on the numerals, and the spacing is tighter.
- Use the official Grok Bot and Muse logos.
- Keep Windsurf and Kimi menu-bar marks readable in light and dark appearances, including brand-color mode.

### Added

- Settings › Menu Bar can show each app's original brand colors. Icons are
  monochrome by default and follow the menu bar's light or dark appearance.

## 1.4.4 — 2026-10-15

### Improved

- Unify menu-bar provider icons in blue, normalize visible glyph sizes and align
  them with SF Pro tabular numerals while preserving original brand colors elsewhere.

### Added

- Query prepaid CNY API balances with ordinary BigModel keys using the explicit
  China / API Balance option, independently of GLM Coding Plan subscriptions.
  Multi-account credentials can select the same mode with `queryMode: "balance"`.

### Added

- Desktop integrations for Grok Bot, Muse, Muse Code, Amp, Factory and Augment,
  with a shared browser Cookie guide and expired-session reminders.
- Optional Cursor model usage details for the current billing cycle.
- Remove apps from Account Management while retaining saved accounts and keys.

### Fixed

- Keep Antigravity Gemini and Claude / GPT pools visibly distinct, including unused pools.
- Restrict Amp CLI credentials to the exact ampcode.com origin.
- Preserve exhausted Factory ratios and reject incomplete Augment usage responses.
- Bound optional Cursor model requests so stalled details do not delay quota indefinitely.
- Update bundled ccusage to 20.0.33 with verified universal binaries and license.

## 1.4.3 — 2026-10-14

### Improved

- Guide Claude Desktop-only users through claude.ai Cookie setup, with browser-specific
  instructions, clipboard import and named organization selection.
- Explain Claude Code CLI and web-session options during onboarding, and open
  Data Sources from signed-out notifications.
- Keep Account Management compact with an Add App menu and summarize discovered
  Claude Code/Cowork logs while retaining removable custom folders.
- Ship an Icon Composer app icon and a matching navy tile for the live Dock icon
  and Settings preview, retaining the legacy icns resource.

### Fixed

- Update the bundled Universal ccusage helper to 20.0.31 with verified official
  package integrity and license metadata.
- Correct Claude login guidance to distinguish the desktop app from Claude Code.
- Cancel pending Cookie validation when its guide closes or reopens, preventing
  late credential saves, and keep guide-window sizing under AppKit control.

## 1.4.2 — 2026-10-13

### Added

- Show measured input, output, cache-write and cache-read token composition
  in Trends and model details; retain an unsplit cache total for older history.
- Estimate per-model output speed locally from Claude Code and Codex session
  timestamps, with incremental scanning and bounded processing.
- Offer display currencies for API list-price estimates, using cached public
  reference rates while keeping official billed amounts in their billing currency.

### Improved

- Use system numerals with tabular digits and lighter weights for clearer
  usage values throughout the Dashboard and menu-bar panel.
- Refresh stale or missing exchange rates for menu-bar-only users with
  automatic retry backoff.
- Enforce the log-scan deadline during discovery and file reads, preserve
  interrupted progress, and avoid rewriting an unchanged throughput cache.

## 1.4.1 — 2026-10-13

### Added

- Add Account Management to the Dashboard, with provider monitoring controls,
  per-account enablement, renaming, credential updates and confirmed removal.
- Offer an opt-in combined view for same-plan accounts, requiring renewed
  consent when the account group changes.
- Let users choose the two providers shown in the Dock icon, with a live preview
  and the existing Claude/Codex pair retained as the default.

### Fixed

- Update the bundled Universal ccusage helper to 20.0.30, verifying official
  package integrity and the matching MIT license.
- Keep the menu-bar popup key while open so Liquid Glass remains active, and
  dismiss it when focus moves to another application.
- Allow the floating widget to become key when clicked, activating its glass
  appearance without taking focus when first shown.
- Exclude unmonitored providers from aggregate quota displays and account
  refreshes while retaining saved readings for when monitoring resumes.
- Remove decorative corner marks and dot clusters from Dashboard cards.

## 1.4.0 — 2026-10-10

### Added

- Include Claude Desktop/Cowork session logs in local usage totals, with custom
  log directories and duplicate-session protection.
- Support explicitly configured Claude web sessions for quota reads, with
  organization selection, cancellation, timeouts and retry backoff.

### Fixed

- Update the bundled macOS ccusage helper to 20.0.28, verifying the matching
  official wrapper's MIT notice when platform archives omit the license.
- Preserve local Claude totals when Desktop log discovery is slow or reaches
  its scan limit; distinguish rejected sessions from temporary web failures.
- Render a neutral robot icon for third-party sources.
- Reconcile website download counts with GitHub release downloads and restore
  reproducible Broadcast dependency installation.

## 1.3.9 — 2026-09-17

### Added

- Add a dedicated Alibaba Token Plan source with manual console Cookie setup,
  explicit China/international and Team/Personal selection, Team Credits and
  independent personal quota windows. Reads are bounded and cancellable; API
  routes explain the separate console account instead of requesting generic JSON.

- The menu-bar and floating panels show separate named rows for each enabled
  provider account. Compact quota summaries use the account with the least
  remaining quota under the selected summary strategy (PR #56).
- Provider cards can be expanded or collapsed by clicking their name or icon;
  the chevron remains available and empty header space supports reordering
  (PR #56).

### Fixed

- Claude's CLI quota probe selects a reachable route from process settings,
  Claude settings, system/PAC proxies, the login shell, and direct access.
  Unreachable routes retain the last snapshot; PAC and route checks are bounded
  and cancellable, and CLI discovery also covers version-manager installations.
- Claude usage reads retry one transient transport failure. Fresh cached quota
  keeps brief network failures quiet without changing its timestamp; stale or
  missing quota and sign-in failures still surface. Signed-out Keychain payloads
  are distinguished from unreadable credentials, with updated recovery guidance.
- Remove the Mac–Windows Direct Sync setup panel from Devices until its
  user-facing rollout is ready; local Mac and iCloud status remain available.
- Limits cards have a taller shared baseline and let up to two quota windows
  grow with their reset, pace and freshness labels, avoiding unnecessary inner
  scrolling. Larger quota collections retain their scrollable layout.
- Grok's menu-bar mark has inner padding so its diagonal tips no longer crowd
  the remaining-percent text. Monochrome menu-bar icons continue to adapt to
  light and dark appearances, while colored brand marks keep their colors
  (PR #54).
- Isolated Claude accounts can read their configuration-directory-scoped
  Keychain credentials, with credential-file compatibility retained. Official
  account login now runs on a PTY (PR #55).
- Claude and Codex account sign-in can be cancelled and expires after five
  minutes, with a countdown in the quota card and a bounded session check.
  Failed launches, cancelled attempts, and timeouts clean up the owned process
  and terminal descriptors instead of leaving sign-in spinning indefinitely.

- Credential validation, explicit read authorization, and quota refreshes have
  bounded waits. Credential forms can cancel pending work; late responses cannot
  save cancelled credentials. Completed account login no longer waits for its
  first quota request, and cancelled process startup always completes its caller.

## 1.3.8 — 2026-08-29

### Added

- Add the Mac side of encrypted Direct Sync pairing for the Windows companion.
  A one-time code establishes a device key on the local network, quota
  snapshots remain application-layer encrypted, and daily usage history is
  shared only when explicitly enabled.

### Fixed

- Pasted provider credentials (including DeepSeek) no longer appear missing
  when an older development build owns the Keychain ACL. TokenRemain now
  distinguishes authorization from absence, validates a replacement before
  rebuilding the app-owned item, verifies the repaired value, and isolates
  development Keychain services from production so the collision cannot recur.
- Claude sessions can renew when TokenRemain starts from the macOS GUI and the
  network requires a system proxy. The quota probe now projects the system
  proxy into the CLI environment and reconstructs Claude Code's incremental
  terminal repaint before parsing its usage screen.
- A single-window quota card can grow to fit Codex reset-credit controls instead
  of clipping them behind a fixed slot or showing a needless scroll bar (#44).

## 1.3.7 — 2026-08-25

### Changed

- Show Cursor's two usage pools as separate bars, matching Cursor's own
  dashboard. The blended `totalPercentUsed` hid the real bottleneck: a
  spend-weighted 13% could mask "Other Models" at 91% used. The busier pool
  now drives the primary bar (and the menu-bar summary), while the other
  pool renders as a named "Cursor Models" / "Other Models" row alongside it.
  Accounts whose response lacks the per-pool fields keep the single bar.
- Apply the same busier-pool-first convention everywhere an upstream splits
  one billing cycle into pools: Copilot's free-tier Chat/Completions
  counters, Qoder's Personal/Shared credits (previously summed together, so
  an exhausted personal pool could read as "91% left"), and Z.ai ZCode's
  per-model pools (now named by model, with cycle length derived from the
  real period end).
- Stop dropping quota dimensions that lost a slot race: Kimi keeps every
  window the API reports (shortest → longest, middle tiers as named rows),
  Ollama shows Session, Hourly, and Weekly instead of whichever two rendered
  first, Codex model pools keep both their 5-hour and weekly windows, MiMo
  surfaces its daily token pool, and Z.ai time-based limits use their real
  duration and name instead of a hardcoded "MCP · 30 d".
- Named pool rows (Fable, Codex-Spark, Antigravity third-party, MiMo daily,
  Ollama hourly, DeepSeek extra currencies, OpenRouter credits) now share
  one visibility store with a smart default: a pool the account actually
  uses shows up on its own; an idle one stays hidden until switched on.
  Existing Fable/Spark/third-party choices migrate as-is.
- OpenRouter prepaid credits keep their percentage bar even when the API key
  has no periodic limit, and Copilot paid plans estimate overage spend
  ($0.04 per extra premium request) in the extra-usage row.

### Added

- A "Background depth" slider in Settings → General → Appearance (#42).
  It lifts the deep-black surfaces toward a soft cool grey across the
  Dashboard, the menu-bar widgets, and the desktop float together — text,
  provider identity colors, and status colors are unchanged, and the range
  is capped where secondary text still meets WCAG AA. The default keeps
  today's look; the popup's glass opacity remains its own separate control.

### Fixed

- Quota cards no longer show a scroll bar next to trailing blank space
  when their content already fits the fixed card slot (#42) — scrolling
  now engages only when the measured content actually overflows, so a
  future extra window row re-enables it automatically.
- Clicking a bar in the Daily Usage Trend now opens that day's model
  detail instead of always the most recent day's (#42). Every bar's tap
  target was silently inflated to the whole chart — the hit shape was
  declared after `.position`, which wraps the bar in a chart-sized frame —
  so the topmost (latest) column swallowed every click while the hover
  tooltip, computed from the pointer location, kept looking correct.
- Qoder now trusts a saved dashboard cookie over the auto-discovered
  local session, and computes usage from the concrete used/total counters
  instead of the IPC's `totalUsagePercentage` (#18). On paid accounts the
  local `credit/usage` probe reports a different pool than the Credits
  dashboard (a real account read 99.9% remaining while the dashboard
  showed 89.9%), so the pasted cookie — which matches the billing page —
  wins whenever present, with the local probe kept as the no-cookie
  fallback. An account-routed cookie still never substitutes the local
  reading on failure.
- A Copilot free plan or a multi-pool Z.ai ZCode plan no longer breaks
  mobile sync for every provider: same-length sibling pools now travel as
  named rows instead of two identical account windows, which the sync
  schema rejects wholesale.
- MiMo's empty pay-as-you-go wallet no longer pins the menu bar at "0%
  remaining" under the lowest-remaining strategy; the wallet is shown as a
  balance line instead of a second quota window.
- Volcengine no longer picks a random usage percentage when the response
  holds several: the parser prefers the documented path and traverses
  deterministically.
- Claude's terminal-based fallback no longer lets a model-scoped
  "Current session (…)" line overwrite the account-wide 5-hour reading.
- Antigravity third-party rows no longer vanish for a refresh cycle when
  only the Gemini buckets report.

## 1.3.6 — 2026-08-21

### Changed

- Cut the download from 19.7 MB to 11.8 MB and the installed app from 40 MB
  to 23 MB. The release executable is now stripped (its debug symbols were
  larger than its code; the DWARF is archived beside each release so crash
  reports still symbolicate), the mascot artwork ships at the 256px its
  largest consumer actually draws (which also quarters its decoded memory),
  the SVG icon regeneration sources stay in the repository instead of the
  bundle, and the DMG is LZMA-compressed. The build now fails on any
  regression of these, because a size regression is invisible in QA.
- Keep the release pipeline on the verified bundled ccusage when the
  official package publishes a defective build, instead of failing the
  release: upstream 20.0.19 remains bundled while 20.0.20 is rejected for
  shipping without its license file.

### Fixed

- Stop the Claude quota card from inventing reset times. A repaint-damaged
  `/usage` readout could turn "Aug 14 at 3pm" into a bare "Aug 14", which
  read as already past and rolled the reset a full year forward; a reset is
  now rejected unless it carries a complete time and fits the window it was
  read from.
- Make "Always Allow" stick for Claude credential reads. The Claude Code
  keychain item's own protections rejected every silent read no matter how
  often access was granted; TokenRemain now delegates the read to the one
  tool the item already trusts, and only after metadata that cannot raise a
  dialog proves it safe.
- Report a signed-out Claude account as exactly that, immediately — once
  per sign-out with a daily reminder while it lasts — instead of blaming a
  timeout after thirty seconds of probing a login screen.
- Answer the Claude CLI's "Do you trust this folder?" prompt during quota
  probes. The probe used to type `/usage` into the dialog itself, so first
  runs in a new folder silently fell back to stale snapshots until the
  timeout.
- Tell a running Antigravity with no quota data apart from a missing one.
  Both cases used to claim "not logged in; install Antigravity"; now a
  running app is asked to update, and an absent one to be opened, since the
  local quota service needs a running app rather than credentials.

## 1.3.5 — 2026-08-13

### Added

- Guide users through adding isolated Codex and Claude accounts with CLI
  readiness checks, official installation help, and explicit browser sign-in.
- Add reusable credential setup and update guidance for Keychain-managed
  provider accounts, including short-lived Antigravity credentials.
- Add a setting for whether the menu-bar popup shows Claude's Fable weekly
  quota. It is on by default, because Fable often runs out well before the
  all-models cap does.

### Fixed

- Fix the crash that made TokenRemain quit a few seconds after launch on
  macOS 26, with no user interaction, on 1.3.0 through 1.3.4. Background
  refresh checked whether the menu-bar popup was visible, which built the
  hidden popup window; that window then resized itself during its own layout
  pass until the main thread ran out of stack. Both glass styles were
  affected, because the material was never the cause.
- Add an escape hatch for future glass problems: writing
  `tokenRemain.forceLegacyPopover.v1` returns the menu-bar popup to the
  pre-macOS 26 presentation without downgrading the app.
- Read Claude's Fable weekly quota again. Anthropic moved it into a new field
  in the usage response, so TokenRemain had stopped seeing it and kept showing
  the last value it had.
- Stop showing a second, wrong Fable row. A reading captured by an older
  version could survive every refresh and appear as `100% remaining` next to
  the real quota; it is now discarded on sight, with no need to reinstall.
- Discover Codex and Claude CLIs installed through NVM and other common Node
  version managers when TokenRemain starts from the macOS GUI environment.
- Keep the default provider account available when an optional CLI is missing,
  and validate replacement credentials before changing the saved Keychain item.

## 1.3.4 — 2026-08-12

### Changed

- Move popup appearance controls into an inline editor inside the live menu-bar
  popup, so Clear/Frosted glass and backdrop opacity can be judged against the
  content and desktop they affect.
- Keep launch-at-login, Dashboard settings, restart and quit actions directly
  reachable from the popup while removing the duplicate appearance card from
  Dashboard settings.

### Fixed

- Present the inline settings editor as a stable overlay outside the live
  Liquid Glass container, avoiding the macOS 26 recursive glass-transition
  crash while the popup is open.

## 1.3.3 — 2026-08-12

### Changed

- Rebuild the macOS 26 menu-bar popup as one continuous Clear/Frosted Liquid
  Glass silhouette, with a rounded beak, a readable opacity-controlled scrim,
  and visible pointer feedback on popup cards.

### Fixed

- Keep the transparent popup interactive at every opacity so clicks and hover
  states no longer pass through to the desktop or dismiss the popup.
- Preserve the selected Clear or Frosted appearance when the popup is opened
  from the real menu-bar item instead of a visual-test launch path.
- Separate material choice from backdrop opacity so Frosted remains visibly
  diffused and Clear remains crisply refractive across the slider range.

## 1.3.2 — 2026-08-11

### Changed

- Refine the macOS 26 popup into one coherent Liquid Glass object with a
  restrained top-lit rim, compact interactive footer controls, and matching
  Clear/Frosted header controls instead of heavy decorative outlines.

### Fixed

- Keep Clear and Frosted visually distinct in both the menu-bar popup and
  floating desktop widget, including at zero backdrop opacity, without turning
  transparent cards into near-black surfaces.
- Restore the popup's menu-bar beak, keep it centered under TokenRemain's own
  status-item metrics, and constrain the custom transparent panel to the active
  screen.

## 1.3.1 — 2026-08-11

### Added

- Extend the account switcher and currency-safe summaries from Claude to Codex,
  Antigravity, Cursor, Grok, Copilot, Z.ai/GLM, Windsurf, Devin, OpenRouter,
  DeepSeek, Kimi, MiniMax, MiMo, Qoder, Volcengine, Ollama, and configurable
  third-party APIs. CLI accounts use isolated homes; pasted credentials remain
  in per-account, device-only Keychain items.

### Fixed

- Recognize Codex Desktop's `openai_http` and `chatgpt_http` providers as the
  official ChatGPT quota route when they require OpenAI authentication and use
  an official or unset Base URL.
- Keep explicit Claude API credentials and custom OpenCode Go Base URLs out of
  their host application's official subscription quota path.
- Prevent managed Claude and Codex account processes from inheriting global API
  keys, Base URLs, or cloud routing overrides from the system account.

## 1.3.0 — 2026-08-10

### Added

- Add isolated Claude account profiles with official CLI sign-in, per-account
  refresh, account selection, rename, pause, removal, and currency-safe summary
  balances without copying credentials into TokenRemain storage.
- Let users choose frosted or clear Liquid Glass for the menu-bar popup and
  independently adjust its backdrop opacity.

### Changed

- Keep popup primary, secondary, and muted text on protected light foregrounds
  for both glass styles, while preserving provider and semantic colors.

### Fixed

- Isolate malformed repaint-damaged model quota rows so one optional scoped
  limit cannot reject an otherwise valid encrypted mobile snapshot.
- Keep managed Claude profiles from falling through to the active system
  account's configuration or Keychain credentials.

## 1.2.11 — 2026-08-07

### Added

- Discover the running Qoder desktop session through its read-only local IPC
  service, with the existing manually supplied cookie retained as a fallback.
- Discover fresh Kimi Code CLI credentials and ZCode Start/Coding Plan
  credentials from their app-owned local files without refreshing or writing
  those credentials.

### Fixed

- Stop the Claude weekly "all models" row from reappearing as one or two extra
  model cards when the `/usage` terminal capture drops glyphs from its label,
  and drop such rows from snapshots cached by an earlier build.
- Keep Qoder international and China sessions pinned to their matching origin,
  avoiding the stale-cookie request path that could return HTTP 401.
- Send Kimi CLI tokens only to the official Kimi Code usage endpoint, and bind
  each ZCode credential to its own plan contract and Z.ai/BigModel jurisdiction.
- Align Codex reset-card availability and expiry presentation with the official
  response instead of inferring usable credit from incomplete fields.

## 1.2.10 — 2026-08-06

### Added

- Detect third-party API routing used by Claude Code, Codex, and OpenCode while
  keeping each coding app as the card identity and naming the API that owns the
  displayed balance or limit.

### Fixed

- Fetch quota from the routed provider instead of falling back to the host
  application's official subscription or local snapshots, and isolate cached
  history when the active billing route changes.
- Carry the routed API name, icon, and accent through quota cards, Overview,
  risk and trend surfaces, menu-bar summaries, tooltips, accessibility labels,
  and privacy-filtered device sync.

## 1.2.9 — 2026-08-06

### Added

- Add a persistent quota-summary preference: default to the shortest
  account-wide window, or optionally show the account-wide window with the
  least remaining quota across the menu bar, Dock, and Dashboard summaries.

### Fixed

- Keep Claude account-wide quota summaries consistent across the Dashboard,
  Dock icon, menu bar, tooltip, risk level, and synced mobile snapshot instead
  of allowing the tighter Fable model quota to impersonate the general limit.
- Deduplicate repeated scoped quota readings case-insensitively while retaining
  the newest reading, preventing terminal repaint rows from producing duplicate
  Fable entries on Mac, iPhone, Apple Watch, and widgets.

## 1.2.8 — 2026-08-06

### Added

- Add single-account GLM Team quota monitoring and configurable third-party
  balance adapters for New API account tokens, API tokens, and field-mapped
  HTTPS balance endpoints.
- Add optional Antigravity third-party 5-hour and weekly pools, model-scoped
  MiniMax quota rows, and an OpenCode Go monthly spending window.
- Add pinned-day model breakdowns to Dashboard Trends with token/cost modes,
  input/output/cache detail, unpriced-model markers, and a bounded Other tail.

### Changed

- Expand Z.ai with explicit Global/China endpoint selection, multiple token
  windows, and a separate MCP monthly pool without cross-region credential
  retries.
- Preserve OpenRouter key limits, prepaid credits, account balance, plan name,
  and official daily/weekly/monthly/all-time spend in one snapshot.
- Combine active MiMo Token Plan usage with wallet balance while forwarding
  only the required cookie fields and refusing credential-bearing redirects.
- Keep scoped model pools out of the global risk, pace, quota-history, Dock,
  and primary menu-bar summary calculations; Spark weekly display remains
  optional while its 5-hour pool is ignored.
- Keep model-level ccusage history local to the Mac and publish only aggregate
  mobile history through the explicit mobile provider allowlist.

### Fixed

- Keep depleted and zero-value monetary balances visible instead of treating
  them as missing data, and avoid duplicate lifetime OpenRouter windows.
- Decode older usage-history caches without model detail and bound new model
  history so it cannot grow without limit.

## 1.2.7 — 2026-08-04

### Changed

- Keep AI Feed recommendations timely with priority-specific freshness windows,
  a higher relevance threshold, and balanced engagement, relevance, and recency
  scoring.
- Classify quota changes and major AI releases using paired meaning instead of
  broad single-word matches, reducing false priority labels on ordinary posts.
- Show Codex reset cards as usable, not yet usable, or empty while preserving
  the official banked balance and accurately explaining the expiry-data limit.

### Fixed

- Prevent three- or four-day-old AI Feed items from remaining in Dashboard top
  stories after the server or local cache has fresher recommendations.
- Require daily AI Feed digests to have an item from the last 24 hours instead
  of notifying from a two-week-old feed history.

## 1.2.6 — 2026-08-02

### Added

- Show Codex banked reset credits when the official usage endpoint provides
  them, while preserving compatibility with older cached quota snapshots.
- Add a Dashboard setting that can show or hide TokenRemain in the Dock and
  app switcher without removing its persistent menu-bar entry.
- Organize Dashboard settings into General, Menu Bar, Refresh & Sync, and About
  categories so related controls remain one click away.

### Changed

- Unify the desktop palette around neutral glass surfaces while retaining each
  provider's assigned identity color and conventional status colors.
- Use a monochrome TokenRemain wordmark in the compact popover, semantic AI
  Feed dots for quota and major-update stories, and a denser non-scrolling risk
  card in Dashboard Overview.
- Refine quota, usage-cost, Trending, and AI Feed cards for clearer hierarchy,
  calmer contrast, and more consistent fixed-size layouts.

### Fixed

- Cancel an active direct-reorder sequence when the app or window is
  interrupted, preventing a lost mouse-up from leaving later drags frozen.
- Render provider menu-bar attachments without force-casting copied images,
  avoiding a possible status refresh crash with unexpected image subclasses.

## 1.2.5 — 2026-08-01

### Added

- Let users independently show Claude Fable and GPT-5.3-Codex-Spark weekly
  windows inside their corresponding menu-bar quota cards.
- Add hover and selection details to the Overview usage-cost ring so each
  provider reveals its token volume and API list-price estimate.

### Changed

- Give Dashboard quota cards a consistent size, fixed provider header, aligned
  first quota row, and internal scrolling when a provider has extra windows.
- Align and fill the Overview card grid, keep both default Trending stories
  directly visible, and keep the usage-cost ring fully inside its card.
- Place a concise one-line sign-in recovery notice beside the provider name.
- Expand the Chinese and English README with current screenshots, measured
  power-efficiency context, provider details, and privacy boundaries.

### Fixed

- Preserve a still-active Fable weekly window when an ordinary Claude refresh
  returns only the general quota windows, and immediately retry the scoped
  probe when Fable display is enabled.
- Keep model-specific settings scoped to the menu-bar cards they describe
  instead of changing the Dashboard quota rows.

## 1.2.4 — 2026-08-01

### Changed

- Make menu-bar widgets and Dashboard Limits cards use one trackpad-friendly
  selection stage: a short hold tolerates natural pointer drift, then the full
  rendered component follows continuously from the original grab point.

### Fixed

- Allow the same component to be dragged repeatedly without requiring a second
  press or leaving the reorder gesture unable to rearm.
- Keep drag pointer samples in a fixed window coordinate space so rendering the
  component's offset cannot feed back into the next sample and cause jitter.
- Remove flashing, scaling, lift, and system-preview feedback while preserving
  drop-time ordering and persistence.

## 1.2.3 — 2026-08-01

### Changed

- Keep Codex and Claude quota refreshes at minute-level while a local session
  is active or a primary surface is genuinely visible, then fall back to at
  least five minutes when both are idle. Apple devices still receive periodic
  Mac snapshots without forcing a permanently hot one-minute loop.
- Track local session activity with filesystem events, so steady-state checks
  are timestamp reads rather than repeated recursive directory scans.
- Parse only new or rewritten Codex session logs after the initial metadata
  baseline, while preserving large filesystem-clock rollback correctness.

### Fixed

- Pause the Dashboard robot animation whenever its window is closed,
  minimized, or fully occluded, while preserving the same animation whenever
  the user can see it.
- Preserve the user's selected refresh cadence for enabled non-Codex/Claude
  providers even while local AI sessions and primary surfaces are idle.
- Catch up due quota data as soon as the popover, Dashboard, or floating widget
  becomes visible, without forcing requests when the current snapshot is fresh.
- Begin monitoring Codex or Claude session directories created after TokenRemain
  launched, without requiring an app restart or a broad home-directory watcher.

### Performance

- In a hidden-Dashboard, active-Codex-session measurement on an Apple M5 Pro,
  process CPU fell from about 9.65% to 0.45%, attributed average power from
  31.6 mW to 7.34 mW, and interrupt wakeups from 64.0/s to 2.8/s. See
  `docs/performance-v1.2.3.md` for the method and comparison boundaries.

## 1.2.2 — 2026-07-31

### Added

- Added Claude Fable quota usage and GPT-5.3-Codex-Spark quota windows to the
  detailed quota experience and encrypted Apple-device snapshot.
- Added direct long-press card reordering with live displacement and dedicated
  drag regions that leave lock, pin, and expand controls clickable.
- Added Dashboard visibility controls for Fable and GPT-5.3-Codex-Spark; both
  model-specific rows start hidden until the user enables them.

### Changed

- Keep Fable out of the compact menu-bar summary while retaining it inside the
  Claude quota card when enabled.

### Fixed

- Prevent drag activation from covering card controls or entering a flashing,
  non-selectable state when the pointer presses the top of a component.

## 1.2.1 — 2026-07-29

### Changed

- Build signed Universal Mac distributions with Swift's optimized Release
  configuration, reducing download size while preserving both Apple Silicon
  and Intel support.

### Fixed

- Keep the important-reminder group focused on the seven highest-ranked items,
  allow direct quota/reset events to expand the group when needed, and enforce
  an absolute maximum of ten reminders.

## 1.2.0 — 2026-07-29

### Added

- Added encrypted multi-Mac `source-v2` synchronization: every Mac owns a
  stable private source record, the iPhone authenticates and aggregates up to
  16 independent sources, and stale, malformed, replayed, or deleted sources
  are isolated without rolling back healthy data.
- Added per-Mac source visibility and management, anonymous health/data
  exports, single-source removal, and separate controls for disconnecting this
  Mac versus deleting all iCloud sync data.
- Added dynamic local-usage sources for every agent discovered by the bundled
  ccusage collector, with per-source inclusion controls and stable names for
  Claude, Codex, OpenCode, Amp, Droid, Codebuff, Hermes, pi, Goose, OpenClaw,
  Kilo, Kimi, Qwen, Copilot, and Gemini.
- Added a privacy-minimized Trae Agent trajectory reader that decodes only
  timestamps, provider/model names, and aggregate token counters from
  user-selected local trajectory folders.
- Added an independent Windsurf quota provider, local app detection, official
  brand artwork, and cross-device provider support.
- Added an explicit, user-initiated read-only Keychain authorization action for
  Claude and Codex while keeping every background credential read silent.

### Changed

- Parse unchanged Codex session files from cache, tolerate bounded filesystem
  clock skew, and prune deleted-session entries instead of rescanning history.
- Pause AI Feed polling while all Feed surfaces are hidden and refresh stale
  content when a surface becomes visible again.
- Reduce background installed-tool detection from every ten seconds to every
  five minutes while retaining immediate foreground scans.
- Replace Sparkle's cached automatic-download cycle with adaptive signed-feed
  probes: four checks per day when current, two while an update reminder is
  pending, bounded retry backoff after failures, and a fresh latest-version
  check immediately before the user starts an update.

### Fixed

- Recalculate recognized OpenClaw and relay model usage from token counts when
  a source records a zero cost, and normalize relay model names back to direct
  official-model API list-price entries. Explicit user ccusage cost modes and
  custom price overrides remain authoritative.
- Keep expired quota reset labels static instead of leaving a one-second
  TimelineView active indefinitely.
- Include provider identity and row presence in Dock artwork cache keys so
  same-level Claude and Codex meters cannot reuse the wrong colour rendering.

### Privacy

- Public price refreshes remain fixed, bodyless complete-table downloads. No
  locally observed model name, token count, prompt, response, project, or
  trajectory content is sent to the pricing source.

## 1.1.11 — 2026-07-28

### Changed

- Build and validate Universal macOS packages for both Apple Silicon and Intel,
  including the app executable, Sparkle helpers, and the bundled ccusage helper.
- Removed runtime ccusage version notices; installed apps only report whether
  the bundled helper can read local usage successfully.
- Made release preflight and packaging update the bundled ccusage helper to the
  latest verified stable npm package before signing a new TokenRemain version.
- Publish both the stable `TokenRemain.dmg` download name and a byte-identical
  versioned DMG so each release remains directly identifiable and downloadable.

### Fixed

- Report an explicit Claude Code signed-out state immediately instead of
  waiting for the fallback terminal probe to time out at the login screen.

## 1.1.10 — 2026-07-26

### Changed

- Refresh the complete public LiteLLM model-price table at most once per day,
  cache only validated pricing locally, and keep every ccusage log scan in
  offline mode with the signed embedded snapshot as fallback.
- Clarify that price refreshes contain no credentials or usage-derived fields,
  while ordinary connection metadata may be visible to GitHub.

## 1.1.9 — 2026-07-26

### Added

- Added clickable provider service-status details with a clear explanation,
  affected components, freshness, and a direct link to the official status
  page.
- Added complete service-status explanations in every fully localized language.

### Changed

- Show provider health once beside the provider instead of repeating the same
  badge on every quota window.
- Refreshed the website with current English and Chinese iPhone and Home Screen
  widget captures, including an explicit demo-data disclosure.

## 1.1.8 — 2026-07-26

### Added

- Added ccusage price-coverage reporting and a privacy-preserving freshness
  check against the official npm package metadata.
- Added language-specific English and Chinese product screenshots to the
  website and repository documentation.

### Changed

- Serialized Mac CloudKit snapshot publishing, advanced sequence numbers past
  the authenticated remote value, and retried one stale-record conflict after
  refetching the server record.
- Refined the curated AI feed source set and accepted original quote posts while
  continuing to reject replies, retweets, and nullcasts.

### Fixed

- Prevented incomplete model pricing from being shown as a misleading zero-cost
  total.
- Removed stale stable app copies after a verified Sparkle replacement and kept
  generated release app bundles out of LaunchServices discovery.

## 1.1.7 — 2026-07-26

### Added

- Added a local percentage-based quota consumption trend for every connected
  provider with an available primary quota window.
- Added official Claude Code and Codex service-health checks to quota cards,
  with menu-bar alerts shown only when a provider is degraded or unavailable.
- Bundled authentic provider artwork with documented upstream provenance.

### Changed

- Removed the misleading add-series control from the ccusage trend legend;
  tracked applications now determine which available series are displayed.

## 1.1.6 — 2026-07-25

### Added

- Added a quiet sidebar update reminder that appears only when Sparkle finds a
  newer signed release and opens the verified install flow on demand.
- Added continuous local detection for supported coding tools installed after
  onboarding, with an explicit prompt before tracking begins.

### Changed

- Expanded installed-tool discovery across app bundles, executable search
  paths, local data directories, and editor extensions.
- Show enabled API key and Cookie sources in Data Sources before their first
  successful connection so credentials can be entered immediately.

### Fixed

- Restored the missing first-use credential entry point for Z.ai, OpenRouter,
  and other manually configured providers.
- Prevented background installation scans from polling manual credentials or
  triggering Keychain interaction.

## 1.1.5 — 2026-07-25

### Added

- Added full, compact, and minimal menu bar display modes with live previews.
- Expanded local usage history to every supported agent returned by the bundled
  collector instead of limiting the trend to Claude and Codex.
- Added actionable loading, empty, failure, and retry states for local usage
  diagnostics.

### Changed

- Refresh local usage history every minute and whenever a relevant usage
  surface is presented.
- Preserve the menu bar item's position while applying display-mode changes
  immediately.

### Fixed

- Show zero for unavailable today, yesterday, and 30-day totals instead of
  dropping the values.
- Keep sparse and all-zero 30-day trends stable, with zero-height days rendered
  as a visible baseline instead of a missing chart or oversized bar.
- Merge today's live totals into the final 30-day slot without duplicating or
  losing prior history.
- Surface bounded collector timeout and invalid-output failures without
  blocking official quota refreshes.

## 1.1.4 — 2026-07-25

### Added

- Expanded the product website with a clearer AI Feed, privacy, and provider
  story.
- Added a secondary sync-details screen so advanced diagnostics remain
  available without crowding the main settings page.

### Changed

- Ranked popular AI Feed posts consistently across Mac and broadcast delivery.
- Made quota reset labels use weeks, days, or an `HH:mm:ss` countdown according
  to the remaining interval.
- Updated installer artwork to match the current TokenRemain brand.

### Fixed

- Prevented background provider refreshes from prompting for Keychain access.
- Fixed stale Mac snapshot timestamps.
- Added clearer sync security diagnostics while retaining the last known-good
  snapshot after a failed validation.

## 1.1.3 — 2026-07-24

### Added

- Bundled the official native arm64 ccusage 20.0.18 helper so a new Mac no
  longer needs Node or npm for local usage history.
- Added a branded drag-to-Applications DMG window.

### Changed

- Collected today's totals and 30-day history in one offline ccusage pass.
- Added release checks for the bundled helper's version, architecture, hash,
  and signature.

## 1.1.2 — 2026-07-24

### Fixed

- Prevented a terminated provider subprocess from holding the automatic quota
  refresh open indefinitely.
- Applied each provider result immediately so a slow local probe no longer
  delays fresh Mac data or CloudKit delivery.
- Isolated ccusage history collection from the quota refresh lock and restored
  a fixed one-minute automatic capture cadence.

## 1.1.1 — 2026-07-24

### Added

- Added signed, automatic background updates for the Developer ID Mac app.
- Added release-time appcast generation with EdDSA archive and feed
  verification.

## 1.1.0 — 2026-07-24

### Changed

- Isolated ordinary local development builds from the stable CloudKit-enabled
  Mac application.
- Added staged, incoming, and installed bundle validation before a sync build
  can replace `TokenRemain.app`.
- Reduced the unchanged-data Mac heartbeat interval to five minutes while
  retaining the four-second changed-data debounce.
- Added regression checks for the automatic-sync and installation-isolation
  contracts.

- Deployed the reviewed `TRCurrentSnapshot` schema to CloudKit Production and
  verified a Developer ID build saving the encrypted current snapshot in the
  user's private database.

## 1.0.0 — 2026-07-23

- Established the first packaged TokenRemain release baseline.
- Published the server-curated AI broadcast path.

[1.0.0]: https://github.com/Carstin520/token-remain/releases/tag/v1.0.0
[1.1.0]: https://github.com/Carstin520/token-remain/releases/tag/v1.1.0
[1.1.1]: https://github.com/Carstin520/token-remain/releases/tag/v1.1.1
[1.1.2]: https://github.com/Carstin520/token-remain/releases/tag/v1.1.2
[1.1.3]: https://github.com/Carstin520/token-remain/releases/tag/v1.1.3
[1.1.4]: https://github.com/Carstin520/token-remain/releases/tag/v1.1.4
[1.1.5]: https://github.com/Carstin520/token-remain/releases/tag/v1.1.5
[1.1.6]: https://github.com/Carstin520/token-remain/releases/tag/v1.1.6
[1.1.7]: https://github.com/Carstin520/token-remain/releases/tag/v1.1.7
[1.1.8]: https://github.com/Carstin520/token-remain/releases/tag/v1.1.8
[1.1.9]: https://github.com/Carstin520/token-remain/releases/tag/v1.1.9
[1.1.10]: https://github.com/Carstin520/token-remain/releases/tag/v1.1.10
[1.1.11]: https://github.com/Carstin520/token-remain/releases/tag/v1.1.11
[1.2.0]: https://github.com/Carstin520/token-remain/releases/tag/v1.2.0
[1.2.1]: https://github.com/Carstin520/token-remain/releases/tag/v1.2.1
[1.2.2]: https://github.com/Carstin520/token-remain/releases/tag/v1.2.2
[1.2.3]: https://github.com/Carstin520/token-remain/releases/tag/v1.2.3
[1.2.4]: https://github.com/Carstin520/token-remain/releases/tag/v1.2.4
[1.2.5]: https://github.com/Carstin520/token-remain/releases/tag/v1.2.5
[1.2.6]: https://github.com/Carstin520/token-remain/releases/tag/v1.2.6
[1.2.7]: https://github.com/Carstin520/token-remain/releases/tag/v1.2.7
[1.2.8]: https://github.com/Carstin520/token-remain/releases/tag/v1.2.8
[1.2.9]: https://github.com/Carstin520/token-remain/releases/tag/v1.2.9
[1.2.10]: https://github.com/Carstin520/token-remain/releases/tag/v1.2.10
[1.2.11]: https://github.com/Carstin520/token-remain/releases/tag/v1.2.11%2Bbuild.26
[1.3.0]: https://github.com/Carstin520/token-remain/releases/tag/v1.3.0
[1.3.1]: https://github.com/Carstin520/token-remain/releases/tag/v1.3.1
[1.3.7]: https://github.com/Carstin520/token-remain/releases/tag/v1.3.7
[1.3.8]: https://github.com/Carstin520/token-remain/releases/tag/v1.3.8
