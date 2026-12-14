import Foundation
import Testing
@testable import UsageDock

@Suite("MiniMax Code local usage")
struct MiniMaxCodeUsageServiceTests {
    private static let now = Date(timeIntervalSince1970: 1_797_235_200) // 2026-12-14T08:00:00Z
    private static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private static func assistant(
        id: String?,
        at date: Date,
        model: String = "MiniMax-M4",
        provider: String = "minimax",
        input: Int = 100,
        output: Int = 20,
        cacheRead: Int = 1_000,
        cacheWrite: Int = 5
    ) -> String {
        let identity = id.map { #""message_id":"\#($0)","# } ?? ""
        return #"{\#(identity)"turn_id":"t","message":{"role":"assistant","content":[{"type":"text","text":"private reply \"usage\""}],"api":"anthropic-messages","model":"\#(model)","provider":"\#(provider)","timestamp":\#(Int64(date.timeIntervalSince1970 * 1000)),"usage":{"input":\#(input),"output":\#(output),"cacheRead":\#(cacheRead),"cacheWrite":\#(cacheWrite),"totalTokens":\#(input + output + cacheRead + cacheWrite),"cost":{"total":0.5}}}}"#
    }

    private static func user(at date: Date) -> String {
        #"{"message_id":"u1","turn_id":"t","message":{"role":"user","content":"private prompt mentioning \"usage\"","timestamp":\#(Int64(date.timeIntervalSince1970 * 1000))}}"#
    }

    @Test("Only assistant turns with usage become rows, and nothing but counters is kept")
    func rowsAllowlist() {
        let text = [
            Self.user(at: Self.now),
            Self.assistant(id: "a1", at: Self.now),
            "{broken json with \"usage\"",
            "",
            #"{"message_id":"a2","message":{"role":"assistant","timestamp":1797235200000}}"#,
            #"{"message_id":"a3","message":{"role":"assistant","model":"m","usage":{"input":5}}}"#,
            Self.assistant(id: nil, at: Self.now.addingTimeInterval(60), input: 7, output: 3, cacheRead: 0, cacheWrite: 0)
        ].joined(separator: "\n")
        let rows = MiniMaxCodeUsageService.rows(in: Data(text.utf8))
        #expect(rows.count == 2)
        #expect(rows[0] == .init(
            key: "id:a1",
            usage: .init(
                timestamp: Self.now,
                model: "MiniMax-M4",
                provider: "minimax",
                inputTokens: 100,
                outputTokens: 20,
                cacheWriteTokens: 5,
                cacheReadTokens: 1_000
            )
        ))
        #expect(rows[1].key == "at:1797235260000|MiniMax-M4|7|3")
        #expect(rows[1].usage.totalTokens == 10)
        #expect(MiniMaxCodeUsageService.rows(in: Data()).isEmpty)
    }

    @Test("Counters are clamped and timestamps accept seconds or ISO text")
    func rowsTolerateOddValues() {
        let text = [
            #"{"message_id":"s","message":{"role":"assistant","model":"m","timestamp":1797235200,"usage":{"input":-4,"output":2.0,"cacheRead":1e30,"cacheWrite":"9"}}}"#,
            #"{"message_id":"i","message":{"role":"assistant","model":"m","timestamp":"2026-12-14T08:00:00.000Z","usage":{"input":1}}}"#
        ].joined(separator: "\n")
        let rows = MiniMaxCodeUsageService.rows(in: Data(text.utf8))
        #expect(rows.map(\.usage.timestamp) == [Self.now, Self.now])
        #expect(rows[0].usage.inputTokens == 0)
        #expect(rows[0].usage.outputTokens == 2)
        #expect(rows[0].usage.cacheReadTokens == LocalAgentUsageAggregator.maximumTokensPerCounter)
        #expect(rows[0].usage.cacheWriteTokens == 0)
    }

    @Test("A turn kept across compaction is counted once per session")
    func snapshotDeduplicatesWithinASession() {
        typealias Row = MiniMaxCodeUsageService.Row
        func row(_ key: String, at date: Date, model: String? = "MiniMax-M4", tokens: Int64 = 10) -> Row {
            Row(key: key, usage: .init(
                timestamp: date, model: model, provider: "minimax",
                inputTokens: tokens, outputTokens: 0, cacheWriteTokens: 0, cacheReadTokens: 0
            ))
        }
        let yesterday = Self.now.addingTimeInterval(-86_400)
        let snapshot = MiniMaxCodeUsageService.snapshot(
            rowsBySession: [
                // messages.jsonl plus a snapshot that repeats a1.
                "/s/one": [row("id:a1", at: Self.now), row("id:a2", at: Self.now), row("id:a1", at: Self.now)],
                // The same id in another session is another turn.
                "/s/two": [
                    row("id:a1", at: yesterday, tokens: 7),
                    row("id:old", at: Self.now.addingTimeInterval(-40 * 86_400)),
                    row("id:future", at: Self.now.addingTimeInterval(2 * 86_400)),
                    row("id:empty", at: Self.now, tokens: 0)
                ]
            ],
            pricingOverrides: [:],
            days: 30,
            now: Self.now,
            calendar: Self.utc
        )
        #expect(snapshot.daily.agents.map(\.id) == ["minimax"])
        #expect(snapshot.daily.agents.first?.tokens == 20)
        #expect(snapshot.history.days.map { $0.agents.first?.tokens } == [7, 20])
        #expect(snapshot.history.days.last?.agents.first?.models.map(\.totalTokens) == [20])
    }

    @Test("Data directories follow the CLI: override, default, legacy link and profiles")
    func dataDirectoryResolution() throws {
        let fileManager = FileManager.default
        let home = fileManager.temporaryDirectory
            .appending(path: "mcode-home-\(UUID().uuidString)", directoryHint: .isDirectory)
            .resolvingSymlinksInPath()
        defer { try? fileManager.removeItem(at: home) }
        func makeStore(_ name: String) throws -> URL {
            let root = home.appending(path: "\(name)/v2/sessions", directoryHint: .isDirectory)
            try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
            return root.standardizedFileURL.resolvingSymlinksInPath()
        }
        let main = try makeStore(".minimax")
        let work = try makeStore(".minimax-work")
        let custom = try makeStore("custom")
        // The installer directory and a store-less profile are not stores.
        try fileManager.createDirectory(
            at: home.appending(path: ".minimax-code/bin"), withIntermediateDirectories: true
        )
        try fileManager.createSymbolicLink(
            at: home.appending(path: ".mavis"),
            withDestinationURL: home.appending(path: ".minimax")
        )

        #expect(
            MiniMaxCodeDataDirectories.sessionRoots(environment: [:], home: home).map(\.path)
                == [main.path, work.path]
        )
        #expect(
            MiniMaxCodeDataDirectories.sessionRoots(
                environment: ["MINIMAX_DATA_DIR": " ", "MAVIS_DATA_DIR": custom.deletingLastPathComponent().deletingLastPathComponent().path],
                home: home
            ).map(\.path) == [custom.path]
        )
        #expect(
            MiniMaxCodeDataDirectories.sessionRoots(
                environment: ["MINIMAX_DATA_DIR": home.appending(path: "missing").path],
                home: home
            ).isEmpty
        )
    }

    @Test("Histories and their snapshots are read from disk once each, then cached")
    func fetchFromDisk() async throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory
            .appending(path: "mcode-sessions-\(UUID().uuidString)", directoryHint: .isDirectory)
            .resolvingSymlinksInPath()
        defer { try? fileManager.removeItem(at: root) }
        let now = Date()
        let session = root.appending(path: "2026/12/14/09-00-00-000-session_x", directoryHint: .isDirectory)
        try fileManager.createDirectory(
            at: session.appending(path: "snapshots"), withIntermediateDirectories: true
        )
        let kept = Self.assistant(id: "a1", at: now)
        try Data([Self.user(at: now), kept, Self.assistant(id: "a2", at: now)].joined(separator: "\n").utf8)
            .write(to: session.appending(path: "messages.jsonl"))
        // Before compaction the history held a1 and a turn that was dropped.
        try Data([kept, Self.assistant(id: "a0", at: now)].joined(separator: "\n").utf8)
            .write(to: session.appending(path: "snapshots/g1--abc.jsonl"))
        try Data(kept.utf8).write(to: session.appending(path: "llm-call.json"))
        try Data(kept.utf8).write(to: session.appending(path: "notes.jsonl"))

        let files = MiniMaxCodeUsageService.sessionFiles(in: [root])
        #expect(files.map(\.url.lastPathComponent) == ["messages.jsonl", "g1--abc.jsonl"])
        #expect(
            Set(files.map { URL(fileURLWithPath: MiniMaxCodeUsageService.session(of: $0.url)).lastPathComponent })
                == [session.lastPathComponent]
        )

        let cache = LocalUsageFileCache<MiniMaxCodeUsageService.Row>()
        let service = MiniMaxCodeUsageService(sessionRoots: [root], cache: cache)
        let first = try await service.fetchSnapshot(days: 30, now: now)
        // a0, a1 and a2 once each: 3 × 1125 tokens.
        #expect(first.daily.agents.first?.tokens == 3_375)
        #expect(await cache.rows(for: files[0])?.count == 2)

        let second = try await service.fetchSnapshot(days: 30, now: now)
        #expect(second.daily.agents.first?.tokens == 3_375)
    }
}
