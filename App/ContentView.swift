// 主界面：订阅下载 / 粘贴配置 / 启停隧道 / 看日志
import SwiftUI

struct ContentView: View {
    @StateObject private var tunnel = TunnelManager()

    @State private var subscription = ""
    @State private var configText = ""
    @State private var showConfigEditor = false
    @State private var message = ""

    var body: some View {
        NavigationView {
            Form {
                Section {
                    HStack {
                        Circle()
                            .fill(tunnel.isRunning ? Color.green : Color.gray.opacity(0.4))
                            .frame(width: 10, height: 10)
                        Text(tunnel.statusText).font(.headline)
                        Spacer()
                        if tunnel.isBusy { ProgressView() }
                    }

                    Button(tunnel.isRunning ? "停止" : "启动") {
                        Task {
                            if tunnel.isRunning { tunnel.stop() } else { await tunnel.start() }
                        }
                    }
                    .disabled(tunnel.isBusy)
                } header: {
                    Text("隧道")
                }

                Section {
                    TextField("https://example.com/api/v1/client/subscribe?token=...", text: $subscription)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)

                    Button("下载并保存配置") {
                        Task {
                            do {
                                try await tunnel.downloadConfig(from: subscription)
                                configText = ConfigStore.readConfig() ?? ""
                                message = "订阅已保存"
                            } catch {
                                message = error.localizedDescription
                            }
                        }
                    }
                    .disabled(subscription.isEmpty)

                    Button(showConfigEditor ? "收起配置文本" : "查看 / 粘贴配置文本") {
                        showConfigEditor.toggle()
                        if showConfigEditor { configText = ConfigStore.readConfig() ?? "" }
                    }
                } header: {
                    Text("配置")
                }

                if showConfigEditor {
                    Section {
                        TextEditor(text: $configText)
                            .font(.system(.caption, design: .monospaced))
                            .frame(minHeight: 220)
                        Button("保存到 App Group") {
                            do {
                                try tunnel.saveConfig(configText)
                                message = "已保存 \(configText.utf8.count) 字节"
                            } catch {
                                message = error.localizedDescription
                            }
                        }
                    } header: {
                        Text("mihomo yaml")
                    } footer: {
                        Text("tun 段由隧道扩展接管，这里只要 proxies / proxy-groups / rules 正确。")
                    }
                }

                Section {
                    Button("刷新日志") { tunnel.refreshLog() }
                    Text(tunnel.logText.isEmpty ? "（暂无日志）" : String(tunnel.logText.suffix(2000)))
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                } header: {
                    Text("内核日志（尾部）")
                }

                Section {
                    Text(AppGroup.diagnostics())
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                } header: {
                    Text("配置目录（巨魔装机后先看这一栏）")
                }

                if !tunnel.errorText.isEmpty || !message.isEmpty {
                    Section {
                        Text(tunnel.errorText.isEmpty ? message : tunnel.errorText)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("Mihomo-JH.Y")
            .task {
                await tunnel.refresh()
                subscription = ConfigStore.readSubscription()
                tunnel.refreshLog()
            }
        }
        .navigationViewStyle(.stack)
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View { ContentView() }
}
