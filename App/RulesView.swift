// 规则页：看现有规则 + 手动添加 / 删除（对应 Windows 版 2.1 的「规则可手填」）
import SwiftUI

struct RulesView: View {
    @EnvironmentObject var model: AppModel

    // 添加规则的表单状态
    @State private var ruleType = "DOMAIN-SUFFIX"
    @State private var ruleValue = ""
    @State private var ruleAction = "DIRECT"

    private let ruleTypes = ["DOMAIN", "DOMAIN-SUFFIX", "DOMAIN-KEYWORD", "IP-CIDR", "GEOIP", "PROCESS-NAME"]
    private let ruleActions = ["DIRECT", "REJECT", "PROXY"]

    var body: some View {
        let t = model.theme
        return PageShell(theme: t, title: "规则", subtitle: "加的规则会插到最前面，优先级最高") {
            // 添加
            Card(theme: t) {
                CardTitle(theme: t, text: "手动添加")
                HStack(spacing: 8) {
                    Picker("类型", selection: $ruleType) {
                        ForEach(ruleTypes, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(MenuPickerStyle())
                    .frame(maxWidth: 130)

                    Picker("动作", selection: $ruleAction) {
                        ForEach(ruleActions, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(MenuPickerStyle())
                    .frame(maxWidth: 110)
                }

                TextField("内容，例如 google.com 或 8.8.8.8/32 或 CN", text: $ruleValue)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .font(.footnote)

                Text("生成：\(ruleType),\(ruleValue.isEmpty ? "…" : ruleValue),\(ruleAction)")
                    .font(.caption2)
                    .foregroundColor(t.subtext)

                PrimaryButton(theme: t, title: "加入规则", enabled: !ruleValue.isEmpty) {
                    if model.addRule(type: ruleType, value: ruleValue, action: ruleAction) {
                        ruleValue = ""
                    }
                }
            }

            // 列表
            Card(theme: t) {
                HStack {
                    CardTitle(theme: t, text: "现有规则（\(model.ruleCount) 条）")
                    Spacer()
                    Text("点右侧 × 删除")
                        .font(.caption2)
                        .foregroundColor(t.subtext)
                }

                if model.rules.isEmpty {
                    Text("没有规则。加一条试试，或者先去「配置」页导入订阅。")
                        .font(.footnote)
                        .foregroundColor(t.subtext)
                } else {
                    // 只渲染前 200 条：规则上千条时一次性建视图会把 AttributeGraph 压爆
                    let shown = Array(model.rules.prefix(200).enumerated())
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(shown, id: \.offset) { index, rule in
                            HStack(alignment: .top) {
                                Text("\(index + 1)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundColor(t.subtext)
                                    .frame(width: 22, alignment: .trailing)
                                Text(rule)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundColor(t.text)
                                    .lineLimit(2)
                                Spacer(minLength: 6)
                                Button {
                                    model.removeRule(at: index)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(t.subtext)
                                }
                                .buttonStyle(BorderlessButtonStyle())
                            }
                            .padding(.vertical, 3)
                            if index < shown.count - 1 {
                                Divider().opacity(0.3)
                            }
                        }
                    }
                    if model.rules.count > shown.count {
                        Text("只显示前 \(shown.count) 条，共 \(model.rules.count) 条")
                            .font(.caption2)
                            .foregroundColor(t.subtext)
                    }
                }
            }

            Text("改完规则记得回首页重启一次隧道，扩展启动时才读 yaml。")
                .font(.caption)
                .foregroundColor(t.subtext)

            if !model.message.isEmpty {
                Text(model.message).font(.caption).foregroundColor(t.subtext)
            }
        }
        .onAppear { model.reload() }
    }
}
