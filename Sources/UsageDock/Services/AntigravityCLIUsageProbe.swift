import Foundation

/// Antigravity 官方命令行 `agy usage --json`:用它自己的登录取额度并自行续期,
/// 不需要桌面版在运行。响应里的配额桶交给 `AntigravityUsageParser`。
struct AntigravityCLIUsageProbe {
    enum ProbeError: Error {
        case notInstalled
    }

    /// 实测约 3.5 秒;留出网络慢的余量,仍远小于整轮的 90 秒上限。
    static let timeout: TimeInterval = 25

    var executable: @Sendable () -> URL? = { ProviderCLIExecutableResolver.resolve(named: "agy") }
    var run: @Sendable (URL) async throws -> Data = { executable in
        try await ProviderCLIExecutableResolver.run(
            executable, arguments: ["usage", "--json"], timeout: Self.timeout
        )
    }

    func fetch(now: Date = .now) async throws -> ProviderQuota {
        guard let executable = executable() else { throw ProbeError.notInstalled }
        return try AntigravityUsageParser.parse(try await run(executable), now: now)
    }
}
