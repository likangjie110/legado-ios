import SwiftUI
import LegadoCore

@main
struct LegadoApp: App {
    /// 应用级依赖容器（打开数据库、提供 Repository）
    @StateObject private var container: AppContainer
    @StateObject private var router: AppRouter

    init() {
        AudioSessionManager.configure()
        _container = StateObject(wrappedValue: AppContainer.shared)
        _router = StateObject(wrappedValue: AppRouter())
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(container)
                .environmentObject(router)
                .onOpenURL { url in
                    handleOpenURL(url)
                }
        }
    }

    /// 深链处理：本地 txt/epub 文件 → 导入书籍；其他 → 路由
    private func handleOpenURL(_ url: URL) {
        if url.isFileURL {
            let ext = url.pathExtension.lowercased()
            if ["txt", "text", "md", "epub"].contains(ext) {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                _ = container.importLocalFile(at: url)
                router.selectedTab = 0
            }
            return
        }
        router.handle(url: url)
    }
}
