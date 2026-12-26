import Foundation

/// Grok Bot 自己的登录:`sand-secrets.json` 的 `cursor-accounts` 是一段 JSON
/// (`{active, accounts: {<id>: {cursor-access-token, ...}}}`),token 由 Electron
/// safeStorage 加密(base64 的 `v10` 密文,与 `CursorSafeStorage` 同一方案),
/// 密钥在钥匙串 "Grok Bot Safe Storage"。只解当前账户的 access token,不碰
/// refresh token,也不写回;后台读取不弹窗,由用户点一次授权后才可读。
struct GrokBotAuthReader {
    static let keychainService = "Grok Bot Safe Storage"
    static let keyCache = CursorSafeStorage.KeyCache()

    var secretsURL: URL = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/Grok Bot/sand-secrets.json")
    var safeStorageKey: @Sendable (KeychainRead.Interaction) -> KeychainRead.Outcome = {
        KeychainRead.genericPassword(service: Self.keychainService, interaction: $0)
    }
    var keyCache: CursorSafeStorage.KeyCache = Self.keyCache

    func resolve(interaction: KeychainRead.Interaction) -> CursorAuthReader.Resolution {
        guard let data = try? Data(contentsOf: secretsURL),
              let sealed = Self.sealedAccessToken(data) else { return .missing }
        if let cached = keyCache.key {
            if let token = CursorSafeStorage.decrypt(sealed, key: cached) { return Self.token(token) }
            keyCache.store(nil)
        }
        let outcome = safeStorageKey(interaction)
        guard let password = outcome.payload else {
            return .sealed(outcome.needsAuthorization ? .authorizationRequired : .unreadable)
        }
        guard let key = CursorSafeStorage.derivedKey(password: password),
              let token = CursorSafeStorage.decrypt(sealed, key: key) else {
            return .sealed(.unreadable)
        }
        keyCache.store(key)
        return Self.token(token)
    }

    /// 当前账户的密文,补上 `CursorSafeStorage` 认的前缀。
    static func sealedAccessToken(_ data: Data) -> String? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let text = root["cursor-accounts"] as? String,
              let store = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
              let active = store["active"] as? String,
              let account = (store["accounts"] as? [String: Any])?[active] as? [String: Any],
              let sealed = account["cursor-access-token"] as? String, !sealed.isEmpty else {
            return nil
        }
        return CursorSafeStorage.prefix + sealed
    }

    private static func token(_ value: String) -> CursorAuthReader.Resolution {
        .token(CursorAuthReader.Auth(accessToken: value, membershipType: nil))
    }
}
