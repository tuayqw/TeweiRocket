import SwiftUI

@main
struct TeweiRocketApp: App {
    @StateObject private var store = NodeStore()
    @StateObject private var tunnel = TunnelManager()
    @AppStorage("appearanceMode") private var appearanceRaw = AppearanceMode.system.rawValue

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(tunnel)
                .tint(AppTheme.accent)
                .preferredColorScheme(
                    AppearanceMode(rawValue: appearanceRaw)?.colorScheme
                )
        }
    }
}

/// 底部四栏：仪表盘 / 代理 / 配置 / 工具
struct ContentView: View {
    var body: some View {
        TabView {
            DashboardView()
                .tabItem {
                    Label("仪表盘", systemImage: "gauge.with.dots.needle.50percent")
                }
            ProxyListView()
                .tabItem {
                    Label("代理", systemImage: "point.3.connected.trianglepath.dotted")
                }
            ProfilesView()
                .tabItem {
                    Label("配置", systemImage: "doc.on.doc")
                }
            ToolsView()
                .tabItem {
                    Label("工具", systemImage: "wrench.and.screwdriver")
                }
        }
    }
}
