// 应用模型：把隧道、配置、规则、主题收在一处，五个页面共用一份状态
//
// v0.8 崩溃修复（真机 iPhone13 / iOS 16.6 实测崩溃栈：
//   AppModel.sectionLines → StringProtocol.trimmingCharacters → Data Abort，
//   FrontBoard watchdog "failed to terminate gracefully after 5.0s" 直接 SIGKILL）
//
// 原因：rules / ruleCount / proxyCount 原来都是「计算属性」，
//   SwiftUI 每次求值 body 都会重新切分整份 yaml，RulesView 的 ForEach 里又反复读
//   model.rules，514 条规则就变成 O(n²) 次全文解析，主线被 Swift 字符串处理打爆。
//
// 现在：
//   1) 所有派生值都是「存储属性」，只在 reload / 修改配置时算一次；
//   2) 解析全部放在后台队列，主线程只负责赋值；
//   3) 解析前做长度闸门和逐行截断，脏字节不会再喂进 trimmingCharacters 里炸内存；
//   4) 增加 clearConfig()，坏配置可以一键删掉，不用连文件管理器。
import Foundation
import Combine

/// 单行最长处理长度：正常规则/节点行远小于这个数，超长行直接截断，
/// 防止脏文件把字符串处理拖死（放在文件作用域，非隔离，后台线程可安全读）
private let kMaxLineLength = 8192
/// 解析体积上限：超过 4MB 的配置只解析前 4MB（正常订阅远小于这个数）
private let kMaxParseBytes = 4 * 1024 * 1024

@MainActor
final class AppModel: ObservableObject {
    /// 隧道控制（连接状态、订阅下载）
    let tunnel = TunnelManager()

    /// 完整 yaml 文本（编辑器双向绑定用）
    @Published var configText: String = ""
    /// 订阅地址
    @Published var subscription: String = ""
    /// 页面顶部的一次性提示
    @Published var message: String = ""
    /// 当前主题，改了就写盘
    @Published var theme: AppTheme = AppTheme.load() {
        didSet { theme.save() }
    }

    // MARK: - 派生值（存储属性，不再每次 body 求值时重算）

    /// 规则列表（已去掉 "- " 前缀与首尾空白）
    @Published private(set) var rules: [String] = []
    /// 节点数量
    @Published private(set) var proxyCount: Int = 0
    /// 策略组数量
    @Published private(set) var groupCount: Int = 0
    /// 规则数量
    @Published private(set) var ruleCount: Int = 0
    /// 配置体积（人读的写法）
    @Published private(set) var configSizeText: String = "空"
    /// 配置形态提示（例如粘贴进来的是 base64 订阅串，不是 yaml）
    @Published private(set) var configNote: String = ""

    /// 解析代际：连着改配置时，只让最后一次解析的结果落地
    private var parseGeneration: UInt64 = 0
    /// 后台解析用的串行队列，避免多次解析抢资源
    private let parseQueue = DispatchQueue(label: "com.jianghu.mihomojhy.parse", qos: .utility)

    init() {
        reload()
    }

    // MARK: - 读写

    /// 从共享目录重新读配置与订阅（文件 IO + 解析全部在后台）
    func reload() {
        parseGeneration &+= 1
        let gen = parseGeneration

        parseQueue.async {
            let text = ConfigStore.readConfig() ?? ""
            let sub = ConfigStore.readSubscription()
            let snapshot = AppModel.parse(text: text)

            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                // 有一次更新的 reload 已经发出，丢弃这次结果
                guard gen == self.parseGeneration else { return }
                self.configText = text
                self.subscription = sub
                self.apply(snapshot)
            }
        }
    }

    /// 保存 yaml 到共享目录，然后重算派生值
    func saveConfig() {
        let text = configText
        do {
            try ConfigStore.writeConfig(text)
            message = "已保存 \(text.utf8.count) 字节"
        } catch {
            message = "保存失败：\(error.localizedDescription)"
        }
        recomputeDerived()
    }

    /// 删除配置文件（坏配置卡死 App 时的自救出口）
    func clearConfig() {
        let fm = FileManager.default
        try? fm.removeItem(at: AppGroup.configURL)
        configText = ""
        recomputeDerived()
        message = "已删除 config.yaml，现在是一份空配置"
    }

    /// 配置改完之后重算派生值（后台算，主线程赋值）
    private func recomputeDerived() {
        parseGeneration &+= 1
        let gen = parseGeneration
        let text = configText

        parseQueue.async {
            let snapshot = AppModel.parse(text: text)
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                guard gen == self.parseGeneration else { return }
                self.apply(snapshot)
            }
        }
    }

    private func apply(_ s: ParseSnapshot) {
        rules = s.rules
        proxyCount = s.proxyCount
        groupCount = s.groupCount
        ruleCount = s.ruleCount
        configSizeText = s.sizeText
        configNote = s.note
    }

    // MARK: - 规则编辑

    /// 手动加一条规则：插到 rules 段第一条位置，保证优先级最高
    @discardableResult
    func addRule(type: String, value: String, action: String) -> Bool {
        let value = value.trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else {
            message = "规则内容不能为空"
            return false
        }
        let line = "- \(type),\(value),\(action)"

        var lines = AppModel.safeSplit(configText)
        guard let start = AppModel.sectionStartIndex(of: "rules", in: lines) else {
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
        var lines = AppModel.safeSplit(configText)
        guard let start = AppModel.sectionStartIndex(of: "rules", in: lines) else { return }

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

    // MARK: - 解析（纯函数，后台线程调用，不碰 UI）

    struct ParseSnapshot {
        var rules: [String] = []
        var proxyCount: Int = 0
        var groupCount: Int = 0
        var ruleCount: Int = 0
        var sizeText: String = "空"
        var note: String = ""
    }

    /// 一次性把界面要用的派生值全算出来
    nonisolated static func parse(text: String) -> ParseSnapshot {
        var snap = ParseSnapshot()
        let bytes = text.utf8.count
        if bytes == 0 {
            snap.sizeText = "空"
            return snap
        }
        if bytes < 1024 {
            snap.sizeText = "\(bytes) B"
        } else {
            snap.sizeText = String(format: "%.1f KB", Double(bytes) / 1024.0)
        }

        // 形态闸门：整份内容只有一行且很长 —— 那是 base64 订阅串或 JSON，
        // 不是 yaml。直接不解析，避免把几 MB 的单行字符串喂进字符串处理
        let lineCount = text.reduce(into: 1) { acc, ch in if ch == "\n" { acc += 1 } }
        if lineCount <= 1 && bytes > 2048 {
            snap.note = "内容看起来像 base64 订阅串（整份只有 1 行），不是 yaml，已跳过规则解析"
            return snap
        }

        // 体积闸门：过大的配置只解析前 kMaxParseBytes 字节，界面照样能用
        var body = text
        if bytes > kMaxParseBytes {
            body = String(text.prefix(kMaxParseBytes))
        }

        let lines = safeSplit(body)

        snap.proxyCount = countEntries(in: sectionLines(of: "proxies", in: lines),
                                       matching: ["- name:", "- {name"])
        snap.groupCount = countEntries(in: sectionLines(of: "proxy-groups", in: lines),
                                       matching: ["- name:", "- {name"])

        let ruleLines = sectionLines(of: "rules", in: lines)
        var out: [String] = []
        out.reserveCapacity(min(ruleLines.count, 4096))
        for line in ruleLines {
            let trimmed = safeTrim(line)
            guard trimmed.hasPrefix("- ") else { continue }
            out.append(String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces))
        }
        snap.rules = out
        snap.ruleCount = out.count
        return snap
    }

    /// 按行切分：先做长度闸门，再做超长行截断；不用 components 以免大文件爆内存
    nonisolated static func safeSplit(_ text: String) -> [String] {
        var out: [String] = []
        out.reserveCapacity(2048)
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.count > kMaxLineLength {
                out.append(String(line.prefix(kMaxLineLength)))
            } else {
                out.append(String(line))
            }
        }
        return out
    }

    /// 防御性 trim：空串短路；超长串先截断再 trim。
    /// 崩溃栈里出问题的正是 trimmingCharacters 内部实现，所以统一从这里走
    nonisolated static func safeTrim(_ raw: String) -> String {
        if raw.isEmpty { return "" }
        if raw.count > kMaxLineLength {
            return String(raw.prefix(kMaxLineLength)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 取某个顶级键下面的行（直到下一个顶级键）
    nonisolated static func sectionLines(of key: String, in lines: [String]) -> [String] {
        guard let start = sectionStartIndex(of: key, in: lines) else { return [] }
        var out: [String] = []
        out.reserveCapacity(64)
        var i = start + 1
        while i < lines.count {
            let line = lines[i]
            let trimmed = safeTrim(line)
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
    nonisolated static func sectionStartIndex(of key: String, in lines: [String]) -> Int? {
        for (i, line) in lines.enumerated() {
            let trimmed = safeTrim(line)
            if trimmed == "\(key):" || trimmed.hasPrefix("\(key): ") {
                return i
            }
        }
        return nil
    }

    nonisolated static func countEntries(in lines: [String], matching prefixes: [String]) -> Int {
        var n = 0
        for line in lines {
            let trimmed = safeTrim(line)
            for p in prefixes where trimmed.hasPrefix(p) {
                n += 1
                break
            }
        }
        return n
    }
}
