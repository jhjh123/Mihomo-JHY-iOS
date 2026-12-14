// 隧道管理：主 App 侧负责创建/配置/启停 NetworkExtension，并读取状态与日志
//
// 说明：NetworkExtension 的 loadAllFromPreferences / saveToPreferences / loadFromPreferences
// 在不同 Xcode 版本里不一定有 async 版本，所以这里统一用 continuation 包一层，
// 这样无论 Xcode 15 还是 16 都能编过。
import Foundation
import NetworkExtension
import Combine

/// 用户能看懂的报错
enum TunnelError: LocalizedError {
    case noConfig
    case managerUnavailable
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .noConfig:
            return "还没有配置：先填订阅地址下载，或直接粘贴一份 mihomo yaml"
        case .managerUnavailable:
            return "系统没有返回 VPN 配置对象（通常是签名或权限问题）"
        case .failed(let s):
            return s
        }
    }
}

@MainActor
final class TunnelManager: ObservableObject {
    /// 状态文案，直接显示在界面上
    @Published var statusText = "未连接"
    @Published var isRunning = false
    @Published var isBusy = false
    @Published var logText = ""
    @Published var errorText = ""

    /// 扩展的 bundle id：必须与 project.yml 里 PacketTunnel 的 PRODUCT_BUNDLE_IDENTIFIER 一致
    private let providerBundleIdentifier = "com.jianghu.MihomoJHY.PacketTunnel"
    private var manager: NETunnelProviderManager?

    // MARK: - 生命周期

    /// 界面出现时调用：把系统里已保存的 VPN 配置读回来
    func refresh() async {
        do {
            let all = try await Self.loadAllManagers()
            // 同名 provider 的配置只可能有一条，找到就直接复用，避免每次启动都新建
            if let existing = all.first(where: {
                ($0.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == providerBundleIdentifier
            }) {
                manager = existing
            }
            updateStatus()
        } catch {
            errorText = error.localizedDescription
        }
    }

    // MARK: - 启停

    /// 启动：确保有配置对象 → 保存 → startVPNTunnel
    func start() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }

        // 没有配置就别启动，否则扩展里会因为读不到文件而失败，错误信息还很难懂
        guard ConfigStore.readConfig() != nil else {
            errorText = TunnelError.noConfig.localizedDescription
            return
        }

        do {
            let target = try await ensureManager()

            // isEnabled = true 让系统记住这条 VPN 配置，Status 里能看到它
            target.isEnabled = true
            try await Self.savePreferences(target)
            try await Self.loadPreferences(target)

            try target.connection.startVPNTunnel(options: [:])
            updateStatus()
        } catch {
            errorText = error.localizedDescription
        }
    }

    /// 停止：只要让系统断开，扩展的 stopTunnel 会被回调，内核在那边收尾
    func stop() {
        manager?.connection.stopVPNTunnel()
        updateStatus()
    }

    /// 创建或复用 NETunnelProviderManager
    private func ensureManager() async throws -> NETunnelProviderManager {
        if let manager { return manager }

        let mgr = NETunnelProviderManager()
        let proto = NETunnelProviderProtocol()
        proto.providerBundleIdentifier = providerBundleIdentifier
        // 这个字符串会显示在 设置 → 通用 → VPN与设备管理 里
        proto.serverAddress = "Mihomo-JH.Y 本地内核"
        proto.disconnectOnSleep = false
        mgr.protocolConfiguration = proto
        mgr.localizedDescription = "Mihomo-JH.Y"

        try await Self.savePreferences(mgr)
        // 保存后必须重新 load 一次，拿到的才是系统真正持久化的对象（否则 connection 不可用）
        try await Self.loadPreferences(mgr)

        manager = mgr
        return mgr
    }

    // MARK: - 状态

    /// 把 NEVPNStatus 翻译成人话，同时决定按钮是「启动」还是「停止」
    private func updateStatus() {
        guard let connection = manager?.connection else {
            statusText = "未配置"
            isRunning = false
            return
        }
        switch connection.status {
        case .connected:
            statusText = "已连接"
            isRunning = true
        case .connecting:
            statusText = "连接中…"
            isRunning = true
        case .reasserting:
            statusText = "重连中…"
            isRunning = true
        case .disconnecting:
            statusText = "断开中…"
            isRunning = true
        case .disconnected:
            statusText = "未连接"
            isRunning = false
        case .invalid:
            statusText = "配置无效（多为签名/权限问题）"
            isRunning = false
        @unknown default:
            statusText = "未知状态"
            isRunning = false
        }
    }

    // MARK: - 配置

    /// 保存用户粘贴的 yaml
    func saveConfig(_ text: String) throws {
        try ConfigStore.writeConfig(text)
        errorText = ""
    }

    /// 从订阅地址下载配置；放在主 App 做是因为失败能立刻弹提示，扩展里报错不好看
    func downloadConfig(from urlString: String) async throws {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw TunnelError.failed("订阅地址不是合法的 http/https 链接")
        }

        var request = URLRequest(url: url)
        // 机场常按 UA 返回不同格式，这里明确要 clash/mihomo 配置
        request.setValue("clash.meta", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 30

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw TunnelError.failed("订阅返回 HTTP \(http.statusCode)")
        }
        guard let text = String(data: data, encoding: .utf8), text.contains("proxies:") else {
            throw TunnelError.failed("返回内容里没有 proxies: 段，可能不是 clash/mihomo 配置")
        }
        try ConfigStore.writeConfig(text)
        try ConfigStore.writeSubscription(trimmed)
    }

    /// 刷新日志与扩展侧错误
    func refreshLog() {
        logText = ConfigStore.readLogTail()
        let err = ConfigStore.readLastError()
        if !err.isEmpty { errorText = err }
    }

    // MARK: - 系统 API 的 async 包装

    private static func loadAllManagers() async throws -> [NETunnelProviderManager] {
        try await withCheckedThrowingContinuation { cont in
            NETunnelProviderManager.loadAllFromPreferences { managers, error in
                if let error { cont.resume(throwing: error) }
                else { cont.resume(returning: managers ?? []) }
            }
        }
    }

    private static func savePreferences(_ mgr: NETunnelProviderManager) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            mgr.saveToPreferences { error in
                if let error { cont.resume(throwing: error) }
                else { cont.resume() }
            }
        }
    }

    private static func loadPreferences(_ mgr: NETunnelProviderManager) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            mgr.loadFromPreferences { error in
                if let error { cont.resume(throwing: error) }
                else { cont.resume() }
            }
        }
    }
}
