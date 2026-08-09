import SwiftUI
import LegadoCore

/// 单页视图
struct ReaderPageView: View {
    let text: String
    let theme: ReaderTheme
    let fontSize: CGFloat
    let lineHeight: CGFloat

    var body: some View {
        ScrollView {
            Text(text)
                .font(.system(size: fontSize))
                .lineSpacing(fontSize * (lineHeight - 1))
                .foregroundColor(theme.textColor)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.horizontal, 20)
                .padding(.vertical, 24)
        }
        .background(theme.background)
    }
}

/// 阅读器：横向翻页 + 设置 + 目录/TTS/章节切换
struct ReaderView: View {
    let title: String
    let content: String
    /// 正文加载失败信息（非 nil 时正文区显示错误 + 重试，不混入正文流）
    var contentError: String?
    var onRetryContent: (() -> Void)?
    /// 章节内容加载中（切章时保留旧正文 + 遮罩，避免闪"暂无内容"）
    var loadingContent = false
    /// 当前章是否已加书签（P1-10）
    var isBookmarked = false
    var onToggleBookmark: (() -> Void)?
    /// P2-F：进入本章时的起始页（恢复页内位置；切章后由容器传 0）
    var initialPage = 0
    /// P2-F：翻页回调（容器用于保存页内位置 durChapterPos）
    var onPageChange: ((Int) -> Void)?
    var tts: TtsViewModel?
    var onPrevChapter: (() -> Void)?
    var onNextChapter: (() -> Void)?
    var onOpenTOC: (() -> Void)?
    var onDownload: (() -> Void)?

    @State private var fontSize: CGFloat = {
        let v = UserDefaults.standard.double(forKey: "reader_font_size")
        return v == 0 ? 18 : CGFloat(v)
    }()
    @State private var lineHeight: CGFloat = {
        let v = UserDefaults.standard.double(forKey: "reader_line_height")
        return v == 0 ? 1.6 : CGFloat(v)
    }()
    @State private var themeIndex = 0
    @State private var pages: [ReaderPage] = []
    @State private var currentPage = 0
    @State private var pageSize: CGSize = .zero
    @State private var showSettings = false
    /// 底部控件条（页码/上一章下一章）占用高度 + 安全区：分页时从页高扣除，避免遮挡正文
    @State private var bottomReserved: CGFloat = 70

    private var theme: ReaderTheme { ReaderTheme.all[themeIndex] }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                theme.background.ignoresSafeArea()
                if let contentError {
                    // 正文加载失败：独立错误态（不占正文流），可重试
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.title)
                            .foregroundStyle(.secondary)
                        Text(contentError)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        if let onRetryContent {
                            Button("重试") { onRetryContent() }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                } else if pages.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "text.book.closed")
                            .font(.title)
                            .foregroundStyle(.secondary)
                        Text("暂无内容")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    TabView(selection: $currentPage) {
                        ForEach(pages.indices, id: \.self) { i in
                            ReaderPageView(
                                text: PageLayoutEngine.slice(content, page: pages[i]),
                                theme: theme,
                                fontSize: fontSize,
                                lineHeight: lineHeight
                            )
                            .tag(i)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .overlay {
                        // P1-11：切章加载遮罩（旧正文保留在下方，避免闪空）
                        if loadingContent {
                            ZStack {
                                theme.background.opacity(0.55)
                                ProgressView("加载中…")
                                    .tint(theme.textColor)
                            }
                        }
                    }
                }
            }
            .overlay(alignment: .bottom) {
                // P1-9：页码指示 + 显式上一章/下一章（半透明，不挡正文交互）
                if contentError == nil && !pages.isEmpty {
                    HStack(spacing: 20) {
                        if onPrevChapter != nil {
                            Button {
                                onPrevChapter?()
                            } label: {
                                Image(systemName: "chevron.left")
                                    .font(.caption)
                                    .foregroundStyle(theme.textColor.opacity(0.55))
                                    .padding(6)
                                    .background(theme.background.opacity(0.65), in: Circle())
                            }
                            .accessibilityLabel("上一章")
                        }
                        Text("\(currentPage + 1) / \(pages.count)")
                            .font(.caption2)
                            .foregroundStyle(theme.textColor.opacity(0.45))
                        if onNextChapter != nil {
                            Button {
                                onNextChapter?()
                            } label: {
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(theme.textColor.opacity(0.55))
                                    .padding(6)
                                    .background(theme.background.opacity(0.65), in: Circle())
                            }
                            .accessibilityLabel("下一章")
                        }
                    }
                    .padding(.bottom, 8)
                }
            }
            .onAppear {
                pageSize = geo.size
                bottomReserved = 36 + geo.safeAreaInsets.bottom
                recompute()
                // P2-F：恢复页内位置
                currentPage = min(initialPage, max(pages.count - 1, 0))
                applyKeepAwake()
            }
            .onChange(of: content) { _ in
                // P2-F：修复切章后分页不重算——新章内容到达时重算并回到本章起始页
                recompute()
                currentPage = min(initialPage, max(pages.count - 1, 0))
            }
            .onChange(of: fontSize) { _ in
                UserDefaults.standard.set(Double(fontSize), forKey: "reader_font_size")
                recompute()
            }
            .onChange(of: lineHeight) { _ in
                UserDefaults.standard.set(Double(lineHeight), forKey: "reader_line_height")
                recompute()
            }
            .onChange(of: geo.size) { size in
                pageSize = size
                bottomReserved = 36 + geo.safeAreaInsets.bottom
                recompute()
            }
            .onChange(of: currentPage) { page in
                onPageChange?(page)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if onOpenTOC != nil {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        onOpenTOC?()
                    } label: {
                        Image(systemName: "list.bullet")
                    }
                    .accessibilityLabel("目录")
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if tts != nil {
                    Button {
                        tts?.toggle()
                    } label: {
                        Image(systemName: tts?.state == .playing ? "pause.circle" : "speaker.wave.2")
                    }
                    .accessibilityLabel("朗读")
                }
                // 遗留2：低频操作收进"更多"菜单，避免窄屏工具栏拥挤
                Menu {
                    if onDownload != nil {
                        Button {
                            onDownload?()
                        } label: {
                            Label("下载本章", systemImage: "arrow.down.circle")
                        }
                    }
                    if onToggleBookmark != nil {
                        Button {
                            onToggleBookmark?()
                        } label: {
                            Label(isBookmarked ? "移除书签" : "添加书签",
                                  systemImage: isBookmarked ? "bookmark.fill" : "bookmark")
                        }
                    }
                    Button {
                        themeIndex = themeIndex == 3 ? 0 : 3
                    } label: {
                        Label(themeIndex == 3 ? "日间模式" : "夜间模式",
                              systemImage: themeIndex == 3 ? "sun.max" : "moon")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("更多")
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "textformat.size")
                }
                .accessibilityLabel("阅读设置")
            }
        }
        .sheet(isPresented: $showSettings) {
            ReaderSettingsView(fontSize: $fontSize, lineHeight: $lineHeight, themeIndex: $themeIndex)
        }
        .onDisappear {
            // P2-F：离开阅读器恢复系统熄屏策略
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .gesture(
            DragGesture()
                .onEnded { value in
                    // 章节首/末页边缘横向滑动切换章节。
                    // 注意：不能用 pages.count > 1 作前提——单页章节也需要能切章（P0-3）。
                    guard let onPrevChapter, let onNextChapter else { return }
                    if value.translation.width > 100, currentPage <= 0 {
                        onPrevChapter()
                    } else if value.translation.width < -100, currentPage >= pages.count - 1 {
                        onNextChapter()
                    }
                }
        )
    }

    private func recompute() {
        let settings = ReaderPageSettings(
            fontSize: fontSize,
            lineHeight: lineHeight,
            pageWidth: pageSize.width,
            // P2 修复：页高扣除底部控件条 + 安全区，正文不被遮挡
            pageHeight: max(pageSize.height - bottomReserved, 1)
        )
        pages = PageLayoutEngine.paginate(text: content, settings: settings)
        currentPage = min(currentPage, max(pages.count - 1, 0))
    }

    /// P2-F：按"阅读时保持屏幕常亮"设置应用/恢复熄屏策略
    private func applyKeepAwake() {
        UIApplication.shared.isIdleTimerDisabled =
            UserDefaults.standard.bool(forKey: "reader_keep_awake")
    }
}

/// 阅读设置面板（字号/行距/主题/亮度/常亮）
struct ReaderSettingsView: View {
    @Binding var fontSize: CGFloat
    @Binding var lineHeight: CGFloat
    @Binding var themeIndex: Int
    @Environment(\.dismiss) private var dismiss
    // P2-F：亮度与防熄屏（全局，非 Binding）
    @AppStorage("reader_keep_awake") private var keepAwake = false
    @State private var brightness: CGFloat = {
        UIScreen.main.brightness
    }()

    var body: some View {
        NavigationStack {
            Form {
                Section("字号 \(Int(fontSize))") {
                    // P2-F：快捷预设
                    HStack(spacing: 12) {
                        ForEach([(14, "小"), (18, "中"), (22, "大"), (26, "特大")], id: \.0) { size, label in
                            Button {
                                fontSize = CGFloat(size)
                            } label: {
                                Text(label)
                                    .font(.system(size: CGFloat(size) * 0.6))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        Int(fontSize) == size ? Color.accentColor.opacity(0.2) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 6)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                    Slider(value: $fontSize, in: 12...30, step: 1) {
                        Text("字号")
                    } minimumValueLabel: {
                        Text("A").font(.system(size: 12))
                    } maximumValueLabel: {
                        Text("A").font(.system(size: 20))
                    }
                }
                Section("行距") {
                    Slider(value: $lineHeight, in: 1.2...2.2, step: 0.1) {
                        Text("行距")
                    } minimumValueLabel: {
                        Text("紧")
                    } maximumValueLabel: {
                        Text("松")
                    }
                }
                Section("主题") {
                    HStack(spacing: 16) {
                        ForEach(ReaderTheme.all) { t in
                            Button {
                                themeIndex = t.id
                            } label: {
                                Circle()
                                    .fill(t.background)
                                    .frame(width: 40, height: 40)
                                    .overlay(
                                        Circle().stroke(t.id == themeIndex ? Color.accentColor : Color.gray.opacity(0.3),
                                                       lineWidth: t.id == themeIndex ? 3 : 1)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                // P2-F：亮度与防熄屏
                Section("亮度 \(Int(brightness * 100))%") {
                    Slider(value: $brightness, in: 0.2...1.0) {
                        Text("亮度")
                    } minimumValueLabel: {
                        Image(systemName: "sun.min")
                    } maximumValueLabel: {
                        Image(systemName: "sun.max")
                    }
                    .onChange(of: brightness) { value in
                        UIScreen.main.brightness = value
                    }
                }
                Section {
                    Toggle("阅读时保持屏幕常亮", isOn: $keepAwake)
                        .onChange(of: keepAwake) { on in
                            UIApplication.shared.isIdleTimerDisabled = on
                        }
                } footer: {
                    Text("开启后阅读期间屏幕不会自动熄灭，离开阅读器自动恢复。")
                }
            }
            .navigationTitle("阅读设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
