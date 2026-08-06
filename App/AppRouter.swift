import SwiftUI

/// 应用级导航路由（Tab 切换 / 深链）
@MainActor
final class AppRouter: ObservableObject {
    @Published var selectedTab = 0

    /// 处理深链（legado://bookshelf 等）
    func handle(url: URL) {
        switch url.host {
        case "bookshelf":
            selectedTab = 0
        case "search":
            selectedTab = 1
        case "explore":
            selectedTab = 2
        case "settings":
            selectedTab = 3
        default:
            selectedTab = 0
        }
    }
}
