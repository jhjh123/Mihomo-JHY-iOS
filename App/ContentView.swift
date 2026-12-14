// 五个页面的容器：首页 / 配置 / 规则 / 设置 / 关于
// 用 TabView 而不是侧边栏，是因为 iPhone 上底栏最顺手；iPad 上会自动变成侧边栏样式
import SwiftUI

struct ContentView: View {
    @StateObject private var model = AppModel()

    var body: some View {
        TabView {
            NavigationView { HomeView() }
                .navigationViewStyle(.stack)
                .tabItem { Label("首页", systemImage: "bolt.horizontal.circle") }

            NavigationView { ConfigView() }
                .navigationViewStyle(.stack)
                .tabItem { Label("配置", systemImage: "doc.text") }

            NavigationView { RulesView() }
                .navigationViewStyle(.stack)
                .tabItem { Label("规则", systemImage: "list.bullet.rectangle") }

            NavigationView { SettingsView() }
                .navigationViewStyle(.stack)
                .tabItem { Label("设置", systemImage: "gearshape") }

            NavigationView { AboutView() }
                .navigationViewStyle(.stack)
                .tabItem { Label("关于", systemImage: "info.circle") }
        }
        .accentColor(model.theme.accent)
        .environmentObject(model)
        .onAppear {
            // 首次进界面时把状态和日志拉一遍
            Task {
                await model.tunnel.refresh()
                model.tunnel.refreshLog()
            }
        }
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View { ContentView() }
}
