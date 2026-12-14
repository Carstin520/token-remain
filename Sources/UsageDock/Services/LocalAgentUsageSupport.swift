import Foundation

/// One model response as the app's own local-usage readers report it: the
/// timestamp, the model identity and four token counters. No prompt, reply or
/// tool content is ever part of a row.
struct LocalAgentUsageRow: Sendable, Equatable {
    let timestamp: Date
    let model: String?
    let provider: String?
    let inputTokens: Int64
    let outputTokens: Int64
    let cacheWriteTokens: Int64
    let cacheReadTokens: Int64

    var totalTokens: Int64 {
        inputTokens + outputTokens + cacheWriteTokens + cacheReadTokens
    }
}

/// Folds rows of one agent into the daily and history shape the bundled
/// ccusage helper produces for the agents it reads itself.
enum LocalAgentUsageAggregator {
    static let maximumTokensPerCounter: Int64 = 1_000_000_000_000

    static func earliestDay(days: Int, now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -(max(1, days) - 1), to: today) ?? today
    }

    static func snapshot(
        agentID: String,
        rows: some Sequence<LocalAgentUsageRow>,
        pricingOverrides: [String: CCUsagePricingService.PricingOverride],
        days: Int = 30,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> LocalUsageSnapshot {
        let today = calendar.startOfDay(for: now)
        let earliest = earliestDay(days: days, now: now, calendar: calendar)
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? .distantFuture
        var totals: [Date: Totals] = [:]

        for row in rows {
            guard row.timestamp >= earliest, row.timestamp < end, row.totalTokens > 0 else {
                continue
            }
            let match = row.model.flatMap {
                CCUsagePricingService.matchedPricing(
                    modelName: $0,
                    provider: row.provider,
                    pricingOverrides: pricingOverrides
                )
            }
            let cost = match?.price.estimatedCost(
                inputTokens: row.inputTokens,
                outputTokens: row.outputTokens,
                cacheCreationTokens: row.cacheWriteTokens,
                cacheReadTokens: row.cacheReadTokens
            ) ?? 0
            totals[calendar.startOfDay(for: row.timestamp), default: Totals()].add(
                row,
                model: row.model ?? "<unknown-model>",
                cost: cost,
                unpriced: match == nil && !isLocalProvider(row.provider)
            )
        }

        let historyDays = totals.keys.sorted().map { day in
            let value = totals[day] ?? Totals()
            return DailyUsageHistory.Day(
                date: day,
                agents: [DailyUsageHistory.Agent(
                    id: agentID,
                    tokens: value.tokens,
                    cost: value.cost,
                    unpricedModels: value.unpricedModels.sorted(),
                    models: value.models.values.sorted { $0.id < $1.id }
                )]
            )
        }
        return LocalUsageSnapshot(
            daily: DailyUsage(
                date: dayFormatter.string(from: today),
                agents: totals[today].map { value in
                    [DailyUsage.Agent(
                        id: agentID,
                        tokens: value.tokens,
                        estimatedCost: value.cost,
                        unpricedModels: value.unpricedModels.sorted()
                    )]
                } ?? [],
                capturedAt: now
            ),
            history: DailyUsageHistory(days: historyDays, capturedAt: now)
        )
    }

    /// Model and provider names are identifiers, never free text: trimmed,
    /// stripped of control characters and bounded.
    static func sanitizedIdentifier(_ value: String?, maximumLength: Int) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let scalars = trimmed.unicodeScalars
            .filter { !CharacterSet.controlCharacters.contains($0) }
        let sanitized = String(String.UnicodeScalarView(scalars)).prefix(maximumLength)
        return sanitized.isEmpty ? nil : String(sanitized)
    }

    static func clampedCount(_ value: Double?) -> Int64 {
        guard let value, value.isFinite, value > 0 else { return 0 }
        return Int64(min(value, Double(maximumTokensPerCounter)))
    }

    private struct Totals {
        var tokens: Int64 = 0
        var cost: Double = 0
        var unpricedModels = Set<String>()
        var models: [String: DailyUsageHistory.ModelUsage] = [:]

        mutating func add(_ row: LocalAgentUsageRow, model: String, cost: Double, unpriced: Bool) {
            let addition = row.totalTokens
            tokens = addition > Int64.max - tokens ? Int64.max : tokens + addition
            self.cost += max(0, cost)
            if unpriced { unpricedModels.insert(model) }
            let usage = DailyUsageHistory.ModelUsage(
                id: model,
                inputTokens: row.inputTokens,
                outputTokens: row.outputTokens,
                cacheTokens: row.cacheWriteTokens + row.cacheReadTokens,
                cost: max(0, cost),
                cacheWriteTokens: row.cacheWriteTokens,
                cacheReadTokens: row.cacheReadTokens
            )
            let id = model.lowercased()
            models[id] = models[id].map { $0.adding(usage, id: model, constituentCount: 1) } ?? usage
        }
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static func isLocalProvider(_ value: String?) -> Bool {
        guard let value else { return false }
        let normalized = value.lowercased()
        return normalized.contains("ollama")
            || normalized.contains("lmstudio")
            || normalized.contains("lm-studio")
            || normalized == "local"
    }
}

/// A transcript on disk, identified for caching by size and modification time.
struct LocalUsageFile: Sendable, Equatable {
    let url: URL
    let size: Int
    let modified: Date
}

enum LocalUsageFiles {
    /// Regular `.jsonl` files under each root that `include` accepts.
    /// Symbolic links are not followed, and the scan is bounded.
    static func jsonl(
        in roots: [URL],
        maximumFiles: Int,
        maximumFileBytes: Int,
        fileManager: FileManager = .default,
        include: (URL) -> Bool = { _ in true }
    ) -> [LocalUsageFile] {
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey
        ]
        var result: [LocalUsageFile] = []
        var seen = Set<String>()
        for root in roots {
            guard result.count < maximumFiles,
                  let enumerator = fileManager.enumerator(
                    at: root,
                    includingPropertiesForKeys: Array(keys),
                    options: [.skipsPackageDescendants]
                  ) else { continue }
            while let url = enumerator.nextObject() as? URL, result.count < maximumFiles {
                guard url.pathExtension.caseInsensitiveCompare("jsonl") == .orderedSame,
                      include(url),
                      let values = try? url.resourceValues(forKeys: keys),
                      values.isRegularFile == true,
                      values.isSymbolicLink != true,
                      let size = values.fileSize, size > 0, size <= maximumFileBytes,
                      seen.insert(url.path).inserted else { continue }
                result.append(LocalUsageFile(
                    url: url,
                    size: size,
                    modified: values.contentModificationDate ?? .distantPast
                ))
            }
        }
        return result.sorted { $0.url.path < $1.url.path }
    }

    /// Calls `body` with each non-empty line that contains `marker`, without
    /// copying the file. Lines without it (prompts, tool output) are skipped
    /// before any JSON decoding.
    static func forEachLine(of data: Data, containing marker: String, _ body: (Data) -> Void) {
        let needle = Data(marker.utf8)
        data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            guard let base = buffer.baseAddress else { return }
            var lineStart = 0
            func consume(_ end: Int) {
                defer { lineStart = end + 1 }
                guard end > lineStart else { return }
                let line = Data(
                    bytesNoCopy: UnsafeMutableRawPointer(mutating: base + lineStart),
                    count: end - lineStart,
                    deallocator: .none
                )
                if line.range(of: needle) != nil { body(line) }
            }
            for index in 0..<buffer.count where buffer[index] == 0x0A {
                consume(index)
            }
            consume(buffer.count)
        }
    }
}

/// Transcripts hold whole conversations, so a file whose size and modification
/// time did not change is not parsed again. Only token rows are kept, in
/// memory, for files still present in the last scan.
actor LocalUsageFileCache<Row: Sendable> {
    private struct Entry {
        let size: Int
        let modified: Date
        let rows: [Row]
    }

    private var entries: [String: Entry] = [:]

    func rows(for file: LocalUsageFile) -> [Row]? {
        guard let entry = entries[file.url.path],
              entry.size == file.size, entry.modified == file.modified else { return nil }
        return entry.rows
    }

    func store(_ rows: [Row], for file: LocalUsageFile) {
        entries[file.url.path] = Entry(size: file.size, modified: file.modified, rows: rows)
    }

    func retain(only paths: Set<String>) {
        entries = entries.filter { paths.contains($0.key) }
    }
}
