import Foundation

/// Where MiniMax Code (`mcode`) keeps its data, resolved the way the CLI does:
/// a non-empty `MINIMAX_DATA_DIR`, else `MAVIS_DATA_DIR`, otherwise
/// `~/.minimax`, the earlier `~/.mavis`, and every `-<profile>` variant of
/// either. `~/.mavis` is often a link to `~/.minimax`, so a store is listed
/// once by its real path. Only directories that hold a `v2/sessions` tree
/// count, which also keeps the installer's `~/.minimax-code` out.
enum MiniMaxCodeDataDirectories {
    static let environmentKeys = ["MINIMAX_DATA_DIR", "MAVIS_DATA_DIR"]
    static let maximumProfiles = 32

    static func sessionRoots(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) -> [URL] {
        var candidates: [URL] = []
        let override = environmentKeys.lazy
            .compactMap { environment[$0]?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        if let override {
            candidates.append(
                URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
            )
        } else {
            let names = (try? fileManager.contentsOfDirectory(atPath: home.path)) ?? []
            let profiles = names
                .filter { $0.hasPrefix(".minimax-") || $0.hasPrefix(".mavis-") }
                .sorted()
                .prefix(maximumProfiles)
            candidates = ([".minimax", ".mavis"] + profiles).map {
                home.appending(path: $0, directoryHint: .isDirectory)
            }
        }

        var seen = Set<String>()
        return candidates.compactMap { candidate in
            let root = candidate
                .appending(path: "v2/sessions", directoryHint: .isDirectory)
                .standardizedFileURL
                .resolvingSymlinksInPath()
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: root.path, isDirectory: &isDirectory),
                  isDirectory.boolValue,
                  seen.insert(root.path).inserted else { return nil }
            return root
        }
    }
}

/// Reads MiniMax Code session histories without decoding prompts, replies,
/// tool calls or tool output. The Decodable allowlist below carries only the
/// message identity, role, model, provider, timestamp and token counters.
///
/// A session directory `v2/sessions/<yyyy>/<mm>/<dd>/<dir>/` holds
/// `messages.jsonl`, the active history, and `snapshots/*.jsonl`, the whole
/// history before each compaction. Compaction keeps the identity of every
/// message it retains, so an assistant message is counted once per session by
/// its `message_id`. The runtime's SQLite projection is not read: it records
/// no model and its writes are best effort.
struct MiniMaxCodeUsageService {
    /// The MiniMax provider's own local-usage id (`Provider.ccusageAgentID`),
    /// so these tokens sit beside the MiniMax quota the way Kimi CLI's do.
    static let agentID = "minimax"
    static let maximumFiles = 5_000
    static let maximumFileBytes = 64 * 1024 * 1024
    static let cache = LocalUsageFileCache<Row>()

    /// One assistant turn's counters, keyed for de-duplication.
    struct Row: Sendable, Equatable {
        let key: String
        let usage: LocalAgentUsageRow
    }

    private let sessionRoots: [URL]
    private let pricingService: CCUsagePricingService
    private let fileManager: FileManager
    private let cache: LocalUsageFileCache<Row>

    init(
        sessionRoots: [URL],
        pricingService: CCUsagePricingService = .shared,
        fileManager: FileManager = .default,
        cache: LocalUsageFileCache<Row> = MiniMaxCodeUsageService.cache
    ) {
        self.sessionRoots = sessionRoots
        self.pricingService = pricingService
        self.fileManager = fileManager
        self.cache = cache
    }

    func fetchSnapshot(days: Int = 30, now: Date = .now) async throws -> LocalUsageSnapshot {
        let prices = await pricingService.pricingSnapshot(now: now)
        let earliest = LocalAgentUsageAggregator.earliestDay(days: days, now: now)
        // A file last written before the window cannot hold a turn inside it.
        let files = Self.sessionFiles(in: sessionRoots, fileManager: fileManager)
            .filter { $0.modified >= earliest }
        var rowsBySession: [String: [Row]] = [:]
        for file in files {
            try Task.checkCancellation()
            let rows: [Row]
            if let cached = await cache.rows(for: file) {
                rows = cached
            } else {
                guard let data = try? Data(contentsOf: file.url, options: [.mappedIfSafe]),
                      data.count <= Self.maximumFileBytes else { continue }
                rows = Self.rows(in: data)
                await cache.store(rows, for: file)
            }
            rowsBySession[Self.session(of: file.url), default: []] += rows
        }
        await cache.retain(only: Set(files.map(\.url.path)))
        return Self.snapshot(
            rowsBySession: rowsBySession,
            pricingOverrides: prices,
            days: days,
            now: now
        )
    }

    /// `messages.jsonl` and `snapshots/*.jsonl` under each sessions root.
    static func sessionFiles(
        in roots: [URL],
        fileManager: FileManager = .default
    ) -> [LocalUsageFile] {
        LocalUsageFiles.jsonl(
            in: roots,
            maximumFiles: maximumFiles,
            maximumFileBytes: maximumFileBytes,
            fileManager: fileManager
        ) { url in
            url.lastPathComponent == "messages.jsonl"
                || url.deletingLastPathComponent().lastPathComponent == "snapshots"
        }
    }

    /// The session directory shared by `messages.jsonl` and its snapshots.
    static func session(of url: URL) -> String {
        let parent = url.deletingLastPathComponent()
        return (parent.lastPathComponent == "snapshots" ? parent.deletingLastPathComponent() : parent).path
    }

    /// Assistant turns that report tokens, one per line of a history file.
    static func rows(in data: Data) -> [Row] {
        let decoder = JSONDecoder()
        var rows: [Row] = []
        LocalUsageFiles.forEachLine(of: data, containing: #""usage""#) { line in
            if let row = (try? decoder.decode(Line.self, from: line))?.row {
                rows.append(row)
            }
        }
        return rows
    }

    static func snapshot(
        rowsBySession: [String: [Row]],
        pricingOverrides: [String: CCUsagePricingService.PricingOverride],
        days: Int = 30,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> LocalUsageSnapshot {
        var counted: [LocalAgentUsageRow] = []
        for session in rowsBySession.keys.sorted() {
            var seen = Set<String>()
            for row in rowsBySession[session] ?? [] where seen.insert(row.key).inserted {
                counted.append(row.usage)
            }
        }
        return LocalAgentUsageAggregator.snapshot(
            agentID: agentID,
            rows: counted,
            pricingOverrides: pricingOverrides,
            days: days,
            now: now,
            calendar: calendar
        )
    }

    private struct Line: Decodable {
        let messageID: String?
        let message: Message?

        enum CodingKeys: String, CodingKey {
            case messageID = "message_id"
            case message
        }

        var row: Row? {
            guard let message,
                  message.role == "assistant",
                  let usage = message.usage,
                  let timestamp = message.timestamp else { return nil }
            let model = LocalAgentUsageAggregator.sanitizedIdentifier(message.model, maximumLength: 512)
            let identity = messageID?.trimmingCharacters(in: .whitespacesAndNewlines)
            // Without an id, the turn's own figures stand in so a snapshot and
            // the active history still agree on which turn this is.
            let key = identity.flatMap { $0.isEmpty ? nil : "id:\($0.prefix(256))" }
                ?? "at:\(Int64(timestamp.timeIntervalSince1970 * 1000))|\(model ?? "")|\(usage.input)|\(usage.output)"
            return Row(
                key: key,
                usage: LocalAgentUsageRow(
                    timestamp: timestamp,
                    model: model,
                    provider: LocalAgentUsageAggregator.sanitizedIdentifier(
                        message.provider,
                        maximumLength: 128
                    ),
                    inputTokens: usage.input,
                    outputTokens: usage.output,
                    cacheWriteTokens: usage.cacheWrite,
                    cacheReadTokens: usage.cacheRead
                )
            )
        }
    }

    private struct Message: Decodable {
        let role: String?
        let model: String?
        let provider: String?
        let timestamp: Date?
        let usage: Usage?

        enum CodingKeys: String, CodingKey {
            case role, model, provider, timestamp, usage
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            role = try? container.decodeIfPresent(String.self, forKey: .role)
            model = try? container.decodeIfPresent(String.self, forKey: .model)
            provider = try? container.decodeIfPresent(String.self, forKey: .provider)
            usage = try? container.decodeIfPresent(Usage.self, forKey: .usage)
            if let number = try? container.decodeIfPresent(Double.self, forKey: .timestamp) {
                // Milliseconds since 1970; seconds are accepted too.
                let seconds = number < 1_000_000_000_000 ? number : number / 1000
                timestamp = number.isFinite && number > 0
                    ? Date(timeIntervalSince1970: seconds)
                    : nil
            } else if let text = try? container.decodeIfPresent(String.self, forKey: .timestamp) {
                let fractional = ISO8601DateFormatter()
                fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                timestamp = fractional.date(from: text) ?? ISO8601DateFormatter().date(from: text)
            } else {
                timestamp = nil
            }
        }
    }

    /// pi-style usage: cache reads and writes are reported beside `input`,
    /// not inside it, and reasoning is already part of `output`.
    private struct Usage: Decodable {
        let input: Int64
        let output: Int64
        let cacheRead: Int64
        let cacheWrite: Int64

        enum CodingKeys: String, CodingKey {
            case input, output, cacheRead, cacheWrite
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            func count(_ key: CodingKeys) -> Int64 {
                LocalAgentUsageAggregator.clampedCount(
                    try? container.decodeIfPresent(Double.self, forKey: key)
                )
            }
            input = count(.input)
            output = count(.output)
            cacheRead = count(.cacheRead)
            cacheWrite = count(.cacheWrite)
        }
    }
}
