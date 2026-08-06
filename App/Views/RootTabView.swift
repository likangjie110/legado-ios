import SwiftUI

/// 根视图：四 Tab（书架 / 搜索 / 发现 / 我的）
struct RootTabView: View {
    var body: some View {
        TabView {
            BookshelfView()
                .tabItem { Label("书架", systemImage: "books.vertical") }
            SearchView()
                .tabItem { Label("搜索", systemImage: "magnifyingglass") }
            ExploreView()
                .tabItem { Label("发现", systemImage: "safari") }
            SettingsView()
                .tabItem { Label("我的", systemImage: "gearshape") }
        }
    }
}
