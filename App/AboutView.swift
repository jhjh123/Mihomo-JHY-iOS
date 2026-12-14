// 关于页：只写「江湖自用」+ 配置文件路径（与 Windows 版 2.3 的口径一致）
import SwiftUI

struct AboutView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let t = model.theme
        return PageShell(theme: t, title: "关于", subtitle: nil) {
            Card(theme: t) {
                Text("江湖自用")
                    .font(.title3.weight(.semibold))
                    .foregroundColor(t.text)
                Text("Mihomo-JH.Y · iOS 0.1")
                    .font(.footnote)
                    .foregroundColor(t.subtext)
            }

            Card(theme: t) {
                CardTitle(theme: t, text: "配置文件路径")
                Text(AppGroup.configURL.path)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(t.text)
                InfoRow(theme: t, key: "日志", value: "core.log")
                InfoRow(theme: t, key: "内核", value: KernelInfo.isLinked ? KernelInfo.version : "未接入")
            }

            Card(theme: t) {
                CardTitle(theme: t, text: "版本")
                InfoRow(theme: t, key: "App", value: "0.1")
                InfoRow(theme: t, key: "最低系统", value: "iOS 15.0")
                InfoRow(theme: t, key: "扩展", value: "com.jianghu.MihomoJHY.PacketTunnel")
            }
        }
    }
}
