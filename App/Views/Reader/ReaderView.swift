import SwiftUI
import AVFoundation
import LegadoCore

private struct ReaderFeedFramesKey: PreferenceKey {
    static var defaultValue: [ReaderChapterFeed.ChapterID: CGRect] = [:]

    static func reduce(value: inout [ReaderChapterFeed.ChapterID: CGRect],
                       nextValue: () -> [ReaderChapterFeed.ChapterID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct ReaderFeedParagraphID: Hashable {
    let chapter: ReaderChapterFeed.ChapterID
    let index: Int
}

/// 单页视图（UITextView 只读 + 自定义编辑菜单：查词/朗读选中/复制；长按系统复制）
struct ReaderPageView: View {
    let text: String
    let theme: ReaderTheme
    let fontSize: CGFloat
    let lineHeight: CGFloat
    let horizontalInset: CGFloat
    let paragraphSpacing: CGFloat
    let fontDesign: Int
    /// 点按（翻页/菜单）回调：坐标 + 视尺寸。
    var onTap: ((CGPoint, CGSize) -> Void)?
    /// 查词。
    var onLookup: ((String) -> Void)?
    /// 朗读选中。
    var onSpeak: ((String) -> Void)?
    /// 朗读当前句在本页文本内的范围（UTF-16）；nil 不高亮（4.6）。
    var highlightLocalRange: NSRange?

    var body: some View {
        SelectablePageView(
            text: text,
            textColor: UIColor(theme.textColor),
            backgroundColor: UIColor(theme.background),
            fontSize: fontSize,
            lineHeight: lineHeight,
            horizontalInset: horizontalInset,
            verticalInset: 24,
            paragraphSpacing: paragraphSpacing,
            fontDesign: fontDesign,
            highlightRange: highlightLocalRange,
            onTap: onTap,
            onLookup: onLookup,
            onSpeak: onSpeak
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
    /// 等待自动续章时仍可从当前章新起会话；真正切章加载中不能朗读保留的旧正文。
    var canStartTTS = true
    /// 当前章是否已加书签（P1-10）
    var isBookmarked = false
    var onToggleBookmark: (() -> Void)?
    /// P2-F：进入本章时的起始页（恢复页内位置；切章后由容器传 0）
    var initialPage = 0
    /// P2-F：翻页回调（容器用于保存页内位置 durChapterPos）
    var onPageChange: ((Int) -> Void)?
    @ObservedObject var tts: TtsViewModel
    var onPrevChapter: (() -> Void)?
    var onNextChapter: (() -> Void)?
    var onOpenTOC: (() -> Void)?
    var onDownload: (() -> Void)?
    /// 替换净化开关状态与切换（nil 时不显示菜单项）
    var replaceEnabled = true
    var onToggleReplace: (() -> Void)?
    /// 下载全书（nil 时不显示菜单项）
    var onDownloadAll: (() -> Void)?
    /// 换源（nil 时不显示菜单项，本地书不提供）
    var onChangeSource: (() -> Void)?
    /// 全书章节进度（进度条 chapter 模式）
    var chapterIndex = 0
    var chapterCount = 1
    var onJumpChapter: ((Int) -> Void)?
    /// 全书页进度（进度条 page 模式）：当前章之前的累计页数 + 全书总页数
    var globalPageOffset = 0
    var totalBookPages = 1
    var onJumpToGlobalPage: ((Int) -> Void)?
    /// 当前章分页数变化回传（容器维护全书页进度）
    var onPageCountChange: ((Int) -> Void)?
    /// 滚动模式：携带章节身份的 feed（空则回退单章 content）。
    var scrollFeed: [ReaderChapterFeed.Entry] = []
    var scrollFeedGeneration: UUID?
    var hasMoreFeed = true
    var onVisibleChapterChange: ((ReaderChapterFeed.ChapterID) -> Void)?
    /// 滚动模式：滚动到 feed 末尾时请求加载下一章
    var onFeedEnd: (() -> Void)?
    /// 长按选词 → 查词（容器弹词典结果 sheet）
    var onLookup: ((String) -> Void)?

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
    /// 0 横向翻页 / 1 上下滚动（整章）
    @AppStorage("reader_page_mode") private var pageMode = 0
    /// 翻页动画：0 滑动 / 1 覆盖
    @AppStorage("reader_page_animation") private var pageAnimationRaw = 0
    /// 0 页进度 / 1 章进度
    @AppStorage("reader_progress_mode") private var progressModeRaw = 0
    /// 0 三列 / 1 九宫格
    @AppStorage("reader_tap_layout") private var tapLayoutRaw = 0
    /// 自动翻页间隔（秒）
    @AppStorage("reader_auto_page_interval") private var autoPageInterval = ReaderAutoPager.defaultIntervalSeconds
    /// 音量键翻页（默认关闭，避免改变既有阅读行为）
    @AppStorage("reader_volume_page_turn") private var volumePageTurn = false
    /// 0 原文 / 1 繁→简 / 2 简→繁
    @AppStorage("reader_chinese_mode") private var chineseModeRaw = 0
    /// 左下角显示全书进度百分比（番茄式常驻进度）
    @AppStorage("reader_show_global_progress") private var showGlobalProgress = true
    /// 页边距（横向内边距）
    @AppStorage("reader_page_margin") private var pageMargin = 20.0
    /// 段落间距
    @AppStorage("reader_paragraph_spacing") private var paragraphSpacing = 0.0
    /// 字体设计：0 默认 / 1 衬线 / 2 等宽
    @AppStorage("reader_font_design") private var fontDesignRaw = 0
    /// 菜单/进度条显隐（点击中区切换）
    @State private var showChrome = false
    /// TabView 身份键：内容变化时强制重建翻页容器，避免首页空白（UIPageViewController 动态内容缺陷）
    @State private var pagerKey = 0
    @State private var progressSlider: Double = 0
    @State private var isDraggingProgress = false
    /// 自动翻页
    @State private var isAutoPaging = false
    @State private var autoPageTask: Task<Void, Never>?
    /// 阅读亮度（底部菜单快捷调节）
    @State private var brightness: CGFloat = {
        UIScreen.main.brightness
    }()
    /// 音量键翻页：把输出音量变化离散化为上下事件。用引用类型观察器（@State 留住引用），KVO 回调分发主线程。
    @State private var volumeKey = VolumeKeyObserver()
    /// 覆盖翻页方向（前进 = 从右向左覆盖）
    @State private var pageTurnForward = true
    /// 朗读高亮：displayContent 的 UTF-16 前缀（第 i 个 Character 的 UTF-16 起始偏移），用于页内范围换算（4.6）
    @State private var utf16Prefix: [Int] = []
    /// 朗读高亮：单章滚动模式的段落列表（与 ReadAloudMapper 段落下标对齐）（4.6）
    @State private var scrollParagraphs: [String] = []

    private var theme: ReaderTheme { ReaderTheme.all[themeIndex] }
    private var isScrollMode: Bool { pageMode == 1 }
    private var isCoverMode: Bool { pageAnimationRaw == 1 && !isScrollMode }
    private var isNoAnimationMode: Bool { pageAnimationRaw == 2 && !isScrollMode }
    private var chineseMode: ChineseConvertMode {
        ChineseConvertMode(rawValue: chineseModeRaw) ?? .none
    }
    /// 应用繁简后的正文
    private var displayContent: String {
        ChineseConverter.convert(content, mode: chineseMode)
    }
    private var displayTitle: String {
        ChineseConverter.convert(title, mode: chineseMode)
    }
    private var progressMode: ReaderProgressMode {
        ReaderProgressMode(rawValue: progressModeRaw) ?? .page
    }
    private var tapLayout: ReaderTapZone.Layout {
        tapLayoutRaw == 1 ? .grid3x3 : .columns3
    }

    /// 阅读字体（按字体设计返回 SwiftUI Font；避免 `.fontDesign` 的 iOS 16.1 门槛）
    private var readerFont: Font {
        let base = UIFont.systemFont(ofSize: fontSize)
        switch fontDesignRaw {
        case 1:
            return Font(UIFont(descriptor: base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor,
                               size: fontSize))
        case 2:
            return Font(UIFont(descriptor: base.fontDescriptor.withDesign(.monospaced) ?? base.fontDescriptor,
                               size: fontSize))
        case 3:
            return Font(UIFont(name: "Songti SC", size: fontSize) ?? UIFont.systemFont(ofSize: fontSize))
        case 4:
            return Font(UIFont(name: "Kaiti SC", size: fontSize) ?? UIFont.systemFont(ofSize: fontSize))
        default:
            return Font.system(size: fontSize)
        }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                theme.background.ignoresSafeArea()
                // P2：羊皮纸/护眼绿叠加极淡纸张噪点，模拟实体书质感
                if themeIndex == 1 || themeIndex == 2 {
                    Image(uiImage: ReaderTheme.paperNoise)
                        .resizable(resizingMode: .tile)
                        .opacity(0.06)
                        .blendMode(.multiply)
                        .allowsHitTesting(false)
                        .ignoresSafeArea()
                }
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
                } else if content.isEmpty && !loadingContent {
                    VStack(spacing: 8) {
                        Image(systemName: "text.book.closed")
                            .font(.title)
                            .foregroundStyle(.secondary)
                        Text("暂无内容")
                            .foregroundStyle(.secondary)
                    }
                } else if isScrollMode {
                    scrollReader(viewportHeight: geo.size.height)
                } else if pages.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "text.book.closed")
                            .font(.title)
                            .foregroundStyle(.secondary)
                        Text("暂无内容")
                            .foregroundStyle(.secondary)
                    }
                } else if isCoverMode || isNoAnimationMode {
                    coverPager
                        .overlay {
                            if loadingContent {
                                ZStack {
                                    theme.background.opacity(0.55)
                                    ProgressView("加载中…")
                                        .tint(theme.textColor)
                                }
                            }
                        }
                } else {
                    TabView(selection: $currentPage) {
                        ForEach(pages.indices, id: \.self) { i in
                            ReaderPageView(
                                text: PageLayoutEngine.slice(displayContent, page: pages[i]),
                                theme: theme,
                                fontSize: fontSize,
                                lineHeight: lineHeight,
                                horizontalInset: pageMargin,
                                paragraphSpacing: paragraphSpacing,
                                fontDesign: fontDesignRaw,
                                onTap: { point, size in
                                    let action = ReaderTapZone.action(point: point, in: size, layout: tapLayout)
                                    handleTap(action)
                                },
                                onLookup: { word in onLookup?(word) },
                                onSpeak: { word in tts.speakSelection(word) },
                                highlightLocalRange: highlightLocalRange(for: pages[i])
                            )
                            .tag(i)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .frame(width: geo.size.width, height: geo.size.height)
                    .id(pagerKey)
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
            .overlay {
                // 点击区：滚动模式/无页内容由 SwiftUI 覆盖层接管点按；
                // 分页模式正文由 SelectablePageView（UITextView）用自己的 tap 识别翻页，避免遮挡长按选词。
                if contentError == nil && !isScrollMode && pages.isEmpty {
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            SpatialTapGesture()
                                .onEnded { event in
                                    let action = ReaderTapZone.action(
                                        point: event.location,
                                        in: geo.size,
                                        layout: tapLayout
                                    )
                                    handleTap(action)
                                }
                        )
                        .accessibilityLabel("阅读点击区")
                }
            }
            .overlay(alignment: .top) {
                VStack(spacing: 6) {
                    if isAutoPaging {
                        HStack(spacing: 6) {
                            Image(systemName: "play.fill")
                                .font(.caption2)
                            Text("自动翻页 \(Int(ReaderAutoPager.clampInterval(autoPageInterval)))s")
                                .font(.caption2.weight(.medium))
                            Button("停止") { stopAutoPage() }
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.accentColor.opacity(0.9), in: Capsule())
                        .accessibilityLabel("自动翻页进行中")
                    }
                    if tts.isActive {
                        HStack(spacing: 8) {
                            Button("上一段") { tts.previousSegment() }
                                .font(.caption2.weight(.semibold))
                                .accessibilityLabel("上一段")
                            Text("朗读 \(tts.currentIndex + 1)/\(max(tts.segmentCount, 1))")
                                .font(.caption2.weight(.medium))
                            Button("下一段") { tts.nextSegment() }
                                .font(.caption2.weight(.semibold))
                                .accessibilityLabel("下一段")
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.6), in: Capsule())
                    }
                }
                .padding(.top, 8)
            }
            .overlay(alignment: .bottom) {
                if showChrome, contentError == nil, (!pages.isEmpty || (isScrollMode && !content.isEmpty)) {
                    readerChromeBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .padding(.bottom, 8)
                        .animation(.easeInOut(duration: 0.2), value: showChrome)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if showGlobalProgress, !showChrome, !isScrollMode,
                   contentError == nil, !pages.isEmpty {
                    Text(String(format: NSLocalizedString("全书 %lld%%", comment: ""), globalProgressPercent))
                        .font(.caption2)
                        .foregroundStyle(theme.textColor.opacity(0.4))
                        .padding(.leading, 16)
                        .padding(.bottom, 8)
                        .accessibilityLabel("全书进度百分比")
                }
            }
            .onAppear {
                pageSize = geo.size
                updateBottomReserved(safeBottom: geo.safeAreaInsets.bottom)
                recompute()
                // P2-F：恢复页内位置
                currentPage = min(initialPage, max(pages.count - 1, 0))
                syncProgressSlider()
                onPageCountChange?(pages.count)
                applyKeepAwake()
                setupVolumeKeyPaging()
            }
            .onDisappear {
                teardownVolumeKeyPaging()
            }
            .onChange(of: volumePageTurn) { on in
                volumeKey.isEnabled = on
            }
            .onChange(of: content) { _ in
                // P2-F：修复切章后分页不重算——新章内容到达时重算并回到本章起始页
                recompute()
                currentPage = min(initialPage, max(pages.count - 1, 0))
                pagerKey += 1
            }
            .onChange(of: chineseModeRaw) { _ in
                recompute()
                pagerKey += 1
            }
            .onChange(of: paragraphSpacing) { _ in
                recompute()
                pagerKey += 1
            }
            .onChange(of: fontDesignRaw) { _ in
                recompute()
                pagerKey += 1
            }
            .onChange(of: initialPage) { page in
                // 书签同章跳页
                currentPage = min(page, max(pages.count - 1, 0))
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
                updateBottomReserved(safeBottom: geo.safeAreaInsets.bottom)
                recompute()
            }
            .onChange(of: currentPage) { page in
                onPageChange?(page)
                if !isDraggingProgress { syncProgressSlider() }
            }
            .onChange(of: tts.highlightRange) { _ in
                // 4.6 朗读联动：播放到新句时自动翻到对应页（分页模式）
                turnToHighlightPage()
            }
            .onChange(of: showChrome) { _ in
                updateBottomReserved(safeBottom: geo.safeAreaInsets.bottom)
                recompute()
                pagerKey += 1
            }
            .onChange(of: chapterIndex) { _ in
                recompute()
                currentPage = min(initialPage, max(pages.count - 1, 0))
                pagerKey += 1
                if !isDraggingProgress { syncProgressSlider() }
            }
            .onChange(of: pages.count) { _ in
                onPageCountChange?(pages.count)
                if !isDraggingProgress { syncProgressSlider() }
            }
            .onChange(of: progressModeRaw) { _ in
                if !isDraggingProgress { syncProgressSlider() }
            }
            .onChange(of: globalPageOffset) { _ in
                if !isDraggingProgress { syncProgressSlider() }
            }
            .onChange(of: totalBookPages) { _ in
                if !isDraggingProgress { syncProgressSlider() }
            }
        }
        .navigationTitle(displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showChrome {
                ToolbarItemGroup(placement: .topBarTrailing) {
                // 顶部仅保留低频「更多」菜单；目录/听书/自动/书签/Aa 均下放底部图标栏
                Menu {
                    Button {
                        toggleAutoPage()
                    } label: {
                        Label(isAutoPaging ? String(localized: "停止自动翻页") : String(localized: "开始自动翻页"),
                              systemImage: isAutoPaging ? "pause.circle" : "play.circle")
                    }
                    if onChangeSource != nil {
                        Button {
                            onChangeSource?()
                        } label: {
                            Label("换源", systemImage: "arrow.triangle.2.circlepath")
                        }
                    }
                    if onDownloadAll != nil {
                        Button {
                            onDownloadAll?()
                        } label: {
                            Label("下载全书", systemImage: "arrow.down.circle")
                        }
                    }
                    if onDownload != nil {
                        Button {
                            onDownload?()
                        } label: {
                            Label("下载本章", systemImage: "arrow.down.circle")
                        }
                    }
                    if onToggleReplace != nil {
                        Button {
                            onToggleReplace?()
                        } label: {
                            Label(replaceEnabled ? String(localized: "关闭替换净化") : String(localized: "开启替换净化"),
                                  systemImage: replaceEnabled ? "checkmark.circle.fill" : "checkmark.circle")
                        }
                    }
                    if onToggleBookmark != nil {
                        Button {
                            onToggleBookmark?()
                        } label: {
                            Label(isBookmarked ? String(localized: "移除书签") : String(localized: "添加书签"),
                                  systemImage: isBookmarked ? "bookmark.fill" : "bookmark")
                        }
                    }
                    Button {
                        themeIndex = themeIndex == 3 ? 0 : 3
                    } label: {
                        Label(themeIndex == 3 ? String(localized: "日间模式") : String(localized: "夜间模式"),
                              systemImage: themeIndex == 3 ? "sun.max" : "moon")
                    }
                    ForEach(ChineseConvertMode.allCases, id: \.rawValue) { mode in
                        Button {
                            chineseModeRaw = mode.rawValue
                        } label: {
                            Label("繁简 · \(NSLocalizedString(mode.displayName, comment: ""))",
                                  systemImage: chineseModeRaw == mode.rawValue ? "checkmark" : "character.textbox")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("更多")
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            ReaderSettingsView(fontSize: $fontSize, lineHeight: $lineHeight, themeIndex: $themeIndex)
        }
        .onChange(of: pageMode) { _ in
            recompute()
            if !isScrollMode {
                currentPage = min(initialPage, max(pages.count - 1, 0))
                pagerKey += 1
            } else {
                currentPage = 0
                onPageChange?(0)
            }
        }
        .onDisappear {
            stopAutoPage()
            // P2-F：离开阅读器恢复系统熄屏策略
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .gesture(
            DragGesture()
                .onEnded { value in
                    // 手动滑动时暂停自动翻页
                    if isAutoPaging, abs(value.translation.width) > 40 {
                        stopAutoPage()
                    }
                    // 横向模式：章节首/末页边缘横向滑动切换章节。
                    // 滚动模式：左右滑仍可切章（避免与上下滚冲突，阈值略高）。
                    guard let onPrevChapter, let onNextChapter else { return }
                    if isScrollMode {
                        if value.translation.width > 120 { onPrevChapter() }
                        else if value.translation.width < -120 { onNextChapter() }
                        return
                    }
                    // 注意：不能用 pages.count > 1 作前提——单页章节也需要能切章（P0-3）。
                    if value.translation.width > 100, currentPage <= 0 {
                        onPrevChapter()
                    } else if value.translation.width < -100, currentPage >= pages.count - 1 {
                        onNextChapter()
                    }
                },
            including: isScrollMode ? .subviews : .all
        )
    }

    private func scrollReader(viewportHeight: CGFloat) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if scrollFeed.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(scrollParagraphs.indices, id: \.self) { index in
                                scrollParagraph(scrollParagraphs[index], index: index, isCurrent: true)
                                    .id(index)
                            }
                        }
                        .padding(.horizontal, pageMargin)
                        .padding(.vertical, 24)
                    } else {
                        ForEach(scrollFeed) { entry in
                            scrollChapter(entry)
                        }
                    }
                    if showFeedLoading {
                        HStack(spacing: 8) {
                            ProgressView().tint(theme.textColor)
                            Text("加载下一章…")
                                .font(.caption)
                                .foregroundStyle(theme.textColor.opacity(0.6))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                    }
                }
            }
            .coordinateSpace(name: "reader-feed-viewport")
            .background(theme.background)
            // 手势挂在 ScrollView 上并同时识别，不能用兄弟透明层截走纵向滚动。
            .simultaneousGesture(SpatialTapGesture().onEnded { event in
                handleTap(ReaderTapZone.action(point: event.location, in: pageSize, layout: tapLayout))
            })
            .simultaneousGesture(DragGesture().onEnded { value in
                guard abs(value.translation.width) > 120,
                      abs(value.translation.width) > abs(value.translation.height) else { return }
                if isAutoPaging { stopAutoPage() }
                if value.translation.width > 0 { onPrevChapter?() }
                else { onNextChapter?() }
            })
            .onPreferenceChange(ReaderFeedFramesKey.self) { frames in
                guard !loadingContent else { return }
                let positions = frames.map {
                    ReaderChapterFeed.Frame(chapter: $0.key, minY: Double($0.value.minY), maxY: Double($0.value.maxY))
                }
                if let chapter = ReaderChapterFeed.chapterAtViewport(positions, height: Double(viewportHeight)) {
                    onVisibleChapterChange?(chapter)
                }
                // onAppear 会对离屏预布局触发；用真实视口判断是否已接近尾章末端。
                if hasMoreFeed, let tail = scrollFeed.last, let frame = frames[tail.id],
                   frame.maxY > 0, frame.maxY <= viewportHeight + 120 {
                    onFeedEnd?()
                }
            }
            .overlay {
                if loadingContent {
                    ZStack {
                        theme.background.opacity(0.55)
                        ProgressView("加载中…").tint(theme.textColor)
                    }
                }
            }
            .onChange(of: tts.highlightParagraph) { index in
                guard tts.isActive, let index, index >= 0 else { return }
                withAnimation(.easeInOut(duration: 0.25)) {
                    if let entry = scrollFeed.first(where: { $0.id.index == chapterIndex }) {
                        proxy.scrollTo(ReaderFeedParagraphID(chapter: entry.id, index: index), anchor: .top)
                    } else {
                        proxy.scrollTo(index, anchor: .center)
                    }
                }
            }
        }
        // 追加保持身份与滚动位置；手动切章/重载/自动续章才重建视口。
        .id(scrollFeedGeneration)
    }

    private func scrollChapter(_ entry: ReaderChapterFeed.Entry) -> some View {
        let text = ChineseConverter.convert(entry.text, mode: chineseMode)
        let paragraphs = ReadAloudMapper.segments(for: text).paragraphs
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(paragraphs.indices, id: \.self) { index in
                scrollParagraph(paragraphs[index], index: index, isCurrent: entry.id.index == chapterIndex)
                    .id(ReaderFeedParagraphID(chapter: entry.id, index: index))
            }
        }
        .padding(.horizontal, pageMargin)
        .padding(.vertical, 24)
        .background {
            GeometryReader { geometry in
                Color.clear.preference(key: ReaderFeedFramesKey.self,
                                       value: [entry.id: geometry.frame(in: .named("reader-feed-viewport"))])
            }
        }
        .id(entry.id)
    }

    private func scrollParagraph(_ text: String, index: Int, isCurrent: Bool) -> some View {
        Text(text)
            .font(readerFont)
            .lineSpacing(fontSize * (lineHeight - 1))
            .foregroundColor(theme.textColor)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.bottom, paragraphSpacing)
            .background(isCurrent ? scrollHighlightColor(index) : Color.clear)
    }

    private func recompute() {
        let content = displayContent
        // 朗读高亮坐标系：UTF-16 前缀（页内范围换算 + 滚动高亮）
        var prefix = [0]
        var pos = 0
        for c in content { pos += String(c).utf16.count; prefix.append(pos) }
        utf16Prefix = prefix
        // 单章滚动模式段落（与 TTS 段落下标对齐，用于高亮/自动滚动）
        scrollParagraphs = ReadAloudMapper.segments(for: content).paragraphs
        guard !isScrollMode else {
            pages = []
            return
        }
        let settings = ReaderPageSettings(
            fontSize: fontSize,
            lineHeight: lineHeight,
            pageWidth: pageSize.width,
            // P2 修复：页高扣除底部控件条 + 安全区，正文不被遮挡
            pageHeight: max(pageSize.height - bottomReserved, 1),
            horizontalInset: pageMargin,
            paragraphSpacing: paragraphSpacing,
            fontDesign: fontDesignRaw
        )
        // 分页在转换后文本上，保证页界与显示一致
        pages = PageLayoutEngine.paginate(text: displayContent, settings: settings)
        currentPage = min(currentPage, max(pages.count - 1, 0))
    }

    // MARK: - 朗读高亮（4.6）

    /// 当前朗读句在本页文本（`slice(displayContent, page:)`）内的 UTF-16 范围。
    private func highlightLocalRange(for page: ReaderPage) -> NSRange? {
        guard let hr = tts.highlightRange,
              utf16Prefix.indices.contains(page.start),
              utf16Prefix.indices.contains(page.end) else { return nil }
        let pageStart = utf16Prefix[page.start]
        let pageEnd = utf16Prefix[page.end]
        let localStart = hr.location - pageStart
        let localEnd = hr.location + hr.length - pageStart
        let clampedStart = max(localStart, 0)
        let clampedEnd = min(localEnd, pageEnd - pageStart)
        guard clampedEnd > clampedStart else { return nil }
        return NSRange(location: clampedStart, length: clampedEnd - clampedStart)
    }

    /// 滚动模式「加载下一章」指示是否可见（正文非空）。
    private var showFeedLoading: Bool {
        hasMoreFeed && !(scrollFeed.isEmpty ? displayContent.isEmpty : scrollFeed.allSatisfy { $0.text.isEmpty })
    }

    /// 单章滚动模式：当前朗读段落高亮背景色。
    private func scrollHighlightColor(_ idx: Int) -> Color {
        (tts.isActive && tts.highlightParagraph == idx) ? Color.yellow.opacity(0.3) : Color.clear
    }

    /// 自动翻页：把当前页定位到包含朗读句的页（TTS 播放中）。
    private func turnToHighlightPage() {
        guard let hr = tts.highlightRange, !pages.isEmpty, tts.isActive else { return }
        for (i, page) in pages.enumerated() {
            guard utf16Prefix.indices.contains(page.start), utf16Prefix.indices.contains(page.end) else { continue }
            let ps = utf16Prefix[page.start]
            let pe = utf16Prefix[page.end]
            if hr.location >= ps && hr.location + hr.length <= pe {
                if currentPage != i { currentPage = i }
                return
            }
        }
        // 跨页句：定位到包含其起始字符的页
        if let startPage = pages.firstIndex(where: { page in
            guard utf16Prefix.indices.contains(page.start), utf16Prefix.indices.contains(page.end) else { return false }
            return hr.location >= utf16Prefix[page.start] && hr.location < utf16Prefix[page.end]
        }) {
            if currentPage != startPage { currentPage = startPage }
        }
    }

    private var progressLabel: String {
        if isScrollMode {
            return String(localized: "\(chapterIndex + 1)/\(max(chapterCount, 1)) 章 · 滚动")
        }
        switch progressMode {
        case .page:
            return String(localized: "\(globalPageOffset + currentPage + 1)/\(max(totalBookPages, 1)) 页")
        case .chapter:
            return String(localized: "\(chapterIndex + 1)/\(max(chapterCount, 1)) 章 · \(currentPage + 1)/\(max(pages.count, 1))")
        }
    }

    /// 全书进度百分比（左下角常驻，番茄式）
    private var globalProgressPercent: Int {
        let value = ReaderProgress.sliderValue(
            page: globalPageOffset + currentPage,
            pageCount: max(totalBookPages, 1)
        )
        return Int((value * 100).rounded())
    }

    /// 覆盖/无动画翻页：当前页替换（v1，不做 3D 卷页）
    private var coverPager: some View {
        ZStack {
            if !pages.isEmpty {
                ReaderPageView(
                    text: PageLayoutEngine.slice(displayContent, page: pages[currentPage]),
                    theme: theme,
                    fontSize: fontSize,
                    lineHeight: lineHeight,
                    horizontalInset: pageMargin,
                    paragraphSpacing: paragraphSpacing,
                    fontDesign: fontDesignRaw,
                    onTap: { point, size in
                        let action = ReaderTapZone.action(point: point, in: size, layout: tapLayout)
                        handleTap(action)
                    },
                    onLookup: { word in onLookup?(word) },
                    onSpeak: { word in tts.speakSelection(word) },
                    highlightLocalRange: highlightLocalRange(for: pages[currentPage])
                )
                .id(currentPage)
                .transition(pagerTransition)
            }
        }
        .animation(pageAnimationRaw == 2 ? nil : .easeInOut(duration: 0.22), value: currentPage)
    }

    private var pagerTransition: AnyTransition {
        if pageAnimationRaw == 2 {
            return .identity
        }
        return .asymmetric(
            insertion: .move(edge: pageTurnForward ? .trailing : .leading),
            removal: .identity
        )
    }

    /// 展开的底部菜单：进度 + 模式/亮度 + 图标栏（目录/Aa/听书/书签/自动/关闭）
    private var readerChromeBar: some View {
        VStack(spacing: 10) {
            // 进度行：上一章 | 进度标签 + 滑杆 | 下一章
            HStack(spacing: 12) {
                if onPrevChapter != nil {
                    Button { onPrevChapter?() } label: {
                        Image(systemName: "chevron.left")
                            .foregroundStyle(theme.textColor.opacity(0.8))
                    }
                    .accessibilityLabel("上一章")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(progressLabel)
                        .font(.caption2)
                        .foregroundStyle(theme.textColor.opacity(0.7))
                    Slider(
                        value: Binding(
                            get: { progressSlider },
                            set: { newVal in
                                progressSlider = newVal
                                applyProgressSlider(newVal, commit: false)
                            }
                        ),
                        in: 0...1,
                        onEditingChanged: { editing in
                            isDraggingProgress = editing
                            if !editing {
                                applyProgressSlider(progressSlider, commit: true)
                            }
                        }
                    )
                    .tint(ReaderTheme.tomatoRed)
                    .accessibilityLabel(progressMode == .chapter ? String(localized: "章节进度") : String(localized: "页进度"))
                }
                if onNextChapter != nil {
                    Button { onNextChapter?() } label: {
                        Image(systemName: "chevron.right")
                            .foregroundStyle(theme.textColor.opacity(0.8))
                    }
                    .accessibilityLabel("下一章")
                }
            }
            // 模式行：按页/按章 + 亮度
            HStack(spacing: 12) {
                Picker("进度", selection: $progressModeRaw) {
                    Text("按页").tag(0)
                    Text("按章").tag(1)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 160)
                Spacer()
                Image(systemName: "sun.min")
                    .font(.caption)
                    .foregroundStyle(theme.textColor.opacity(0.7))
                Slider(value: $brightness, in: 0.2...1.0)
                    .frame(maxWidth: 120)
                    .tint(ReaderTheme.tomatoRed)
                    .onChange(of: brightness) { value in
                        UIScreen.main.brightness = value
                    }
                    .accessibilityLabel("亮度")
            }
            // 图标行：目录 | Aa | 听书 | 书签 | 自动 | 关闭
            HStack(spacing: 4) {
                if onOpenTOC != nil {
                    chromeButton(String(localized: "目录"), systemImage: "list.bullet") { onOpenTOC?() }
                }
                chromeButton("Aa", systemImage: "textformat.size") { showSettings = true }
                chromeButton(String(localized: "听书"), systemImage: tts.state == .playing ? "pause.circle" : "speaker.wave.2") { toggleTTS() }
                if onToggleBookmark != nil {
                    chromeButton(String(localized: "书签"), systemImage: isBookmarked ? "bookmark.fill" : "bookmark") { onToggleBookmark?() }
                }
                chromeButton(isAutoPaging ? String(localized: "停自动") : String(localized: "自动"), systemImage: isAutoPaging ? "pause.fill" : "play.fill") { toggleAutoPage() }
                Spacer()
                chromeButton(String(localized: "关闭"), systemImage: "xmark") { showChrome = false }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 12)
    }

    /// 底部图标按钮（图标 + 文字）
    private func chromeButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: systemImage)
                    .font(.system(size: 17))
                Text(title)
                    .font(.caption2)
            }
            .foregroundStyle(theme.textColor.opacity(0.8))
            .frame(maxWidth: .infinity)
        }
        .accessibilityLabel(title)
    }

    private func handleTap(_ action: ReaderTapAction) {
        // chrome 展开时：点正文任意位置先收起，避免误翻页
        if showChrome {
            showChrome = false
            return
        }
        // 手动点翻页时停止自动翻页
        if action == .prevPage || action == .nextPage || action == .prevChapter || action == .nextChapter {
            if isAutoPaging { stopAutoPage() }
        }
        switch action {
        case .toggleMenu:
            showChrome = true
        case .prevPage:
            turnPage(forward: false)
        case .nextPage:
            turnPage(forward: true)
        case .prevChapter:
            onPrevChapter?()
        case .nextChapter:
            onNextChapter?()
        case .none:
            break
        }
    }

    /// 音量键翻页：KVO 观察输出音量，离散化后交给 VolumePageTurner 防抖并翻页。
    private func setupVolumeKeyPaging() {
        volumeKey.isEnabled = volumePageTurn
        volumeKey.onDirection = { dir in self.turnPage(forward: dir == .forward) }
        volumeKey.start()
    }

    private func teardownVolumeKeyPaging() {
        volumeKey.stop()
    }

    private func turnPage(forward: Bool) {
        if isScrollMode {
            if forward { onNextChapter?() } else { onPrevChapter?() }
            return
        }
        pageTurnForward = forward
        if forward {
            if currentPage < pages.count - 1 {
                currentPage += 1
            } else {
                onNextChapter?()
            }
        } else {
            if currentPage > 0 {
                currentPage -= 1
            } else {
                onPrevChapter?()
            }
        }
    }

    /// 听书：未开始时用当前可见正文起播，已开始则暂停/继续
    private func toggleTTS() {
        if tts.isActive {
            tts.toggle()
        } else if canStartTTS {
            tts.speak(displayContent)
        }
    }

    private func toggleAutoPage() {
        if isAutoPaging {
            stopAutoPage()
        } else {
            startAutoPage()
        }
    }

    private func startAutoPage() {
        stopAutoPage()
        isAutoPaging = true
        // 自动翻页时保持常亮
        UIApplication.shared.isIdleTimerDisabled = true
        let interval = ReaderAutoPager.clampInterval(autoPageInterval)
        autoPageInterval = interval
        autoPageTask = Task { @MainActor in
            var lastFire: Date?
            while !Task.isCancelled, isAutoPaging {
                let now = Date()
                if ReaderAutoPager.shouldTurn(
                    now: now, lastFire: lastFire, intervalSeconds: interval,
                    isRunning: true, isPaused: false
                ) {
                    turnPage(forward: true)
                    lastFire = now
                }
                try? await Task.sleep(nanoseconds: 200_000_000) // 200ms 轮询
            }
        }
        Haptics.success()
    }

    private func stopAutoPage() {
        isAutoPaging = false
        autoPageTask?.cancel()
        autoPageTask = nil
        applyKeepAwake()
    }

    private func syncProgressSlider() {
        switch progressMode {
        case .page:
            let global = globalPageOffset + currentPage
            progressSlider = ReaderProgress.sliderValue(page: global, pageCount: max(totalBookPages, 1))
        case .chapter:
            progressSlider = ReaderProgress.sliderValue(chapter: chapterIndex, chapterCount: max(chapterCount, 1))
        }
    }

    private func applyProgressSlider(_ value: Double, commit: Bool) {
        switch progressMode {
        case .page:
            guard commit else { return }
            let global = ReaderProgress.pageIndex(slider: value, pageCount: max(totalBookPages, 1))
            if global != globalPageOffset + currentPage {
                onJumpToGlobalPage?(global)
            }
        case .chapter:
            guard commit else { return }
            let idx = ReaderProgress.chapterIndex(slider: value, chapterCount: max(chapterCount, 1))
            if idx != chapterIndex {
                onJumpChapter?(idx)
            }
        }
    }

    private func updateBottomReserved(safeBottom: CGFloat) {
        bottomReserved = (showChrome ? 110 : 0) + safeBottom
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
    @AppStorage("reader_page_mode") private var pageMode = 0
    @AppStorage("reader_page_animation") private var pageAnimationRaw = 0
    @AppStorage("reader_progress_mode") private var progressModeRaw = 0
    @AppStorage("reader_tap_layout") private var tapLayoutRaw = 0
    @AppStorage("reader_auto_page_interval") private var autoPageInterval = ReaderAutoPager.defaultIntervalSeconds
    @AppStorage("reader_volume_page_turn") private var volumePageTurn = false
    @AppStorage("reader_orientation") private var readerOrientation = 0
    @AppStorage("reader_chinese_mode") private var chineseModeRaw = 0
    @AppStorage("reader_show_global_progress") private var showGlobalProgress = true
    @AppStorage("reader_page_margin") private var pageMargin = 20.0
    @AppStorage("reader_paragraph_spacing") private var paragraphSpacing = 0.0
    @AppStorage("reader_font_design") private var fontDesignRaw = 0
    @State private var brightness: CGFloat = {
        UIScreen.main.brightness
    }()

    var body: some View {
        NavigationStack {
            Form {
                Section("字号 \(Int(fontSize))") {
                    // P2-F：快捷预设
                    HStack(spacing: 12) {
                        ForEach([(14, String(localized: "小")), (18, String(localized: "中")), (22, String(localized: "大")), (26, String(localized: "特大"))], id: \.0) { size, label in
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
                Section("页边距 \(Int(pageMargin))") {
                    Slider(value: $pageMargin, in: 10...40, step: 2) {
                        Text("页边距")
                    } minimumValueLabel: {
                        Text("窄")
                    } maximumValueLabel: {
                        Text("宽")
                    }
                }
                Section("段距 \(Int(paragraphSpacing))") {
                    Slider(value: $paragraphSpacing, in: 0...20, step: 1) {
                        Text("段距")
                    } minimumValueLabel: {
                        Text("紧凑")
                    } maximumValueLabel: {
                        Text("宽松")
                    }
                }
                Section("字体") {
                    Picker("字体", selection: $fontDesignRaw) {
                        Text("默认").tag(0)
                        Text("衬线").tag(1)
                        Text("等宽").tag(2)
                        Text("宋体").tag(3)
                        Text("楷体").tag(4)
                    }
                    .pickerStyle(.segmented)
                }
                Section("翻页模式") {
                    Picker("翻页", selection: $pageMode) {
                        Text("横向翻页").tag(0)
                        Text("上下滚动").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("翻页模式")
                    Toggle("音量键翻页", isOn: $volumePageTurn)
                }
                Section("方向") {
                    Picker("方向", selection: $readerOrientation) {
                        Text("自动").tag(0)
                        Text("竖屏").tag(1)
                        Text("横屏左").tag(2)
                        Text("横屏右").tag(3)
                        Text("竖屏+横屏左").tag(4)
                        Text("竖屏+横屏右").tag(5)
                    }
                    .accessibilityLabel("阅读方向")
                }
                Section("翻页动画") {
                    Picker("动画", selection: $pageAnimationRaw) {
                        Text("滑动").tag(0)
                        Text("覆盖").tag(1)
                        Text("无动画").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("翻页动画")
                }
                Section("进度条") {
                    Picker("进度", selection: $progressModeRaw) {
                        Text("按页").tag(0)
                        Text("按章").tag(1)
                    }
                    .pickerStyle(.segmented)
                }
                Section("点击区域") {
                    Picker("布局", selection: $tapLayoutRaw) {
                        Text("左中右三列").tag(0)
                        Text("九宫格").tag(1)
                    }
                    .pickerStyle(.segmented)
                    Text("左：上一页 · 中：菜单/进度 · 右：下一页")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Section("繁简转换") {
                    Picker("繁简", selection: $chineseModeRaw) {
                        ForEach(ChineseConvertMode.allCases, id: \.rawValue) { mode in
                            Text(NSLocalizedString(mode.displayName, comment: "")).tag(mode.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("繁简转换")
                }
                Section("自动翻页间隔 \(Int(ReaderAutoPager.clampInterval(autoPageInterval))) 秒") {
                    HStack(spacing: 8) {
                        ForEach(ReaderAutoPager.presets, id: \.self) { sec in
                            Button {
                                autoPageInterval = sec
                            } label: {
                                Text("\(Int(sec))s")
                                    .font(.caption)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        Int(autoPageInterval) == Int(sec)
                                            ? Color.accentColor.opacity(0.2) : Color.clear,
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Slider(
                        value: Binding(
                            get: { ReaderAutoPager.clampInterval(autoPageInterval) },
                            set: { autoPageInterval = ReaderAutoPager.clampInterval($0) }
                        ),
                        in: ReaderAutoPager.minIntervalSeconds...ReaderAutoPager.maxIntervalSeconds,
                        step: 1
                    )
                    Text("阅读页点 ▶ 开始；手动翻页或滑动会停止")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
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
                Section(String(format: NSLocalizedString("亮度 %lld%%", comment: ""), Int(brightness * 100))) {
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
                    Toggle("左下角显示全书进度", isOn: $showGlobalProgress)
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

/// 音量键翻页观察器（引用类型，SwiftUI 用 `@State` 留住引用）。
/// 用 KVO 观察 `AVAudioSession.outputVolume`（版本安全，不依赖 iOS 16.4 的新通知符号），
/// 把连续音量变化离散化为上下事件，交给 `VolumePageTurner` 防抖后回调方向。
final class VolumeKeyObserver {
    var onDirection: ((VolumeTurnDirection) -> Void)?
    private let turner = VolumePageTurner()
    private var observation: NSKeyValueObservation?
    private var lastVolume: Float = AVAudioSession.sharedInstance().outputVolume

    var isEnabled = false {
        didSet { turner.isEnabled = isEnabled }
    }

    func start() {
        lastVolume = AVAudioSession.sharedInstance().outputVolume
        turner.isEnabled = isEnabled
        observation = AVAudioSession.sharedInstance().observe(\.outputVolume) { [weak self] session, _ in
            DispatchQueue.main.async { self?.volumeChanged(session.outputVolume) }
        }
    }

    func stop() {
        observation?.invalidate()
        observation = nil
    }

    private func volumeChanged(_ current: Float) {
        guard isEnabled else { return }
        let delta = current - lastVolume
        guard abs(delta) >= 0.02 else { return }
        lastVolume = current
        if let dir = turner.onVolumeChange(isUp: delta > 0) {
            onDirection?(dir)
        }
    }
}
