// 首页：状态 + 一键启停 + 配置概览
import SwiftUI

struct HomeView: View {
    @EnvironmentObject var model: AppModel
    @State private var busy = false

    var body: some View {
        let t = model.theme
        return PageShell(theme: t, title: "首页", subtitle: "Mihomo-JH.Y · 江湖自用") {
            // 状态卡
            Card(theme: t) {
                HStack(spacing: 10) {
                    Circle()
                        .fill(model.tunnel.isRunning ? t.accent : Color.gray.opacity(0.4))
                        .frame(width: 12, height: 12)
                    Text(model.tunnel.statusText)
                        .font(.title3.weight(.semibold))
                        .foregroundColor(t.text)
                    Spacer()
                    if busy { ProgressView() }
                }

                Text(model.tunnel.isRunning ? "流量正在通过本地内核转发" : "点击下方按钮启动隧道")
                    .font(.footnote)
                    .foregroundColor(t.subtext)

                PrimaryButton(theme: t,
                              title: model.tunnel.isRunning ? "停止" : "启动",
                              enabled: !busy) {
                    Task {
                        busy = true
                        if model.tunnel.isRunning {
                            model.tunnel.stop()
                        } else {
                            await model.tunnel.start()
                        }
                        busy = false
                    }
                }
            }

            // 概览卡
            Card(theme: t) {
                CardTitle(theme: t, text: "配置概览")
                InfoRow(theme: t, key: "节点", value: "\(model.proxyCount) 个")
                InfoRow(theme: t, key: "策略组", value: "\(model.groupCount) 个")
                InfoRow(theme: t, key: "规则", value: "\(model.ruleCount) 条")
                InfoRow(theme: t, key: "配置体积", value: model.configSizeText)
                if !model.configNote.isEmpty {
                    Text(model.configNote)
                        .font(.caption)
                        .foregroundColor(.orange)
                }
                if model.proxyCount == 0 {
                    Text("还没有配置：去「配置」页填订阅地址，或直接粘贴一份 mihomo yaml")
                        .font(.caption)
                        .foregroundColor(t.subtext)
                }
            }

            // 内核状态卡：说明当前是不是骨架模式
            Card(theme: t) {
                CardTitle(theme: t, text: "内核")
                InfoRow(theme: t, key: "状态", value: KernelInfo.isLinked ? "已链接" : "未链接（骨架模式）")
                Text(KernelInfo.summary)
                    .font(.caption)
                    .foregroundColor(t.subtext)
            }

            if !model.message.isEmpty {
                Text(model.message)
                    .font(.caption)
                    .foregroundColor(t.subtext)
                    .padding(.bottom, 8)
            }
        }
    }
}
