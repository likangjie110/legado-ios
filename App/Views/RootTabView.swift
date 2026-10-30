import SwiftUI

/// 根视图：四 Tab（书架 / 搜索 / 发现 / 我的）+ 首启流程（隐私协议 → 欢迎页）
struct RootTabView: View {
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var container: AppContainer
    /// 首启步骤：未同意隐私 → 隐私协议；同意后未看欢迎 → 欢迎页（-uitest-no-welcome 全跳过）
    private enum LaunchStep: String, Identifiable {
        case privacy, welcome
        var id: String { rawValue }
    }
    @State private var launchStep: LaunchStep? = {
        if ProcessInfo.processInfo.arguments.contains("-uitest-no-welcome") { return nil }
        if !UserDefaults.standard.bool(forKey: "hasAgreedPrivacy") { return .privacy }
        return UserDefaults.standard.bool(forKey: "hasSeenWelcome") ? nil : .welcome
    }()
    /// 剪贴板 #L: 口令是否已处理（一次性，P2）
    @State private var clipboardHandled = false
    /// 本地密码锁屏（P2：启动时若已设置密码则锁定）
    @State private var locked = false
    @State private var lockChecked = false
    /// 主题强调色（P2：设置中心可切换，空为系统默认）
    @AppStorage("accent_color") private var accentHex = ""
    /// 夜间强调色（4.2：日/夜独立，跟随系统深浅自动切换）
    @AppStorage("accent_color_dark") private var darkAccentHex = ""
    /// 系统深浅模式（4.2：决定用日间还是夜间强调色）
    @Environment(\.colorScheme) private var colorScheme
    /// B15-b：视频悬浮小窗控制器（RootTabView overlay 常驻，可在 Tab 间拖动）。
    @ObservedObject private var floatingVideo = FloatingVideoController.shared

    var body: some View {
        // 4.2：壁纸作为 App 全局背景层（书架/设置等基础页面之下）。
        ZStack {
            WallpaperBackground()
            tabViewContent
        }
    }

    private var tabViewContent: some View {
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
        .tint(AppTheme.accentColor(lightHex: accentHex, darkHex: darkAccentHex, scheme: colorScheme))
        .task {
            router.handleLaunchArgumentIfPresent()
        }
        .task {
            handleClipboardImport()
        }
        .task {
            guard !lockChecked else { return }
            lockChecked = true
            locked = container.localPassword.isSet
        }
        .overlay {
            if locked {
                LocalLockView { locked = false }
                    .transition(.opacity)
            }
        }
        // B15-b：视频悬浮小窗（右下常驻，可拖动）。
        .overlay(alignment: .bottomTrailing) {
            if floatingVideo.isPresented {
                FloatingVideoMiniView(controller: floatingVideo)
                    .transition(.scale)
            }
        }
        .animation(.spring(), value: floatingVideo.isPresented)
        .fullScreenCover(item: $router.pendingOpenBook) { book in
            NavigationStack {
                ReaderDestinationView(book: book)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button {
                                router.pendingOpenBook = nil
                            } label: {
                                Image(systemName: "xmark")
                            }
                            .accessibilityLabel("关闭")
                        }
                    }
            }
        }
        .toast(router.importMessage)
        .sheet(item: $launchStep) { step in
            switch step {
            case .privacy:
                PrivacyAgreementView {
                    UserDefaults.standard.set(true, forKey: "hasAgreedPrivacy")
                    launchStep = UserDefaults.standard.bool(forKey: "hasSeenWelcome") ? nil : .welcome
                }
            case .welcome:
                WelcomeView {
                    UserDefaults.standard.set(true, forKey: "hasSeenWelcome")
                    launchStep = nil
                }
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

    /// P2：剪贴板 #L: 口令一次性导入（等价 Android 启动流程 readShibboleth：
    /// 前缀 `#L:` 后为 JSON 或 URL 内容，自动识别类型导入）
    private func handleClipboardImport() {
        guard !clipboardHandled else { return }
        clipboardHandled = true
        // UI 测试读剪贴板会弹出系统「允许粘贴」对话框，卡住 XCUITest 快照。
        if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("-uitest-") }) {
            return
        }
        guard let text = UIPasteboard.general.string,
              text.hasPrefix("#L:"), text.count > 3 else { return }
        let content = String(text.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return }
        let result = container.importContent(content)
        router.importMessage = result.error == nil
            ? "已从口令导入 \(result.count) 个\(result.kind.displayName)"
            : "口令导入失败：\(result.error ?? "")"
    }
}
