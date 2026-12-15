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

            // 工作目录必须指到共享目录，否则 geoip.dat / geosite.dat 找不到
            KernelBridge.setHomeDir(AppGroup.activeDir.path)

            // 内核初始化（读 yaml + 加载 geo + 起 gvisor 栈）可能好几秒，
            // 放后台队列跑：放在扩展主线程上会被系统当卡死直接杀掉
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self else { return }
                let why = KernelBridge.startTun(fd: fd,
                                                configPath: configPath,
                                                logPath: AppGroup.logURL.path)
                DispatchQueue.main.async {
                    if let why {
                        self.finish(completionHandler, error: "内核启动失败：\(why)")
                    } else {
                        completionHandler(nil)
                    }
                }
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        KernelBridge.stopTun()
        completionHandler()
    }

    // MARK: - 网络参数

    /// 必须和内核里的 tun 参数一致：地址 172.19.0.2/30、MTU 1500
    /// （MTU 别再写 9000，iOS 上大 MTU 会让分片异常；Go 侧已固定 1500）
    private func makeNetworkSettings() -> NEPacketTunnelNetworkSettings {
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "172.19.0.1")

        let ipv4 = NEIPv4Settings(addresses: ["172.19.0.2"], subnetMasks: ["255.255.255.252"])
        ipv4.includedRoutes = [NEIPv4Route.default()]
        settings.ipv4Settings = ipv4

        // DNS 指向 tun 内的地址，内核用 dns-hijack any:53 接管所有查询
        settings.dnsSettings = NEDNSSettings(servers: ["172.19.0.1"])
        settings.mtu = 1500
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
