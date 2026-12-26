import Foundation
import Testing
@testable import UsageDock

@Suite("Antigravity CLI usage")
struct AntigravityCLIUsageTests {
    @Test("agy usage --json maps to the same pools; an omitted fraction with a reset is exhausted")
    func parsesCLI() async throws {
        let payload = """
        {"status":"SUCCESS","response":"Gemini Models\\t91%","command":{"name":"usage","data":{"groups":[
          {"name":"Gemini Models","buckets":[
            {"id":"gemini-weekly","window":"weekly","remaining_fraction":0.75,"reset_time":"2026-12-27T09:10:40Z"},
            {"id":"gemini-5h","window":"5h","reset_time":"2026-12-26T12:19:54Z"}]},
          {"name":"Claude and GPT models","buckets":[
            {"id":"3p-weekly","window":"weekly","remaining_fraction":1},
            {"id":"3p-5h","window":"5h"}]}]}}}
        """
        var probe = AntigravityCLIUsageProbe()
        probe.executable = { URL(fileURLWithPath: "/usr/bin/true") }
        probe.run = { _ in Data(payload.utf8) }
        let quota = try await probe.fetch()
        #expect(quota.provider == .antigravity)
        #expect(quota.primary.windowMinutes == 300)
        #expect(quota.primary.usedPercent == 100)
        #expect(quota.secondary?.usedPercent == 25)
        #expect(quota.secondary?.resetsAt == ISO8601DateFormatter().date(from: "2026-12-27T09:10:40Z"))
        // No fraction and no reset time says nothing, so that row is left out.
        #expect(quota.scopedWindows?.map(\.scopeID) == ["antigravity_3p_weekly"])
    }

    @Test("Without agy the probe reports it is not installed")
    func notInstalled() async {
        var probe = AntigravityCLIUsageProbe()
        probe.executable = { nil }
        await #expect(throws: AntigravityCLIUsageProbe.ProbeError.self) { try await probe.fetch() }
    }
}

@Suite("Grok Bot own login")
struct GrokBotAuthReaderTests {
    private static let password = "fixture-password"
    private static let jwt = "eyJhbGciOiJub25lIn0.eyJzdWIiOiJmaXh0dXJlIn0.c2ln"

    private func reader(
        outcome: KeychainRead.Outcome
    ) throws -> (GrokBotAuthReader, cleanup: () -> Void) {
        let key = try #require(CursorSafeStorage.derivedKey(password: Self.password))
        let sealed = try #require(CursorSafeStorage.seal(Self.jwt, key: key))
            .dropFirst(CursorSafeStorage.prefix.count)
        let accounts = try JSONSerialization.data(withJSONObject: [
            "active": "b",
            "accounts": ["a": ["cursor-access-token": "other"], "b": ["cursor-access-token": String(sealed)]]
        ] as [String: Any])
        let file = try JSONSerialization.data(withJSONObject: [
            "version": 1, "cursor-accounts": String(decoding: accounts, as: UTF8.self)
        ] as [String: Any])
        let url = FileManager.default.temporaryDirectory.appending(path: "sand-\(UUID().uuidString).json")
        try file.write(to: url)
        var reader = GrokBotAuthReader()
        reader.secretsURL = url
        reader.keyCache = CursorSafeStorage.KeyCache()
        reader.safeStorageKey = { _ in outcome }
        return (reader, { try? FileManager.default.removeItem(at: url) })
    }

    @Test("The active account's token is decrypted, and the key is reused without another read")
    func decryptsActiveAccount() throws {
        var (reader, cleanup) = try reader(outcome: .init(payload: Self.password, status: errSecSuccess))
        defer { cleanup() }
        guard case .token(let auth) = reader.resolve(interaction: .disallowed) else {
            Issue.record("expected a token"); return
        }
        #expect(auth.accessToken == Self.jwt)
        reader.safeStorageKey = { _ in .init(payload: nil, status: errSecInteractionNotAllowed) }
        guard case .token = reader.resolve(interaction: .disallowed) else {
            Issue.record("expected the cached key to be used"); return
        }
    }

    @Test("An unapproved key asks for authorization; no file means no login")
    func needsApproval() throws {
        var (reader, cleanup) = try reader(outcome: .init(payload: nil, status: errSecInteractionNotAllowed))
        defer { cleanup() }
        guard case .sealed(.authorizationRequired) = reader.resolve(interaction: .disallowed) else {
            Issue.record("expected an authorization request"); return
        }
        reader.secretsURL = URL(fileURLWithPath: "/nonexistent/sand-secrets.json")
        guard case .missing = reader.resolve(interaction: .disallowed) else {
            Issue.record("expected no login"); return
        }
    }
}
