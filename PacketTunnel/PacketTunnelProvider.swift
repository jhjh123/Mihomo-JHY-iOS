// 隧道扩展：拿系统给的 utun 文件描述符，交给 Go 编译出来的 mihomo 内核
// 没有编译内核时（canImport(Mihomo) 为 false）也能跑起来，只是不转发流量，便于先验证签名与权限
import NetworkExtension

#if canImport(Mihomo)
import Mihomo
#endif

final class PacketTunnelProvider: NEPacketTunnelProvider {

    // MARK: - 启停

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        guard let configPath = configFilePath() else {
            finish(completionHandler, error: "App Group 里没有 config.yaml，先在主界面保存配置")
            return
        }

        let settings = makeNetworkSettings()
        setTunnelNetworkSettings(settings) { [weak self] error in
            guard let self else { return }
            if let error {
                self.finish(completionHandler, error: "设置网络参数失败：\(error.localizedDescription)")
                return
            }

            // iOS 只给扩展一个 packetFlow，真正的 utun fd 藏在私有属性里
            guard let fd = self.tunnelFileDescriptor() else {
                self.finish(completionHandler, error: "拿不到 utun 文件描述符（系统版本或权限问题）")
                return
            }

            #if canImport(Mihomo)
            // gomobile 生成的是 ObjC 类方法，Swift 里就是 Mihomo.startTun(fd:configPath:logPath:)
            // 第一次编完内核后，Xcode 的补全可能把签名写成 Int32/Int，按提示改一下即可
            do {
                try Mihomo.startTun(fd: fd, configPath: configPath, logPath: AppGroup.logURL.path)
                completionHandler(nil)
            } catch {
                self.finish(completionHandler, error: "内核启动失败：\(error.localizedDescription)")
            }
            #else
            // 还没编内核：直接返回成功，方便确认"装得上、连得上、能停"
            ConfigStore.writeLastError("【骨架模式】内核未编译进工程，隧道已建立但不转发流量。按 docs/02-内核集成.md 编 Mihomo.xcframework 后重编。")
            completionHandler(nil)
            #endif
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        #if canImport(Mihomo)
        Mihomo.stopTun()
        #endif
        completionHandler()
    }

    // MARK: - 网络参数

    /// 和 mihomo 默认 TUN 一致：172.19.0.1/30、MTU 9000；DNS 也指向内核自己监听的地址
    private func makeNetworkSettings() -> NEPacketTunnelNetworkSettings {
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "172.19.0.1")

        let ipv4 = NEIPv4Settings(addresses: ["172.19.0.2"], subnetMasks: ["255.255.255.252"])
        ipv4.includedRoutes = [NEIPv4Route.default()]
        settings.ipv4Settings = ipv4

        // 内核的 DNS 监听端口；mihomo 默认 dns.listen 是 0.0.0.0:1053，这里按它在 TUN 地址上应答
        settings.dnsSettings = NEDNSSettings(servers: ["172.19.0.1"])
        settings.mtu = 9000
        return settings
    }

    /// 取 utun 的 fd：packetFlow 的私有 KVC 属性，自用可行，上架 App Store 会被拒
    private func tunnelFileDescriptor() -> Int32? {
        // 用 NSSelectorFromString 而不是 Selector("字面量")：后者会触发
        // "string literal is not a valid Objective-C selector" 警告
        let key = "socket.fileDescriptor"
        let selector = NSSelectorFromString(key)
        guard packetFlow.responds(to: selector),
              let number = packetFlow.value(forKeyPath: key) as? NSNumber,
              number.int32Value >= 0 else {
            return nil
        }
        return number.int32Value
    }

    // MARK: - 工具

    private func configFilePath() -> String? {
        let path = AppGroup.configURL.path
        return FileManager.default.fileExists(atPath: path) ? path : nil
    }

    private func finish(_ handler: @escaping (Error?) -> Void, error: String) {
        ConfigStore.writeLastError(error)
        handler(NSError(domain: "MihomoJHY.PacketTunnel", code: 1, userInfo: [NSLocalizedDescriptionKey: error]))
    }
}
