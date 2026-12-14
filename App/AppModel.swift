// 应用模型：把隧道、配置、规则、主题收在一处，五个页面共用一份状态
//
// 为什么不每页各建一个 ObservableObject：配置和规则是同一份 yaml，
// 分开放会导致「规则页加了规则、首页显示的代理数不更新」。
import Foundation
import Combine

@MainActor
final class AppModel: ObservableObject {
    /// 隧道控制（连接状态、订阅下载）
    let tunnel = TunnelManager()

    /// 完整 yaml 文本
    @Published var configText: String = ""
    /// 订阅地址
    @Published var subscription: String = ""
    /// 页面顶部的一次性提示
    @Published var message: String = ""
    /// 当前主题，改了就写盘
    @Published var theme: AppTheme = AppTheme.load() {
        didSet { theme.save() }
    }

    init() {
        reload()
    }

    // MARK: - 读写

    /// 从共享目录重新读配置与订阅
    func reload() {
        configText = ConfigStore.readConfig() ?? ""
        subscription = ConfigStore.readSubscription()
    }

    /// 保存 yaml 到共享目录
    func saveConfig() {
        do {
            try ConfigStore.writeConfig(configText)
            message = "已保存 \(configText.utf8.count) 字节"
        } catch {
            message = "保存失败：\(error.localizedDescription)"
        }
    }

    // MARK: - 配置摘要

    /// 节点数量：mihomo 的 proxies 段每条都是 `- name: xxx` 或 `- {name: xxx`
    var proxyCount: Int {
        countEntries(in: sectionLines(of: "proxies"), matching: ["- name:", "- {name"])
    }

    /// 策略组数量
    var groupCount: Int {
        countEntries(in: sectionLines(of: "proxy-groups"), matching: ["- name:", "- {name"])
    }

    /// 规则数量
    var ruleCount: Int {
        sectionLines(of: "rules").filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("- ") }.count
    }

    /// 配置体积（人读的写法）
    var configSizeText: String {
        let bytes = configText.utf8.count
        if bytes == 0 { return "空" }
        if bytes < 1024 { return "\(bytes) B" }
        return String(format: "%.1f KB", Double(bytes) / 1024.0)
    }

    // MARK: - 规则编辑

    /// 规则列表（原样返回，供规则页显示）
    var rules: [String] {
        sectionLines(of: "rules")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("- ") }
            .map { String($0.dropFirst(2)).trimmingCharacters(in: .whitespaces) }
    }

    /// 手动加一条规则：插到 rules 段第一条位置，保证优先级最高
    @discardableResult
    func addRule(type: String, value: String, action: String) -> Bool {
        let value = value.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else {
            message = "规则内容不能为空"
            return false
        }
        let line = "- \(type),\(value),\(action)"

        var lines = configText.components(separatedBy: "\n")
        guard let start = sectionStartIndex(of: "rules", in: lines) else {
            // 没有 rules 段就补一个
            if !configText.isEmpty && !configText.hasSuffix("\n") { configText += "\n" }
            configText += "rules:\n  \(line)\n"
            saveConfig()
            return true
        }

        // 找到 rules 段里第一个 `- ` 行的位置；没有就直接跟在 rules: 后面
        var insertAt = start + 1
        var i = start + 1
        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { break }
            if !trimmed.hasPrefix("- ") && !trimmed.hasPrefix("#") { break }
            if trimmed.hasPrefix("- ") {
                insertAt = i
                break
            }
            i += 1
        }
        lines.insert("  \(line)", at: insertAt)
        configText = lines.joined(separator: "\n")
        saveConfig()
        message = "已加入规则：\(type),\(value),\(action)"
        return true
    }

    /// 删掉第 index 条规则
    func removeRule(at index: Int) {
        var lines = configText.components(separatedBy: "\n")
        guard let start = sectionStartIndex(of: "rules", in: lines) else { return }

        var seen = -1
        var i = start + 1
        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || (!trimmed.hasPrefix("- ") && !trimmed.hasPrefix("#")) { break }
            if trimmed.hasPrefix("- ") {
                seen += 1
                if seen == index {
                    lines.remove(at: i)
                    break
                }
            }
            i += 1
        }
        configText = lines.joined(separator: "\n")
        saveConfig()
        message = "已删除第 \(index + 1) 条规则"
    }

    // MARK: - 内部解析

    /// 取某个顶级键下面的行（直到下一个顶级键或空行）
    private func sectionLines(of key: String) -> [String] {
        let lines = configText.components(separatedBy: "\n")
        guard let start = sectionStartIndex(of: key, in: lines) else { return [] }
        var out: [String] = []
        var i = start + 1
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // 顶级键（不缩进、不是列表项、不是注释）出现就意味着上一段结束
            if !trimmed.isEmpty, !line.hasPrefix(" "), !line.hasPrefix("-"), !line.hasPrefix("#") {
                break
            }
            out.append(line)
            i += 1
        }
        return out
    }

    /// 找顶级键 `key:` 的行号（必须顶格，避免匹配到缩进里的同名键）
    private func sectionStartIndex(of key: String, in lines: [String]) -> Int? {
        for (i, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "\(key):" || trimmed.hasPrefix("\(key): ") {
                return i
            }
        }
        return nil
    }

    private func countEntries(in lines: [String], matching prefixes: [String]) -> Int {
        lines.reduce(0) { acc, line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return acc + (prefixes.contains { trimmed.hasPrefix($0) } ? 1 : 0)
        }
    }
}
