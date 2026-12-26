import Foundation
import OSLog

/// Grok Bot(`com.anysphere.sand`,SpaceXAI 出品,跑在 Cursor 后端)周额度直查。
/// 与 Grok CLI(`GrokUsageService`,cli-chat-proxy.grok.com)是两条独立链路。
///
/// 凭证:先用 Grok Bot 自己的登录(`GrokBotAuthReader`,用户授权一次后可读),
/// 读不到再复用 `CursorAuthReader` 拿到的 Cursor IDE access token;后者只有在
/// 两边登录同一个 Cursor 账户时才是 Grok Bot 的额度。绝不代刷 token;过期时
/// 提示打开 Grok Bot 让它自己续期。
struct GrokBotUsageService {
    enum ServiceError: LocalizedError, Sendable, Equatable {
        case notLoggedIn
        case staleLogin
        case requestFailed(Int)
        case invalidResponse
        /// 响应里没有 `usage_percent`:该账户没有 Grok Bot 周额度。
        case noWeeklyAllowance
        /// 团队共享池:Grok Bot 自己也不展示周百分比,这里同样不伪造一个。
        case pooledAllowance
        /// 登录凭证已加密,读取需要用户在卡片上主动授权一次,不是"未登录"。
        case cursorLoginNeedsAuthorization
        /// 加密凭证无法解开(钥匙串条目缺失或解出的不是 token)。
        case cursorLoginUnreadable

        var errorDescription: String? {
            switch self {
            case .notLoggedIn:
                return L10n.text("service.grok_bot.not_logged_in")
            case .staleLogin:
                return L10n.format("service.common.stale_login_reopen", "Grok Bot")
            case .requestFailed(let status):
                return L10n.format("service.common.request_failed", "Grok Bot", status)
            case .invalidResponse:
                return L10n.format("service.common.invalid_response", "Grok Bot")
            case .noWeeklyAllowance:
                return L10n.text("service.grok_bot.no_weekly_allowance")
            case .pooledAllowance:
                return L10n.text("service.grok_bot.pooled_allowance")
            case .cursorLoginNeedsAuthorization:
                return L10n.text("service.grok_bot.cursor_login_authorization")
            case .cursorLoginUnreadable:
                return L10n.text("service.cursor.encrypted_login_unreadable")
            }
        }
    }

    private static let usageURL = URL(string: "https://api2.cursor.sh/aiserver.v1.DashboardService/GetSandUsageStatus")!
    private static let logger = Logger(subsystem: "com.jamesli.usagedock", category: "GrokBotUsage")

    typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    var loadAuth: @Sendable (Date, KeychainRead.Interaction) async -> CursorAuthReader.Resolution = {
        let own = GrokBotAuthReader().resolve(interaction: $1)
        if case .token = own { return own }
        // 没有 Grok Bot 登录时才允许为 Cursor 弹授权框,一次点击最多一个弹窗。
        var hasOwnLogin = true
        if case .missing = own { hasOwnLogin = false }
        let cursor = await CursorAuthReader().resolve(now: $0, interaction: hasOwnLogin ? .disallowed : $1)
        if case .token = cursor { return cursor }
        return hasOwnLogin ? own : cursor
    }
    /// 单次请求 10 秒;整轮刷新另由 `UsageStore.fetchAux` 的 `AsyncDeadline` 兜底,
    /// 超时只保留旧缓存,不等于凭证失效。
    var transport: Transport = { try await URLSession.shared.data(for: $0) }

    /// - Parameter keychainInteraction: `.allowed` only from the explicit
    ///   授权只读访问 action; background refresh never shows a prompt.
    func fetch(
        now: Date = .now,
        keychainInteraction: KeychainRead.Interaction = .disallowed
    ) async throws -> ProviderQuota {
        let auth: CursorAuthReader.Auth
        switch await loadAuth(now, keychainInteraction) {
        case .token(let resolved): auth = resolved
        case .sealed(.authorizationRequired): throw ServiceError.cursorLoginNeedsAuthorization
        case .sealed(.unreadable): throw ServiceError.cursorLoginUnreadable
        case .missing: throw ServiceError.notLoggedIn
        }
        if let expiry = JWT.expiry(auth.accessToken), expiry <= now {
            Self.logger.info("Grok Bot access token expired; waiting for its owner app to renew it")
            throw ServiceError.staleLogin
        }

        var request = URLRequest(url: Self.usageURL)
        request.httpMethod = "POST"
        request.httpBody = Data("{}".utf8)
        request.timeoutInterval = 10
        request.setValue("Bearer \(auth.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")

        let (data, response) = try await transport(request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else {
            throw ServiceError.invalidResponse
        }
        switch http.statusCode {
        case 200..<300:
            break
        case 401, 403:
            throw ServiceError.staleLogin
        default:
            throw ServiceError.requestFailed(http.statusCode)
        }
        let quota = try GrokBotUsageParser.parse(data, now: now)
        Self.logger.info("Grok Bot quota served by DashboardService API")
        return quota
    }
}

/// GetSandUsageStatus(Connect JSON,字段为 lowerCamelCase)→ ProviderQuota。
/// 与 Grok Bot 自己的映射一致:`usagePercent` 为周已用百分比(0–100,Grok Bot
/// 只做 `max(_, 0)`),`nextResetTimestampUtc` 为下次周重置
/// (google.protobuf.Timestamp,JSON 中是 RFC 3339 字符串);共享企业池或
/// 缺 `usagePercent` 时 Grok Bot 不展示周额度,这里抛对应错误而不是显示 0%。
/// 计划名优先 `grokPlanLabel`(如 `super`、`unified_ultra`),缺省回落
/// `cursorPlanName`。
enum GrokBotUsageParser {
    static let weeklyWindowMinutes = 7 * 24 * 60

    static func parse(_ data: Data, now: Date = .now) throws -> ProviderQuota {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw GrokBotUsageService.ServiceError.invalidResponse
        }
        if object["usesPooledEnterpriseAllowance"] as? Bool == true {
            throw GrokBotUsageService.ServiceError.pooledAllowance
        }
        guard let usagePercent = number(object["usagePercent"]), usagePercent.isFinite else {
            throw GrokBotUsageService.ServiceError.noWeeklyAllowance
        }
        let resetsAt = timestamp(object["nextResetTimestampUtc"])
            .flatMap { $0.timeIntervalSince1970 > 0 ? $0 : nil }
        return ProviderQuota(
            provider: .grokBot,
            primary: QuotaWindow(
                usedPercent: min(100, max(0, usagePercent)),
                windowMinutes: weeklyWindowMinutes,
                resetsAt: resetsAt
            ),
            secondary: nil,
            planName: planLabel(object["grokPlanLabel"] as? String)
                ?? planLabel(object["cursorPlanName"] as? String),
            capturedAt: now
        )
    }

    /// "unified_ultra" → "Unified Ultra";"super" → "Super"。
    static func planLabel(_ value: String?) -> String? {
        CursorAPIUsageParser.planLabel(value?.replacingOccurrences(of: "_", with: " "))
    }

    /// protobuf JSON 的 Timestamp 小数位可为 0/3/6/9;Foundation 的
    /// ISO8601DateFormatter 只认毫秒,先把小数截到 3 位再解析。
    static func timestamp(_ value: Any?) -> Date? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            return nil
        }
        let normalized = text.replacingOccurrences(
            of: #"\.(\d{1,3})\d*"#,
            with: ".$1",
            options: .regularExpression
        )
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: normalized) ?? ISO8601DateFormatter().date(from: normalized)
    }

    private static func number(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String { return Double(text) }
        return nil
    }
}
