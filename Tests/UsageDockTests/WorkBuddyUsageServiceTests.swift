import Foundation
import Testing
@testable import UsageDock

/// Fixtures mirror the regression cases of tokscale's Tencent Buddy parser
/// (`sessions/tencent_buddy.rs`), so the same transcript folds to the same
/// token buckets here.
@Suite("WorkBuddy local usage")
struct WorkBuddyUsageServiceTests {
    private static let fallback = Date(timeIntervalSince1970: 1_700_000_000)

    private func rows(_ lines: String...) -> [WorkBuddyUsageService.Row] {
        WorkBuddyUsageService.rows(
            in: Data(lines.joined(separator: "\n").utf8),
            fallbackSessionID: "file-session",
            fallbackTimestamp: Self.fallback
        )
    }

    @Test("An assistant message's inclusive input loses its proven cache reads")
    func assistantUsage() {
        let rows = rows(
            #"{"id":"user-1","timestamp":1780000000000,"type":"message","role":"user","sessionId":"session-1","cwd":"/Users/alice/repo","content":"private usage question"}"#,
            #"{"id":"assistant-1","timestamp":1780000000100,"type":"message","role":"assistant","status":"completed","sessionId":"session-1","cwd":"/Users/alice/repo","providerData":{"model":"glm-5.2","messageId":"msg-1"},"message":{"usage":{"input_tokens":24486,"output_tokens":3,"total_tokens":24489,"cache_read_input_tokens":14720}}}"#
        )
        #expect(rows.count == 1)
        #expect(rows[0].sessionKey == "session-1:msg-1")
        #expect(rows[0].usage.model == "glm-5.2")
        #expect(rows[0].usage.timestamp == Date(timeIntervalSince1970: 1_780_000_000.1))
        #expect(rows[0].usage.inputTokens == 9_766)
        #expect(rows[0].usage.outputTokens == 3)
        #expect(rows[0].usage.cacheReadTokens == 14_720)
        #expect(rows[0].totalTokens == 24_489)
    }

    @Test("Raw usage on a function call keeps ambiguous input and adds reasoning")
    func rawUsageOnFunctionCall() {
        let rows = rows(
            #"{"id":"call-1","timestamp":1780000000100,"type":"function_call","sessionId":"session-2","arguments":"{\"usage\":1}","providerData":{"requestModelId":"glm-5.2","messageId":"msg-2","rawUsage":{"prompt_tokens":3,"completion_tokens":2,"prompt_cache_hit_tokens":4,"prompt_cache_write_tokens":4,"completion_thinking_tokens":5}}}"#
        )
        #expect(rows.count == 1)
        #expect(rows[0].usage.model == "glm-5.2")
        #expect(rows[0].usage.inputTokens == 3)
        #expect(rows[0].reasoningTokens == 5)
        // Output is reported with reasoning inside it.
        #expect(rows[0].usage.outputTokens == 7)
        #expect(rows[0].usage.cacheReadTokens == 4)
        #expect(rows[0].usage.cacheWriteTokens == 4)
        #expect(rows[0].totalTokens == 18)
    }

    @Test("Inclusive cache input is not counted twice")
    func inclusiveCacheInput() {
        let rows = rows(
            #"{"id":"assistant-1","timestamp":1780000000100,"type":"message","role":"assistant","status":"completed","sessionId":"session-cache","providerData":{"model":"glm-5.2","messageId":"msg-1"},"message":{"usage":{"input_tokens":113415,"output_tokens":990,"total_tokens":114405,"cache_read_input_tokens":112224}}}"#
        )
        #expect(rows[0].usage.inputTokens == 1_191)
        #expect(rows[0].usage.outputTokens == 990)
        #expect(rows[0].usage.cacheReadTokens == 112_224)
        // The provider-billed total, not input + cache read + output.
        #expect(rows[0].totalTokens == 114_405)
    }

    @Test("Input without a proving total stays unchanged; an explicit zero miss is exclusive")
    func ambiguousAndZeroMiss() {
        let ambiguous = rows(
            #"{"id":"a","timestamp":1780000000100,"type":"message","role":"assistant","status":"completed","sessionId":"s","providerData":{"model":"glm-5.2","messageId":"m"},"message":{"usage":{"inputTokens":7,"outputTokens":2,"cacheTokens":10}}}"#
        )
        #expect(ambiguous[0].usage.inputTokens == 7)
        #expect(ambiguous[0].usage.cacheReadTokens == 10)
        #expect(ambiguous[0].totalTokens == 19)

        let zeroMiss = rows(
            #"{"id":"a","timestamp":1780000000100,"type":"message","role":"assistant","status":"completed","sessionId":"s","providerData":{"model":"glm-5.2","messageId":"m"},"message":{"usage":{"inputTokens":100,"outputTokens":5,"cacheTokens":100,"cachedMissTokens":0}}}"#
        )
        #expect(zeroMiss[0].usage.inputTokens == 0)
        #expect(zeroMiss[0].usage.outputTokens == 5)
        #expect(zeroMiss[0].usage.cacheReadTokens == 100)
        #expect(zeroMiss[0].totalTokens == 105)
    }

    @Test("One usage object is chosen whole, and unfinished or foreign records add nothing")
    func usageSourceAndRecordRules() {
        let rows = rows(
            // message.usage wins over providerData.usage; fields are not merged.
            #"{"id":"a","timestamp":1780000000100,"type":"message","role":"assistant","sessionId":"s","providerData":{"messageId":"m1","usage":{"input_tokens":900,"cache_read_input_tokens":50}},"message":{"model":"hy-coder","usage":{"input_tokens":10,"output_tokens":1}}}"#,
            #"{"id":"b","timestamp":1780000000200,"type":"message","role":"assistant","status":"in_progress","sessionId":"s","providerData":{"messageId":"m2"},"message":{"usage":{"input_tokens":10,"output_tokens":1}}}"#,
            #"{"id":"c","timestamp":1780000000300,"type":"reasoning","sessionId":"s","providerData":{"messageId":"m3","usage":{"input_tokens":10}}}"#,
            #"{"id":"d","timestamp":1780000000400,"type":"message","role":"assistant","sessionId":"s","providerData":{"messageId":"m4"},"message":{"usage":{"input_tokens":0,"output_tokens":0}}}"#,
            "{broken usage",
            // Older builds: no grouping id, bare snake-case usage, no session id or time.
            #"{"type":"function_call","message":{"usage":{"input_tokens":4,"output_tokens":2}}}"#
        )
        #expect(rows.count == 2)
        #expect(rows[0].usage.model == "hy-coder")
        #expect(rows[0].totalTokens == 11)
        #expect(rows[1].sessionKey == nil)
        #expect(rows[1].usage.model == WorkBuddyUsageService.defaultModel)
        #expect(rows[1].usage.timestamp == Self.fallback)
        #expect(rows[1].totalTokens == 6)
    }

    @Test("Records of one response fold to the largest, the later one on a tie")
    func responseFolding() {
        let rows = rows(
            #"{"id":"call-1","timestamp":1780000000100,"type":"function_call","sessionId":"s","providerData":{"model":"glm-5.2","messageId":"m1","usage":{"input_tokens":10,"output_tokens":1}}}"#,
            #"{"id":"msg-1","timestamp":1780000000200,"type":"message","role":"assistant","status":"completed","sessionId":"s","providerData":{"model":"glm-5.2","messageId":"m1","usage":{"input_tokens":10,"output_tokens":5}}}"#,
            #"{"id":"call-2","timestamp":1780000000300,"type":"function_call","sessionId":"s","providerData":{"model":"glm-5.2","messageId":"m1","usage":{"input_tokens":3,"output_tokens":1}}}"#,
            #"{"id":"call-3","timestamp":1780000000400,"type":"function_call","sessionId":"s","providerData":{"model":"glm-5.2","messageId":"m2","usage":{"input_tokens":3,"output_tokens":1}}}"#
        )
        #expect(rows.map(\.totalTokens) == [15, 4])
        #expect(rows[0].usage.timestamp == Date(timeIntervalSince1970: 1_780_000_000.2))

        // The same record copied into another session's file is one response.
        let copy = WorkBuddyUsageService.rows(
            in: Data(#"{"id":"msg-1","timestamp":1780000000200,"type":"message","role":"assistant","status":"completed","sessionId":"copied","providerData":{"model":"glm-5.2","messageId":"m1","usage":{"input_tokens":10,"output_tokens":5}}}"#.utf8),
            fallbackSessionID: "copied",
            fallbackTimestamp: Self.fallback
        )
        #expect(WorkBuddyUsageService.folded(rows + copy).map(\.totalTokens) == [15, 4])
    }

    @Test("Both WorkBuddy homes are scanned, sub-agent transcripts included")
    func fetchFromDisk() async throws {
        let fileManager = FileManager.default
        let home = fileManager.temporaryDirectory
            .appending(path: "workbuddy-home-\(UUID().uuidString)", directoryHint: .isDirectory)
            .resolvingSymlinksInPath()
        defer { try? fileManager.removeItem(at: home) }
        let now = Date()
        let stamp = Int64(now.timeIntervalSince1970 * 1000)
        func record(_ id: String, session: String, output: Int) -> String {
            #"{"id":"\#(id)","timestamp":\#(stamp),"type":"message","role":"assistant","status":"completed","sessionId":"\#(session)","providerData":{"model":"glm-5.2","messageId":"\#(id)"},"message":{"usage":{"input_tokens":100,"output_tokens":\#(output)}}}"#
        }
        let legacy = home.appending(path: ".workbuddy/projects/c-repo", directoryHint: .isDirectory)
        let current = home.appending(path: ".workbuddy-ai/projects/c-repo/s2/subagents", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: legacy, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: current, withIntermediateDirectories: true)
        try Data(record("m1", session: "s1", output: 1).utf8).write(to: legacy.appending(path: "s1.jsonl"))
        try Data(record("m2", session: "s2", output: 2).utf8).write(to: current.appending(path: "agent-a.jsonl"))
        try Data(record("m3", session: "s3", output: 3).utf8).write(to: legacy.appending(path: "notes.txt"))
        // Not a projects tree: never read.
        try fileManager.createDirectory(at: home.appending(path: ".workbuddy/logs"), withIntermediateDirectories: true)
        try Data(record("m4", session: "s4", output: 4).utf8)
            .write(to: home.appending(path: ".workbuddy/logs/x.jsonl"))

        let roots = WorkBuddyUsageService.projectRoots(home: home)
        #expect(roots.map(\.lastPathComponent) == ["projects", "projects"])
        let service = WorkBuddyUsageService(
            projectRoots: roots,
            cache: LocalUsageFileCache<WorkBuddyUsageService.Row>()
        )
        let snapshot = try await service.fetchSnapshot(days: 30, now: now)
        #expect(snapshot.daily.agents.map(\.id) == ["workbuddy"])
        #expect(snapshot.daily.agents.first?.tokens == 203)
        #expect(WorkBuddyUsageService.projectRoots(home: home.appending(path: "missing")).isEmpty)
    }
}
