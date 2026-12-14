// 共享目录解析：主 App 和隧道扩展是两个进程，必须落在同一个目录才能交换配置。
//
// 三条现实约束：
//   1) 正规 App Store 签名：靠 App Group 共享容器，一定能拿到；
//   2) 巨魔（TrollStore）/ 无 provisioning：App Group 容器可能拿不到（返回 nil），
//      此时只能退到"两边都能推导出来、且可写"的位置；
//   3) 进程私有 tmp 虽然一定能写，但主 App 和扩展各自一个，等于不共享 —— 放最后只为了别崩。
//
// 所以这里按优先级依次探测，并用"真写一个探针文件"确认可写，而不是只看目录存在。
import Foundation

enum AppGroup {
    /// 必须和 entitlements 里申请的一致
    static let identifier = "group.com.jianghu.mihomojhy"

    /// 目录里再套一层名字，避免和别的程序抢同一个共享容器
    static let folderName = "MihomoJHY"

    /// 探测结果的缓存：一次运行只探一次
    private static var cachedActive: URL?

    // MARK: - 候选目录

    /// 按优先级排列的候选目录；主 App 与扩展调用本函数得到的顺序必须一致
    static func candidateDirs() -> [URL] {
        var dirs: [URL] = []

        // 1) 正规做法：App Group 共享容器
        if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) {
            dirs.append(group.appendingPathComponent(folderName))
        }

        // 2) 巨魔路线：如果签名时给了 no-container / no-sandbox 类豁免，这个位置可写
        dirs.append(URL(fileURLWithPath: "/var/mobile/Library/Application Support")
            .appendingPathComponent(folderName))

        // 3) 兜底：装好的 .app 包内目录。主 App 与扩展同属一个包，路径都能从自身推导出来
        if let appDir = appBundleDir() {
            dirs.append(appDir.appendingPathComponent("SharedData"))
        }

        // 4) 最后：进程私有 tmp（不共享，只保证不崩）
        dirs.append(tmpDir())

        return dirs
    }

    /// 当前实际使用的共享目录
    static var activeDir: URL {
        if let cachedActive { return cachedActive }

        let fm = FileManager.default
        for dir in candidateDirs() {
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                // 真写一次才算数：目录存在 ≠ 能写（包内目录经常是只读的）
                let probe = dir.appendingPathComponent(".probe")
                try Data("ok".utf8).write(to: probe)
                try? fm.removeItem(at: probe)
                cachedActive = dir
                return dir
            } catch {
                continue
            }
        }

        // 全都不行：用 tmp，至少让界面能显示，不至于启动就崩
        let fallback = tmpDir()
        try? fm.createDirectory(at: fallback, withIntermediateDirectories: true)
        cachedActive = fallback
        return fallback
    }

    /// 这个目录是否真的被两个进程共用（tmp 不算）
    static var isShared: Bool {
        activeDir.path != tmpDir().path
    }

    /// 给界面看的一行诊断，出问题第一时间看这里
    static func diagnostics() -> String {
        let list = candidateDirs()
        let active = activeDir
        let index = list.firstIndex { $0.path == active.path }.map { $0 + 1 } ?? 0
        return "配置目录：\(active.path)\n共享：\(isShared ? "是" : "否（扩展读不到，见 docs/04）")\n命中第 \(index)/\(list.count) 个候选"
    }

    // MARK: - 具体文件

    /// mihomo 配置（yaml）
    static var configURL: URL { activeDir.appendingPathComponent("config.yaml") }

    /// 内核日志；扩展里没有控制台，只能写文件回传给界面
    static var logURL: URL { activeDir.appendingPathComponent("core.log") }

    /// 上次填的订阅地址，纯文本一行
    static var subscriptionURL: URL { activeDir.appendingPathComponent("subscription.txt") }

    /// 最近一次错误信息，界面用它显示失败原因
    static var lastErrorURL: URL { activeDir.appendingPathComponent("last-error.txt") }

    // MARK: - 内部

    /// 从自身 bundle 往上找 .app 目录
    /// 主 App：.../MihomoJHY.app ；扩展：.../MihomoJHY.app/PlugIns/PacketTunnel.appex
    private static func appBundleDir() -> URL? {
        var url = Bundle.main.bundleURL
        for _ in 0..<4 {
            if url.pathExtension == "app" { return url }
            let parent = url.deletingLastPathComponent()
            if parent.path == url.path { break }
            url = parent
        }
        return nil
    }

    /// 进程私有临时目录
    private static func tmpDir() -> URL {
        URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(folderName)
    }
}

enum ConfigStore {
    /// 读配置文本；没有则返回 nil
    static func readConfig() -> String? {
        try? String(contentsOf: AppGroup.configURL, encoding: .utf8)
    }

    /// 写配置文本（原子写，避免内核读到半个文件）
    static func writeConfig(_ text: String) throws {
        try text.write(to: AppGroup.configURL, atomically: true, encoding: .utf8)
    }

    static func readSubscription() -> String {
        (try? String(contentsOf: AppGroup.subscriptionURL, encoding: .utf8)) ?? ""
    }

    static func writeSubscription(_ text: String) throws {
        try text.write(to: AppGroup.subscriptionURL, atomically: true, encoding: .utf8)
    }

    /// 只取日志尾部若干字节，避免日志涨太大时界面卡住
    static func readLogTail(maxBytes: Int = 20000) -> String {
        guard let handle = try? FileHandle(forReadingFrom: AppGroup.logURL) else { return "" }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        let start = size > UInt64(maxBytes) ? size - UInt64(maxBytes) : 0
        try? handle.seek(toOffset: start)
        let data = (try? handle.readToEnd()) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    static func writeLastError(_ text: String) {
        try? text.write(to: AppGroup.lastErrorURL, atomically: true, encoding: .utf8)
    }

    static func readLastError() -> String {
        (try? String(contentsOf: AppGroup.lastErrorURL, encoding: .utf8)) ?? ""
    }
}
