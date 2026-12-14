// 数据更新：GeoIP / GeoSite / Country.mmdb 下载到共享目录
//
// 注意：iOS 的内核是编译进 App 的，不能在运行时替换二进制（这点和 Windows 版不同）。
// 能运行时更新的只有这些数据文件，所以这里只做数据，不做内核。
import Foundation
import Combine

@MainActor
final class DataUpdater: ObservableObject {
    @Published var status: String = ""
    @Published var busyName: String = ""

    /// 官方 meta-rules-dat 的 latest 下载口
    private let base = "https://github.com/MetaCubeX/meta-rules-dat/releases/latest/download/"

    /// 支持的文件名与说明
    static let files: [(name: String, desc: String)] = [
        ("geoip.dat", "GeoIP 数据库（GEOIP 规则用）"),
        ("geosite.dat", "GeoSite 数据库（DOMAIN/GEOSITE 规则用）"),
        ("country.mmdb", "MaxMind 格式（geodata-mode: true 时用）")
    ]

    /// 下载一个数据文件到共享目录
    func update(_ name: String) async {
        guard busyName.isEmpty else { return }
        busyName = name
        status = "正在下载 \(name)…"
        defer { busyName = "" }

        guard let url = URL(string: base + name) else {
            status = "地址不合法"
            return
        }

        do {
            var request = URLRequest(url: url)
            // GitHub 直连不稳，UA 带一下，超时给足（文件十几 MB）
            request.setValue("Mihomo-JH.Y-iOS", forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 120

            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                status = "\(name) 下载失败：HTTP \(http.statusCode)"
                return
            }
            guard data.count > 1024 else {
                status = "\(name) 内容太小（\(data.count) 字节），可能不是数据文件"
                return
            }

            let target = AppGroup.activeDir.appendingPathComponent(name)
            let tmp = target.appendingPathExtension("tmp")
            try data.write(to: tmp, options: .atomic)
            // 先写临时文件再替换，避免内核读到半个文件
            if FileManager.default.fileExists(atPath: target.path) {
                try FileManager.default.removeItem(at: target)
            }
            try FileManager.default.moveItem(at: tmp, to: target)

            status = "\(name) 已更新：\(byteText(data.count))"
        } catch {
            status = "\(name) 下载失败：\(error.localizedDescription)"
        }
    }

    /// 共享目录里某个数据文件的大小（没下载过返回"未下载"）
    func sizeText(_ name: String) -> String {
        let url = AppGroup.activeDir.appendingPathComponent(name)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int else {
            return "未下载"
        }
        return byteText(size)
    }

    private func byteText(_ bytes: Int) -> String {
        if bytes < 1024 * 1024 { return String(format: "%.0f KB", Double(bytes) / 1024.0) }
        return String(format: "%.1f MB", Double(bytes) / 1024.0 / 1024.0)
    }
}
