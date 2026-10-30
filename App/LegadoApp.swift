import SwiftUI
import LegadoCore

@main
@MainActor
struct LegadoApp: App {
    @StateObject private var startup = AppStartup()
    @Environment(\.scenePhase) private var scenePhase
    /// B8：动态界面方向（AppDelegate 适配）
    @UIApplicationDelegateAdaptor(LegadoAppDelegate.self) private var appDelegate

    init() {
        AudioSessionManager.configure()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                switch startup.state {
                case .loading:
                    ProgressView()
                case .failed(let message):
                    VStack(spacing: 16) {
                        Image(systemName: "externaldrive.badge.exclamationmark")
                            .font(.largeTitle)
                        Text("无法打开阅读数据").font(.headline)
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("重试") { startup.retry() }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding()
                case .ready(let container, let router):
                    RootTabView()
                        .environmentObject(container)
                        .environmentObject(router)
                        .onOpenURL { url in
                            handleOpenURL(url, container: container, router: router)
                        }
                        .task {
                            if let message = await container.importShareFile() {
                                router.importMessage = message
                                router.selectedTab = 3
                            }
                        }
                }
            }
                .onChange(of: scenePhase) { phase in
                    guard phase == .active,
                          case .ready(let container, let router) = startup.state else { return }
                    // 系统后台刷新重新排期（App 每次回前台都续上）
                    BackgroundTasksCoordinator.schedule()
                    Task {
                        if let msg = await container.importShareFile() {
                            router.importMessage = msg
                            router.selectedTab = 3
                        }
                        // 前台激活立即补跑一次自动任务（不必等 60s 轮询；到点判断在调度器内）
                        await container.runAutoTasksNow()
                    }
                }
        }
    }

    /// 深链处理：本地 txt/epub 文件 → 导入书籍；其他 → 路由
    private func handleOpenURL(_ url: URL, container: AppContainer, router: AppRouter) {
        if url.isFileURL {
            let ext = url.pathExtension.lowercased()
            if ["txt", "text", "md", "epub"].contains(ext) {
                // 文件解析/写库在后台执行；security scope 覆盖整个任务生命周期
                Task {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    _ = await container.importLocalFile(at: url)
                    router.selectedTab = 0
                }
            }
            return
        }
        router.handle(url: url)
    }
}
