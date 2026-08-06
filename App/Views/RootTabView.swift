import SwiftUI

/// 根视图：三 Tab 骨架（书架 / 发现 / 我的）。
/// P0 为占位页；书架接入 BookRepository 响应式数据在 P2 完成。
struct RootTabView: View {
    var body: some View {
        TabView {
            BookshelfView()
                .tabItem { Label("书架", systemImage: "books.vertical") }
            ExploreView()
                .tabItem { Label("发现", systemImage: "safari") }
            SettingsView()
                .tabItem { Label("我的", systemImage: "gearshape") }
        }
    }
}
