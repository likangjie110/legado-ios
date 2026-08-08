import SwiftUI
import LegadoCore

/// 应用级导航路由（Tab 切换 / 深链）
/// 支持：
/// - legado://bookshelf|search|explore|settings
/// - legado://import?url=<书源地址>（在线导入，等价 Android OnLineImportActivity）
/// - legado://open?url=<外部链接>（URL 打开确认，等价 Android OpenUrlConfirmActivity）
@MainActor
final class AppRouter: ObservableObject {
    @Published var selectedTab = 0
    /// 待确认的外部链接（RootTabView 观察并弹出确认）
    @Published var pendingOpenURL: URL?
    private let container: AppContainer
    private static var didConsumeLaunchDeepLink = false

    init(container: AppContainer = .shared) {
        self.container = container
    }

    /// 消费 `-uitest-deeplink <url>` 启动参数（UI 测试模拟外部深链）
    func handleLaunchArgumentIfPresent() {
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of: "-uitest-deeplink"), args.count > idx + 1,
              !Self.didConsumeLaunchDeepLink else { return }
        Self.didConsumeLaunchDeepLink = true
        if let url = URL(string: args[idx + 1]) {
            handle(url: url)
        }
    }

    /// 处理深链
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
        case "import":
            // legado://import?url=<书源地址>：在线导入书源
            if let urlParam = queryParam("url", from: url), BookSourceImporter.isImportURL(urlParam) {
                Task {
                    try? await BookSourceImporter.importFromNetwork(
                        url: urlParam, client: container.httpClient, repo: container.sources
                    )
                    selectedTab = 3
                }
            }
        case "open":
            // legado://open?url=<外部链接>：确认后用系统浏览器打开
            if let urlParam = queryParam("url", from: url), let external = URL(string: urlParam) {
                pendingOpenURL = external
            }
        default:
            selectedTab = 0
        }
    }

    private func queryParam(_ name: String, from url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == name }?.value
    }
}
