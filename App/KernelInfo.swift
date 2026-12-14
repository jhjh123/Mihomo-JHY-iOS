// 内核信息：这层只做"有没有链接上内核"的判断，避免每个页面各写一遍 #if
import Foundation

#if canImport(Mihomo)
import Mihomo
#endif

enum KernelInfo {
    /// 编译时是否把 Mihomo.xcframework 链接进来了
    static var isLinked: Bool {
        #if canImport(Mihomo)
        return true
        #else
        return false
        #endif
    }

    /// 内核版本号（未链接时返回占位）
    static var version: String {
        #if canImport(Mihomo)
        return Mihomo.version()
        #else
        return "未接入"
        #endif
    }

    /// 首页上那句人话
    static var summary: String {
        if isLinked {
            return "内核已编入（\(version)）。隧道启动后由内核接管报文。"
        }
        return "当前是骨架模式：隧道能建、能停，但流量不转发。按 docs/02 编 Mihomo.xcframework 后重编即可接管。"
    }
}
