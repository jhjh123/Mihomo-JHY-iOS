// 设置页：主题、数据更新、诊断、清日志
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @StateObject private var updater = DataUpdater()

    var body: some View {
        let t = model.theme
        return PageShell(theme: t, title: "设置", subtitle: "主题换了立即生效，数据更新写入共享目录") {
            // 主题
            Card(theme: t) {
                CardTitle(theme: t, text: "主题")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 10)], spacing: 10) {
                    ForEach(AppTheme.allCases) { item in
                        Button {
                            model.theme = item
                        } label: {
                            VStack(spacing: 6) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8).fill(item.background)
                                        .frame(height: 44)
                                    RoundedRectangle(cornerRadius: 6).fill(item.accent)
                                        .frame(width: 26, height: 18)
                                }
                                Text(item.title)
                                    .font(.caption2)
                                    .foregroundColor(model.theme == item ? model.theme.accent : model.theme.subtext)
                            }
                            .padding(6)
                            .background(RoundedRectangle(cornerRadius: 10)
                                .stroke(model.theme == item ? model.theme.accent : Color.clear, lineWidth: 2))
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
            }

            // 数据更新
            Card(theme: t) {
                CardTitle(theme: t, text: "数据更新")
                ForEach(DataUpdater.files, id: \.name) { file in
                    HStack(alignment: .center, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(file.name)
                                .font(.system(size: 13, weight: .medium, design: .monospaced))
                                .foregroundColor(t.text)
                            Text("\(file.desc) · \(updater.sizeText(file.name))")
                                .font(.caption2)
                                .foregroundColor(t.subtext)
                        }
                        Spacer(minLength: 8)
                        if updater.busyName == file.name {
                            ProgressView()
                        } else {
                            Button("更新") {
                                Task { await updater.update(file.name) }
                            }
                            .font(.caption.weight(.medium))
                            .foregroundColor(updater.busyName.isEmpty ? t.accent : t.subtext)
                            .disabled(!updater.busyName.isEmpty)
                        }
                    }
                    Divider().opacity(0.3)
                }

                Text("内核更新：iOS 的内核是编译进 App 的二进制，不能像 Windows 版那样在线替换。要换内核就重新编一次（docs/02）。")
                    .font(.caption2)
                    .foregroundColor(t.subtext)

                if !updater.status.isEmpty {
                    Text(updater.status).font(.caption).foregroundColor(t.subtext)
                }
            }

            // 诊断
            Card(theme: t) {
                CardTitle(theme: t, text: "诊断")
                Text(AppGroup.diagnostics())
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(t.text)
                if !AppGroup.isShared {
                    Text("共享：否 说明扩展读不到这里的配置，看 docs/04 第五节换 entitlements 重签。")
                        .font(.caption2)
                        .foregroundColor(t.subtext)
                }
            }

            // 维护
            Card(theme: t) {
                CardTitle(theme: t, text: "维护")
                HStack(spacing: 8) {
                    GhostButton(theme: t, title: "刷新日志") { model.tunnel.refreshLog() }
                    GhostButton(theme: t, title: "清空日志") { clearLog() }
                }
                if !model.tunnel.logText.isEmpty {
                    Text(String(model.tunnel.logText.suffix(600)))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(t.subtext)
                        .lineLimit(8)
                }
            }
        }
    }

    /// 清空 core.log
    private func clearLog() {
        try? "".write(to: AppGroup.logURL, atomically: true, encoding: .utf8)
        model.tunnel.refreshLog()
        model.message = "日志已清空"
    }
}
