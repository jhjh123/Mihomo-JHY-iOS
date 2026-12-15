// 内核桥：gomobile 导出的不是 ObjC 类，而是一组带包名前缀的 C 函数
// （MihomoSetHomeDir / MihomoStartTun / MihomoStopTun / MihomoVersion / MihomoIsRunning），
// 所以 Swift 里不能写 Mihomo.setHomeDir(..)，必须直接调这些函数。
// 这一层把差异收在一个文件里，页面和扩展只认 KernelBridge。
import Foundation

#if canImport(Mihomo)
import Mihomo

enum KernelBridge {
    static var isLinked: Bool { true }

    /// 工作目录：geoip.dat / geosite.dat / cache 都在这下面
    static func setHomeDir(_ path: String) {
        MihomoSetHomeDir(path)
    }

    /// 启动内核并接管扩展给的 utun fd。返回 nil 表示成功，否则是错误描述。
    static func startTun(fd: Int32, configPath: String, logPath: String) -> String? {
        var err: NSError?
        let ok = MihomoStartTun(fd, configPath, logPath, &err)
        if ok { return nil }
        return err?.localizedDescription ?? "内核返回失败但没有给出原因"
    }

    static func stopTun() {
        MihomoStopTun()
    }

    static var version: String { MihomoVersion() }

    static var isRunning: Bool { MihomoIsRunning() }
}
#else

enum KernelBridge {
    static var isLinked: Bool { false }
    static func setHomeDir(_ path: String) {}
    static func startTun(fd: Int32, configPath: String, logPath: String) -> String? {
        "内核未编入工程（骨架模式）"
    }
    static func stopTun() {}
    static var version: String { "未接入" }
    static var isRunning: Bool { false }
}
#endif
