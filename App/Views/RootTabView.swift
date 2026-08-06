import SwiftUI

/// 根视图：四 Tab（书架 / 搜索 / 发现 / 我的）
struct RootTabView: View {
    @EnvironmentObject private var router: AppRouter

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
    }
}
