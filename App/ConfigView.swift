// 配置页：订阅下载 / 直接编辑 yaml。和 Windows 版的「配置」页一一对应
import SwiftUI

struct ConfigView: View {
    @EnvironmentObject var model: AppModel
    @State private var editing = false
    @State private var downloading = false

    var body: some View {
        let t = model.theme
        return PageShell(theme: t, title: "配置", subtitle: "订阅或手写 yaml，保存后点首页「启动」生效") {
            // 订阅
            Card(theme: t) {
                CardTitle(theme: t, text: "订阅地址")
                TextField("https://.../subscribe?token=...", text: $model.subscription)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .keyboardType(.URL)
                    .font(.footnote)

                PrimaryButton(theme: t,
                              title: downloading ? "下载中…" : "下载并保存配置",
                              enabled: !downloading && !model.subscription.isEmpty) {
                    Task {
                        downloading = true
                        do {
                            try await model.tunnel.downloadConfig(from: model.subscription)
                            model.reload()
                            model.message = "订阅已保存"
                        } catch {
                            model.message = error.localizedDescription
                        }
                        downloading = false
                    }
                }
                Text("请求会带 UA：clash.meta，30 秒超时；返回内容里没有 proxies: 段会被拒绝。")
                    .font(.caption2)
                    .foregroundColor(t.subtext)
            }

            // yaml 编辑
            Card(theme: t) {
                HStack {
                    CardTitle(theme: t, text: "配置文本")
                    Spacer()
                    GhostButton(theme: t, title: editing ? "收起" : "展开") {
                        editing.toggle()
                        if editing { model.reload() }
                    }
                    .frame(width: 90)
                }

                if editing {
                    TextEditor(text: $model.configText)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(minHeight: 260)
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 8).fill(t.background))

                    HStack(spacing: 8) {
                        PrimaryButton(theme: t, title: "保存") {
                            model.saveConfig()
                        }
                        GhostButton(theme: t, title: "重新读取") {
                            model.reload()
                            model.message = "已从共享目录重新读取"
                        }
                    }
                    // 坏配置把界面拖死时的自救出口：直接删掉 config.yaml
                    GhostButton(theme: t, title: "删除配置（清空 config.yaml）") {
                        model.clearConfig()
                        editing = false
                    }
                } else {
                    Text("\(model.proxyCount) 节点 · \(model.groupCount) 组 · \(model.ruleCount) 规则 · \(model.configSizeText)")
                        .font(.footnote)
                        .foregroundColor(t.subtext)
                }
            }

            // 摘要
            Card(theme: t) {
                CardTitle(theme: t, text: "当前配置")
                InfoRow(theme: t, key: "文件", value: "config.yaml")
                InfoRow(theme: t, key: "位置", value: AppGroup.isShared ? "App Group 共享目录" : "进程私有目录（扩展读不到）")
                InfoRow(theme: t, key: "大小", value: model.configSizeText)
                if !model.configNote.isEmpty {
                    Text(model.configNote)
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }

            if !model.message.isEmpty {
                Text(model.message).font(.caption).foregroundColor(t.subtext)
            }
        }
    }
}
