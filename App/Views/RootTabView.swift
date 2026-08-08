import SwiftUI

/// 根视图：四 Tab（书架 / 搜索 / 发现 / 我的）+ 首次启动欢迎页
struct RootTabView: View {
    @EnvironmentObject private var router: AppRouter
    @State private var showWelcome = !UserDefaults.standard.bool(forKey: "hasSeenWelcome")
        && !ProcessInfo.processInfo.arguments.contains("-uitest-no-welcome")

    var body: some View {
        TabView(selection: $router.selectedTab) {
            BookshelfView()
                .tabItem { Label("书架", systemImage: "books.vertical") }
                .tag(0)
            SearchView()
                .tabItem { Label("搜索", systemImage: "magnifyingglass") }
                .tag(1)
            ExploreView()
                .tabItem { Label("发现", systemImage: "safari") }
                .tag(2)
            SettingsView()
                .tabItem { Label("我的", systemImage: "gearshape") }
                .tag(3)
        }
        .task {
            router.handleLaunchArgumentIfPresent()
        }
        .sheet(isPresented: $showWelcome) {
            WelcomeView {
                UserDefaults.standard.set(true, forKey: "hasSeenWelcome")
                showWelcome = false
            }
        }
        .alert("打开外部链接？", isPresented: Binding(
            get: { router.pendingOpenURL != nil },
            set: { if !$0 { router.pendingOpenURL = nil } }
        )) {
            Button("打开") {
                if let url = router.pendingOpenURL {
                    UIApplication.shared.open(url)
                }
                router.pendingOpenURL = nil
            }
            Button("取消", role: .cancel) {
                router.pendingOpenURL = nil
            }
        } message: {
            Text(router.pendingOpenURL?.absoluteString ?? "")
        }
    }
}
