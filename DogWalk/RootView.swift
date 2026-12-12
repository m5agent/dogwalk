import SwiftUI

struct RootView: View {
    var body: some View {
        TabView {
            WalkListView()
                .tabItem {
                    Label("遛狗", systemImage: "pawprint.fill")
                }

            InboxView()
                .tabItem {
                    Label("待标记", systemImage: "tray.full")
                }

            StatsView()
                .tabItem {
                    Label("统计", systemImage: "chart.bar.fill")
                }

            SettingsView()
                .tabItem {
                    Label("设置", systemImage: "gearshape")
                }
        }
    }
}
