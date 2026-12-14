import Foundation

/// Reads WorkBuddy session transcripts, `~/.workbuddy/projects/**/*.jsonl` and
/// WorkBuddy 5.5's `~/.workbuddy-ai/projects/**/*.jsonl`, without decoding
/// prompts, replies, reasoning, tool arguments or tool output. The Decodable
/// allowlist below carries only record identity, type, role, status, model,
/// timestamp and token counters.
///
/// The accounting follows tokscale's Tencent Buddy parser
/// (github.com/junhoyeo/tokscale, MIT, `sessions/tencent_buddy.rs`):
///
/// - a model response is an assistant `message` or a `function_call`; either
///   may carry the response's usage, and a record with an explicit status
///   other than `completed` contributes none;
/// - exactly one usage object is read, in the order `message.usage`,
///   `providerData.usage`, `providerData.rawUsage`; fields of different
///   objects are never merged;
/// - records of one response share `providerData.messageId`; the record with
///   the largest total wins, the later one on a tie.
///
/// The aggregate `workbuddy.db` of older installs is not read: its
/// `session_usage.used` has no model and no per-response time.
struct WorkBuddyUsageService {
    static let agentID = "workbuddy"
    static let defaultModel = "workbuddy"
    static let maximumFiles = 5_000
    static let maximumFileBytes = 64 * 1024 * 1024
    static let cache = LocalUsageFileCache<Row>()

    /// One usage-bearing record. `sessionKey` folds the records of one
    /// response; `copyKey` folds the same record copied into another file.
    struct Row: Sendable, Equatable {
        let sessionKey: String?
        let copyKey: String?
        let usage: LocalAgentUsageRow
        let reasoningTokens: Int64

        /// Tencent Buddy reasoning is an additive bucket.
        var totalTokens: Int64 { usage.totalTokens }
    }

    static func projectRoots(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) -> [URL] {
        var seen = Set<String>()
        return [".workbuddy", ".workbuddy-ai"].compactMap { name in
            let root = home
                .appending(path: "\(name)/projects", directoryHint: .isDirectory)
                .standardizedFileURL
                .resolvingSymlinksInPath()
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: root.path, isDirectory: &isDirectory),
                  isDirectory.boolValue,
                  seen.insert(root.path).inserted else { return nil }
            return root
        }
    }

    private let projectRoots: [URL]
    private let pricingService: CCUsagePricingService
    private let fileManager: FileManager
    private let cache: LocalUsageFileCache<Row>

    init(
        projectRoots: [URL],
        pricingService: CCUsagePricingService = .shared,
        fileManager: FileManager = .default,
        cache: LocalUsageFileCache<Row> = WorkBuddyUsageService.cache
    ) {
        self.projectRoots = projectRoots
        self.pricingService = pricingService
        self.fileManager = fileManager
        self.cache = cache
    }

    func fetchSnapshot(days: Int = 30, now: Date = .now) async throws -> LocalUsageSnapshot {
        let prices = await pricingService.pricingSnapshot(now: now)
        let earliest = LocalAgentUsageAggregator.earliestDay(days: days, now: now)
        // A file last written before the window cannot hold a turn inside it.
        let files = LocalUsageFiles.jsonl(
            in: projectRoots,
            maximumFiles: Self.maximumFiles,
            maximumFileBytes: Self.maximumFileBytes,
            fileManager: fileManager
        ).filter { $0.modified >= earliest }
        var rows: [Row] = []
        for file in files {
            try Task.checkCancellation()
            if let cached = await cache.rows(for: file) {
                rows += cached
                continue
            }
            guard let data = try? Data(contentsOf: file.url, options: [.mappedIfSafe]),
                  data.count <= Self.maximumFileBytes else { continue }
            let parsed = Self.rows(
                in: data,
                fallbackSessionID: file.url.deletingPathExtension().lastPathComponent,
                fallbackTimestamp: file.modified
            )
            await cache.store(parsed, for: file)
            rows += parsed
        }
        await cache.retain(only: Set(files.map(\.url.path)))
        return LocalAgentUsageAggregator.snapshot(
            agentID: Self.agentID,
            rows: Self.folded(rows).map(\.usage),
            pricingOverrides: prices,
            days: days,
            now: now
        )
    }

    /// Usage-bearing records of one transcript, already folded per response.
    static func rows(
        in data: Data,
        fallbackSessionID: String,
        fallbackTimestamp: Date
    ) -> [Row] {
        let decoder = JSONDecoder()
        var rows: [Row] = []
        // Every usage alias contains "sage" or "Usage"; "sage" covers both.
        LocalUsageFiles.forEachLine(of: data, containing: "sage") { line in
            guard let record = try? decoder.decode(Line.self, from: line),
                  let row = record.row(
                    fallbackSessionID: fallbackSessionID,
                    fallbackTimestamp: fallbackTimestamp
                  ) else { return }
            rows.append(row)
        }
        return folded(rows)
    }

    /// Folds records that describe the same response: the larger total wins,
    /// the later record on a tie. Either key may match, so a copy in another
    /// file folds too.
    static func folded(_ rows: [Row]) -> [Row] {
        var result: [Row?] = []
        var indexBySessionKey: [String: Int] = [:]
        var indexByCopyKey: [String: Int] = [:]
        for row in rows {
            let existing = row.sessionKey.flatMap { indexBySessionKey[$0] }
                ?? row.copyKey.flatMap { indexByCopyKey[$0] }
            let index: Int
            if let existing {
                index = existing
                if let current = result[existing], row.totalTokens >= current.totalTokens {
                    result[existing] = row
                }
            } else {
                index = result.count
                result.append(row)
            }
            if let key = row.sessionKey { indexBySessionKey[key] = index }
            if let key = row.copyKey { indexByCopyKey[key] = index }
        }
        return result.compactMap { $0 }
    }

    private struct Line: Decodable {
        let id: String?
        let timestamp: Double?
        let type: String?
        let role: String?
        let status: String?
        let sessionID: String?
        let message: Message?
        let providerData: ProviderData?

        enum CodingKeys: String, CodingKey {
            case id, timestamp, type, role, status, message, providerData
            case sessionID = "sessionId"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try? container.decodeIfPresent(String.self, forKey: .id)
            timestamp = try? container.decodeIfPresent(Double.self, forKey: .timestamp)
            type = try? container.decodeIfPresent(String.self, forKey: .type)
            role = try? container.decodeIfPresent(String.self, forKey: .role)
            status = try? container.decodeIfPresent(String.self, forKey: .status)
            sessionID = try? container.decodeIfPresent(String.self, forKey: .sessionID)
            message = try? container.decodeIfPresent(Message.self, forKey: .message)
            providerData = try? container.decodeIfPresent(ProviderData.self, forKey: .providerData)
        }

        func row(fallbackSessionID: String, fallbackTimestamp: Date) -> Row? {
            let isAssistantMessage = type == "message" && role == "assistant"
            guard isAssistantMessage || type == "function_call" else { return nil }
            if let status, status != "completed" { return nil }
            guard let tokens = (message?.usage ?? providerData?.usage ?? providerData?.rawUsage)?
                .breakdown else { return nil }

            // The first model field present decides, even when it is blank.
            let chosenModel = providerData?.model ?? providerData?.requestModelID ?? message?.model
            let model = LocalAgentUsageAggregator.sanitizedIdentifier(chosenModel, maximumLength: 512)
                ?? WorkBuddyUsageService.defaultModel
            let session = sessionID ?? fallbackSessionID
            let responseKey = providerData?.messageID ?? providerData?.traceID ?? id
            let sessionKey = responseKey.map { "\(session.prefix(256)):\($0.prefix(256))" }
            let milliseconds = timestamp.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            var copyKey: String?
            if let providerID = providerData?.messageID, let id, let milliseconds,
               !providerID.trimmingCharacters(in: .whitespaces).isEmpty,
               !id.trimmingCharacters(in: .whitespaces).isEmpty {
                copyKey = "\(Int64(milliseconds)):\(providerID.prefix(256))\u{0}\(id.prefix(256))"
            }
            return Row(
                sessionKey: sessionKey,
                copyKey: copyKey,
                usage: LocalAgentUsageRow(
                    timestamp: milliseconds.map { Date(timeIntervalSince1970: $0 / 1000) }
                        ?? fallbackTimestamp,
                    model: model,
                    provider: nil,
                    inputTokens: tokens.input,
                    // The public output bucket includes reasoning.
                    outputTokens: tokens.output + tokens.reasoning,
                    cacheWriteTokens: tokens.cacheWrite,
                    cacheReadTokens: tokens.cacheRead
                ),
                reasoningTokens: tokens.reasoning
            )
        }
    }

    private struct Message: Decodable {
        let model: String?
        let usage: Usage?

        enum CodingKeys: String, CodingKey { case model, usage }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            model = try? container.decodeIfPresent(String.self, forKey: .model)
            usage = try? container.decodeIfPresent(Usage.self, forKey: .usage)
        }
    }

    private struct ProviderData: Decodable {
        let model: String?
        let requestModelID: String?
        let messageID: String?
        let traceID: String?
        let usage: Usage?
        let rawUsage: Usage?

        enum CodingKeys: String, CodingKey {
            case model, usage, rawUsage
            case requestModelID = "requestModelId"
            case messageID = "messageId"
            case traceID = "traceId"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            model = try? container.decodeIfPresent(String.self, forKey: .model)
            requestModelID = try? container.decodeIfPresent(String.self, forKey: .requestModelID)
            messageID = try? container.decodeIfPresent(String.self, forKey: .messageID)
            traceID = try? container.decodeIfPresent(String.self, forKey: .traceID)
            usage = try? container.decodeIfPresent(Usage.self, forKey: .usage)
            rawUsage = try? container.decodeIfPresent(Usage.self, forKey: .rawUsage)
        }
    }

    struct Breakdown: Equatable {
        let input: Int64
        let output: Int64
        let cacheRead: Int64
        let cacheWrite: Int64
        let reasoning: Int64
    }

    /// The usage aliases WorkBuddy and CodeBuddy builds have written, in the
    /// parser's precedence. A missing field and an explicit zero differ.
    private struct Usage: Decodable {
        private let values: [String: Int64]

        private struct Key: CodingKey {
            let stringValue: String
            var intValue: Int? { nil }
            init?(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }

        private static let fields: Set<String> = [
            "cachedMissTokens", "cacheMissTokens",
            "input_tokens", "inputTokens", "prompt_tokens",
            "total_tokens", "totalTokens",
            "output_tokens", "outputTokens", "completion_tokens",
            "cache_read_input_tokens", "cacheReadInputTokens", "cacheTokens",
            "prompt_cache_hit_tokens", "cached_tokens",
            "cache_creation_input_tokens", "cacheCreationInputTokens",
            "cachedWriteTokens", "prompt_cache_write_tokens",
            "completion_thinking_tokens", "completionThinkingTokens", "reasoningTokens"
        ]

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: Key.self)
            var values: [String: Int64] = [:]
            for key in container.allKeys where Self.fields.contains(key.stringValue) {
                guard let number = try? container.decode(Double.self, forKey: key),
                      number.isFinite else { continue }
                let limit = Double(LocalAgentUsageAggregator.maximumTokensPerCounter)
                values[key.stringValue] = Int64(max(-limit, min(limit, number)))
            }
            self.values = values
        }

        private func firstOption(_ keys: [String]) -> Int64? {
            keys.lazy.compactMap { values[$0] }.first
        }

        private func firstPresent(_ keys: [String]) -> Int64 {
            max(0, firstOption(keys) ?? 0)
        }

        private func firstPositive(_ keys: [String]) -> Int64 {
            max(0, keys.lazy.compactMap { values[$0] }.first { $0 > 0 } ?? firstOption(keys) ?? 0)
        }

        var breakdown: Breakdown? {
            let cacheRead = firstPositive([
                "cache_read_input_tokens", "cacheReadInputTokens", "cacheTokens",
                "prompt_cache_hit_tokens", "cached_tokens"
            ])
            let output = firstPresent(["output_tokens", "outputTokens", "completion_tokens"])
            let cacheWrite = firstPositive([
                "cache_creation_input_tokens", "cacheCreationInputTokens",
                "cachedWriteTokens", "prompt_cache_write_tokens"
            ])
            let reasoning = firstPresent([
                "completion_thinking_tokens", "completionThinkingTokens", "reasoningTokens"
            ])
            var cacheReadCounted = cacheRead
            var input = exclusiveInput(
                cacheRead: cacheRead, cacheWrite: cacheWrite, reasoning: reasoning, output: output
            )
            if input < 0 {
                // A total that proves the input inclusive, with more cache
                // reads than input: keep the reported total rather than a
                // negative bucket.
                cacheReadCounted = max(0, cacheRead + input)
                input = 0
            }
            let total = input + output + cacheReadCounted + cacheWrite + reasoning
            return total > 0
                ? Breakdown(
                    input: input, output: output, cacheRead: cacheReadCounted,
                    cacheWrite: cacheWrite, reasoning: reasoning
                )
                : nil
        }

        /// `cachedMissTokens` / `cacheMissTokens` already exclude cached
        /// input. Other input fields are ambiguous unless a reported total
        /// proves they include the cache reads; only then are those removed.
        private func exclusiveInput(
            cacheRead: Int64, cacheWrite: Int64, reasoning: Int64, output: Int64
        ) -> Int64 {
            if let miss = firstOption(["cachedMissTokens", "cacheMissTokens"]) {
                return max(0, miss)
            }
            let input = firstPresent(["input_tokens", "inputTokens", "prompt_tokens"])
            guard let total = firstOption(["total_tokens", "totalTokens"]) else { return input }
            let inclusiveTotal = input + output
            let exclusiveTotal = inclusiveTotal + cacheRead + cacheWrite + reasoning
            if cacheRead > 0, max(0, total) == inclusiveTotal, inclusiveTotal != exclusiveTotal {
                return input - cacheRead
            }
            return input
        }
    }
}
