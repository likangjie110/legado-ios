import SwiftUI
import WidgetKit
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
    /// 深链/口令导入结果提示（RootTabView toast 展示，P2）
    @Published var importMessage: String?
    /// Widget「最近阅读」深链待打开的书（RootTabView fullScreenCover 展示）
    @Published var pendingOpenBook: Book?
    /// 深链 `legado://search?q=...` 待搜索的关键词（SearchView 消费后置 nil，B5-4）
    @Published var pendingSearchText: String?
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
            // legado://search?q=<关键词>（普通文本分享等）：预填关键词并触发搜索，B5-4
            if let q = queryParam("q", from: url), !q.isEmpty {
                pendingSearchText = q
            }
            selectedTab = 1
        case "explore":
            selectedTab = 2
        case "settings":
            selectedTab = 3
        case "import":
            // legado://import?url=<书源地址>（在线导入书源，兼容旧入口）
            // legado://import/{bookSource|rssSource|replaceRule|txtTocRule|dictRule|httpTTS|theme|readConfig}?src=<url 或内容>
            let src = queryParam("url", from: url) ?? queryParam("src", from: url)
            guard let src, !src.isEmpty else { return }
            Task { await importRemoteContent(src, path: url.path) }
        case "open":
            // legado://open?url=<外部链接>：确认后用系统浏览器打开
            if let urlParam = queryParam("url", from: url), let external = URL(string: urlParam) {
                pendingOpenURL = external
            }
        case "read":
            // legado://read?url=<bookUrl>（Widget 最近阅读深链）：打开该书阅读器
            if let urlParam = queryParam("url", from: url),
               let book = try? container.books.getBook(urlParam) {
                pendingOpenBook = book
                selectedTab = 0
                // B13：Widget 深链打开书后刷新「最近阅读」封面/进度
                WidgetCenter.shared.reloadAllTimelines()
            }
        case "addToBookshelf":
            // legado://import/addToBookshelf?src=<书籍URL>：按 bookUrlPattern 匹配书源 → 拉详情/目录 → 加入书架
            let src = queryParam("src", from: url) ?? queryParam("url", from: url)
            guard let src, !src.isEmpty else { return }
            Task { await addToBookshelf(src) }
        default:
            selectedTab = 0
        }
    }

    /// 按 URL 匹配书源并加入书架（等价 Android OnLineImportActivity addToBookshelf 的 URL 匹配路径）
    private func addToBookshelf(_ urlText: String) async {
        let sources = (try? container.sources.allEnabledSources()) ?? []
        do {
            let result = try await BookshelfUrlImporter.importBook(
                url: urlText, sources: sources, context: container.webBookContext())
            try? container.books.saveBook(result.book)
            if !result.chapters.isEmpty {
                try? container.books.saveChapters(result.chapters)
            }
            importMessage = "已加入书架《\(result.book.name)》"
            selectedTab = 0
        } catch {
            importMessage = "加入书架失败：\(error.localizedDescription)"
        }
    }

    /// 拉取并导入（src 为 URL 时先抓取内容，否则视为内容本体）
    /// theme/readConfig 走特殊分支；其余按内容自动识别类型导入
    private func importRemoteContent(_ src: String, path: String) async {
        var text = src
        if BookSourceImporter.isImportURL(src) {
            do {
                text = try await BookSourceImporter.fetchText(url: src, client: container.httpClient)
            } catch {
                importMessage = "导入失败：\(error.localizedDescription)"
                return
            }
        }
        guard !text.isEmpty else {
            importMessage = "导入失败：内容为空"
            return
        }
        let kindPath = path.replacingOccurrences(of: "/", with: "")
        switch kindPath {
        case "theme":
            applyThemeImport(text)
        case "readConfig":
            importMessage = WebServerController.applyReadConfig(text)
                ? "阅读配置已应用"
                : "阅读配置解析失败"
        default:
            let result = container.importContent(text)
            importMessage = result.error == nil
                ? "已导入 \(result.count) 个\(result.kind.displayName)"
                : "导入失败：\(result.error ?? "")"
        }
        selectedTab = 3 // 回到「我的」（书源管理/规则管理所在 Tab）
    }

    /// 主题导入：接受 `{"accent":"#RRGGBB"}` 或裸 hex 字符串 → 设置强调色
    private func applyThemeImport(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let data = trimmed.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let accent = obj["accent"] as? String, !accent.isEmpty {
            AppTheme.currentHex = accent
            importMessage = "主题强调色已应用"
        } else if trimmed.hasPrefix("#") || trimmed.range(of: "^[0-9a-fA-F]{6}$", options: .regularExpression) != nil {
            AppTheme.currentHex = trimmed.hasPrefix("#") ? trimmed : "#" + trimmed
            importMessage = "主题强调色已应用"
        } else {
            importMessage = "主题导入失败：未识别到强调色"
        }
    }

    private func queryParam(_ name: String, from url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == name }?.value
    }
}
