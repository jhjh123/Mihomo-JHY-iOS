// 取 utun 文件描述符：多策略 + 全流程诊断
//
// 背景（真机 iPhone13 / iOS 16.6 实测）：
//   原来只写了一种取法 `packetFlow.value(forKeyPath: "socket.fileDescriptor")`，
//   取不到就抛「拿不到 utun 文件描述符（系统版本或权限问题）」，整条启动链直接断。
//   但那个字符串其实是壳自己写的，不是内核报错——所以必须先把「到底哪一步取不到」记下来。
//
// 这里按成功率从高到低试三种：
//   1) KVC 直接读 keyPath（多数 iOS 15/16 可用）
//   2) 先 perform("socket") 拿内部 socket 对象，再 perform("fileDescriptor")
//   3) 扫 /dev/fd，找 domain == AF_SYSTEM 的 socket（NECP 派发给 utun 的就是这个域）
import Foundation
import NetworkExtension
import Darwin

enum TunnelFD {
    /// AF_SYSTEM：utun 走的是内核系统域 socket
    private static let afSystem: Int32 = 32
    /// Darwin 的 SO_DOMAIN 值，用字面量避免不同 SDK 缺符号
    private static let soDomain: Int32 = 0x0109

    /// 主入口：拿到 fd 就返回，拿不到返回 nil，并把探测过程写进日志
    static func acquire(from flow: NEPacketTunnelFlow) -> Int32? {
        var notes: [String] = ["flow=\(type(of: flow))"]

        let obj = flow as NSObject
        let socketSel = NSSelectorFromString("socket")
        let respondsSocket = obj.responds(to: socketSel)
        notes.append("responds(socket)=\(respondsSocket)")

        // 策略 1：KVC keyPath
        if respondsSocket {
            if let num = obj.value(forKeyPath: "socket.fileDescriptor") as? NSNumber {
                notes.append("KVC socket.fileDescriptor=\(num.int32Value)")
                if num.int32Value > 0 {
                    diag(notes)
                    return num.int32Value
                }
            } else {
                notes.append("KVC socket.fileDescriptor=nil")
            }

            // 策略 2：perform 链
            if let sock = obj.perform(socketSel)?.takeUnretainedValue() as? NSObject {
                notes.append("socket 对象=\(type(of: sock))")
                let fdSel = NSSelectorFromString("fileDescriptor")
                if sock.responds(to: fdSel),
                   let num = sock.perform(fdSel)?.takeUnretainedValue() as? NSNumber,
                   num.int32Value > 0 {
                    notes.append("perform fileDescriptor=\(num.int32Value)")
                    diag(notes)
                    return num.int32Value
                }
                notes.append("socket 上 fileDescriptor 不可用")
            } else {
                notes.append("perform(socket) 返回空")
            }
        }

        // 策略 3：扫 fd 表
        if let fd = scanSystemSocket() {
            notes.append("扫描命中 AF_SYSTEM socket fd=\(fd)")
            diag(notes)
            return fd
        }
        notes.append("扫描 /dev/fd 未命中 AF_SYSTEM socket")

        diag(notes)
        return nil
    }

    /// 遍历 fd，找 AF_SYSTEM 域的 socket
    private static func scanSystemSocket() -> Int32? {
        for fd in Int32(3)..<Int32(1024) {
            var st = Darwin.stat()
            guard fstat(fd, &st) == 0 else { continue }
            // 必须是 socket（st_mode 在 Darwin 上是 mode_t / UInt16，先转 Int32 再比）
            guard (Int32(st.st_mode) & S_IFMT) == S_IFSOCK else { continue }

            var domain: Int32 = 0
            var len = socklen_t(MemoryLayout<Int32>.size)
            guard getsockopt(fd, SOL_SOCKET, soDomain, &domain, &len) == 0 else { continue }
            if domain == afSystem {
                return fd
            }
        }
        return nil
    }

    /// 把探测记录整体写一行，方便一眼看出卡在哪一步
    private static func diag(_ notes: [String]) {
        ConfigStore.writeLastError("取 utun fd 探测：" + notes.joined(separator: " | "))
    }
}
