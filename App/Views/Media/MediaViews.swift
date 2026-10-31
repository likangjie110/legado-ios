import AVFoundation
import AVKit
import LegadoCore
import SwiftUI
import WebKit

/// 音频书播放视图（等价 Android AudioPlayActivity）
struct AudioBookView: View {
    @StateObject private var model = AudioBookViewModel()

    var body: some View {
        VStack(spacing: 20) {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.accentColor.opacity(0.15))
                .frame(width: 120, height: 160)
                .overlay(Image(systemName: "headphones").font(.system(size: 48)).foregroundStyle(Color.accentColor))
            Text(model.title.isEmpty ? String(localized: "音频书") : model.title)
                .font(.headline)
            Text(model.currentTitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(spacing: 40) {
                Button {
                    model.previous()
                } label: {
                    Image(systemName: "backward.fill").font(.title2)
                }
                Button {
                    model.playPause()
                } label: {
                    Image(systemName: model.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 56))
                }
                Button {
                    model.next()
                } label: {
                    Image(systemName: "forward.fill").font(.title2)
                }
            }
            HStack(spacing: 16) {
                AudioSleepTimerBar(model: model)
                AudioRateMenu(model: model)
                AudioPlayModeMenu(model: model)
            }
            List(model.items, id: \.self) { url in
                Button {
                    model.playIndex(url)
                } label: {
                    HStack {
                        Text(URL(string: url)?.lastPathComponent ?? url)
                            .lineLimit(1)
                        Spacer()
                        if model.currentURL == url { Image(systemName: "speaker.wave.2.fill").foregroundStyle(Color.accentColor) }
                    }
                }
            }
            .listStyle(.plain)
            // P2-14：明确标注演示数据，避免误以为功能损坏
            Text("当前为演示数据，真实音频书源接线待完善")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding()
        .navigationTitle("音频播放")
        .navigationBarTitleDisplayMode(.inline)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in model.tick() }
        .onAppear { model.loadDemo() }
    }
}

/// 音频书 ViewModel（桥接 AudioPlaylistController）
@MainActor
final class AudioBookViewModel: ObservableObject {
    @Published var items: [String] = []
    @Published var isPlaying = false
    @Published var currentIndex = 0
    @Published var currentURL: String?
    @Published var title = ""
    @Published var currentTitle = ""
    // B15-f 音频后台下载
    /// 已下载章节下标集合
    @Published private(set) var downloaded: Set<Int> = []
    @Published private(set) var isDownloading = false
    /// 下载进度文案（如 "3/10"）
    @Published private(set) var downloadProgress = ""
    /// 下载完成 toast 文案（nil 不显示）
    @Published var downloadMessage: String?
    /// 当前播放倍速（B15；与 UserDefaults 同 key `audio_rate` 持久化）
    @Published var rate: Float
    /// 播放模式（B15；与 UserDefaults 同 key `audio_play_mode` 持久化）
    @Published var playMode: AudioPlaylistController.PlayMode
    /// 定时停止剩余秒数（nil 未开启；B15）
    @Published private(set) var timerRemaining: Int?

    private let controller = AudioPlaylistController(player: AVFoundationAudioPlayer())
    private var titles: [String] = []
    // B15-f：networkItems 为下载源（网络音频 URL）；items 为有效播放/展示 URL（已下载章替换为本地）
    private var networkItems: [String] = []
    private var downloader: AudioBookDownloader?
    /// 逐章真实播放地址解析（视图注入：书源 content rule 懒解析；解析失败返回 nil）
    private var resolvePlayUrl: ((Int) async -> String?)?
    /// 远程命令控制者身份：每个音频书页面实例独立，离开页面时释放。
    private let remoteOwner = AudioCommandOwner.audioBook(UUID())
    private var remoteOwnerClaimed = false
    /// 倍速持久化 key（与 UserDefaults 同 key `audio_rate` 一致）
    private static let rateKey = "audio_rate"
    /// 播放模式持久化 key
    private static let playModeKey = "audio_play_mode"

    init() {
        rate = Self.readRate()
        playMode = Self.readPlayMode()
        controller.setPlayMode(playMode)
        controller.onStateChange = { [weak self] index, playing in
            guard let self else { return }
            self.currentIndex = index
            self.isPlaying = playing
            self.currentURL = index < self.items.count ? self.items[index] : nil
            self.currentTitle = index < self.titles.count ? self.titles[index] : ""
            AudioNowPlayingManager.shared.update(title: self.currentTitle, isPlaying: playing, rate: self.rate)
            // 首次起播时接管远程命令；此后暂停仍保留，锁屏/耳机键可恢复。
            if playing { self.claimRemoteCommands() }
        }
        // 没有其他控制者（朗读）占用时先登记，保持音频书原有的锁屏播放/暂停行为；
        // 朗读激活后会接管，停止后回落到这里登记的音频书。
        if AudioNowPlayingManager.shared.activeOwner == nil {
            claimRemoteCommands()
        }
    }

    deinit {
        AudioNowPlayingManager.shared.release(remoteOwner)
    }

    /// 登记远程命令控制者（只登记一次，避免每次切章重复抢控制权）。
    private func claimRemoteCommands() {
        guard !remoteOwnerClaimed else { return }
        remoteOwnerClaimed = true
        AudioNowPlayingManager.shared.claim(
            remoteOwner,
            handlers: RemoteCommandHandlers(
                play: { [weak self] in self?.resumePlay() },
                pause: { [weak self] in self?.pausePlay() },
                next: { [weak self] in self?.next() },
                previous: { [weak self] in self?.previous() }
            ))
    }

    private static func readRate() -> Float {
        let stored = UserDefaults.standard.float(forKey: rateKey)
        // 未设置（0）时使用默认 1.0
        return stored > 0 ? min(max(stored, 0.25), 2.0) : 1.0
    }

    private static func readPlayMode() -> AudioPlaylistController.PlayMode {
        let raw = UserDefaults.standard.integer(forKey: playModeKey)
        return AudioPlaylistController.PlayMode(rawValue: raw) ?? .order
    }

    /// 设置倍速：转发到控制器、持久化、并触发 UI 更新。
    func setRate(rate: Float) {
        let clamped = min(max(rate, 0.25), 2.0)
        controller.setRate(clamped)
        self.rate = clamped
        UserDefaults.standard.set(clamped, forKey: Self.rateKey)
        objectWillChange.send()
        AudioNowPlayingManager.shared.update(title: currentTitle, isPlaying: isPlaying, rate: clamped)
    }

    /// 设置播放模式：转发到控制器、持久化、并触发 UI 更新。
    func setPlayMode(_ mode: AudioPlaylistController.PlayMode) {
        controller.setPlayMode(mode)
        self.playMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: Self.playModeKey)
        objectWillChange.send()
    }

    func loadDemo() {
        // 演示：音频书章节
        load(
            items: [
                "https://example.com/audio/1.mp3",
                "https://example.com/audio/2.mp3",
                "https://example.com/audio/3.mp3",
            ], titles: ["第一章", "第二章", "第三章"], title: "演示音频书")
    }

    /// 以书籍章节加载播放列表（媒体书源接线）；已下载章优先本地文件 URL。
    func load(items: [String], titles: [String], title: String) {
        self.title = title
        self.titles = titles
        self.networkItems = items
        refreshEffectiveItems()
        controller.setItems(items)
    }

    /// 配置后台下载器（书源接线视图注入 httpClient、书名与逐章真实地址解析）。
    /// `resolvePlayUrl` 负责按 content rule 取某章真实媒体地址，解析失败返回 nil（该章下载时跳过并计数）。
    func configureDownload(
        client: HttpClient,
        bookName: String,
        resolvePlayUrl: @escaping (Int) async -> String?
    ) {
        downloader = AudioBookDownloader(client: client, bookName: bookName)
        self.resolvePlayUrl = resolvePlayUrl
        refreshEffectiveItems()
    }

    /// 是否可发起下载（已配置下载器且存在章节）。
    var canDownload: Bool { downloader != nil && !networkItems.isEmpty }

    /// B15-f：逐章解析真实媒体地址后下载到 Documents/audio/<书名>/<index>.mp3。
    /// 已下载章跳过；解析失败 / 无可用地址的章跳过并计数，不中断后续章节。
    func downloadAll() {
        guard let downloader, !isDownloading, !networkItems.isEmpty else { return }
        isDownloading = true
        let total = networkItems.count
        downloadProgress = "0/\(total)"
        Task {
            var skipped = 0
            for index in 0..<total {
                let resolved = await resolvedPlayUrl(at: index)
                switch AudioBookDownloadPlanner.step(
                    resolvedPlayUrl: resolved,
                    isDownloaded: downloader.isDownloaded(index: index)
                ) {
                case .alreadyDownloaded:
                    break
                case .unresolved:
                    skipped += 1
                case .download(let url):
                    let written = await downloader.download(index: index, url: url)
                    if !written { skipped += 1 }
                }
                downloadProgress = "\(index + 1)/\(total)"
            }
            refreshEffectiveItems()
            // 未播放时不打断：刷新 controller 引用列表，让 next/prev 也走本地文件。
            // 播放中不改 controller（避免中断当前曲目）；点击列表项 playIndex 仍会用最新 items。
            if !controller.isPlaying {
                controller.setItems(items, start: controller.currentIndex)
            }
            isDownloading = false
            if skipped > 0 {
                showToast(String(localized: "已下载 \(downloaded.count)/\(total) 章，跳过 \(skipped) 章"))
            } else {
                showToast(String(localized: "已下载 \(downloaded.count)/\(total) 章"))
            }
        }
    }

    /// 该章的真实媒体地址：优先用视图注入的 content rule 解析；未注入时退回现有网络 URL。
    private func resolvedPlayUrl(at index: Int) async -> String? {
        guard let resolvePlayUrl else {
            return index < networkItems.count ? networkItems[index] : nil
        }
        return await resolvePlayUrl(index)
    }

    /// 依据磁盘现状刷新 items（已下载章替换为本地 file URL）与 downloaded 集合。
    private func refreshEffectiveItems() {
        var effective = networkItems
        if let d = downloader {
            for i in effective.indices where d.isDownloaded(index: i) {
                effective[i] = d.fileURL(index: i).absoluteString
            }
            downloaded = Set(networkItems.indices.filter { d.isDownloaded(index: $0) })
        } else {
            downloaded = []
        }
        items = effective
        // 仅在某项已处于播放/选中时同步 currentURL（避免首次加载就把首行标记为"正在播放"）
        if currentIndex < items.count, currentURL != nil {
            currentURL = items[currentIndex]
        }
    }

    /// 显示一段时间后自动消失的 toast。
    private func showToast(_ message: String) {
        downloadMessage = message
        let current = message
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if self.downloadMessage == current { self.downloadMessage = nil }
        }
    }

    func playPause() { controller.playPause() }
    func next() { controller.next() }
    func previous() { controller.previous() }
    /// 远程「播放」命令：仅在存在曲目且暂停时恢复（B15）。
    func resumePlay() {
        guard !controller.items.isEmpty, !controller.isPlaying else { return }
        controller.playPause()
    }
    /// 远程「暂停」命令：仅在播放时暂停（B15）。
    func pausePlay() {
        guard controller.isPlaying else { return }
        controller.playPause()
    }
    func playIndex(_ url: String) {
        if let i = items.firstIndex(of: url) {
            controller.setItems(items, start: i)
            controller.play()
        }
    }

    /// 按下标播放（懒解析后调用）。
    func play(at index: Int) {
        guard index >= 0 && index < items.count else { return }
        controller.setItems(items, start: index)
        controller.play()
    }

    /// 懒解析：把某一章的播放地址替换为真实媒体地址（播放/下载共用 networkItems 数据源）。
    /// - 若被替换的正是「正在播放」的当前章：重新加载并起播，保证用真实地址（next/prev/自动播完换章后立即生效）。
    /// - 若未在播放：同步 controller 列表，供后续 play(at:) 使用。
    func updateNetworkUrl(at index: Int, to url: String) {
        guard index >= 0 && index < networkItems.count else { return }
        networkItems[index] = url
        refreshEffectiveItems()
        if index == controller.currentIndex && controller.isPlaying {
            controller.setItems(items, start: index)
            controller.play()
        } else if !controller.isPlaying {
            controller.setItems(items, start: controller.currentIndex)
        }
    }

    // MARK: - 定时停止（B15）

    /// 开启定时停止（分钟），超时自动停止；0/负数取消。
    func startTimer(minutes: Int) {
        controller.startTimer(minutes * 60)
        refreshRemaining()
    }

    func cancelTimer() {
        controller.cancelTimer()
        timerRemaining = nil
    }

    /// 每秒检查定时（App 视图层 onReceive 调用）；到点自动停止。
    func tick() {
        controller.tick()
        refreshRemaining()
    }

    private func refreshRemaining() {
        guard let deadline = controller.timerDeadline else {
            timerRemaining = nil
            return
        }
        timerRemaining = max(Int(deadline.timeIntervalSince(Date())), 0)
    }
}

/// 音频「定时停止」控件（B15）：剩余显示 + 分钟选择（关闭/15/30/60/90）
struct AudioSleepTimerBar: View {
    @ObservedObject var model: AudioBookViewModel

    var body: some View {
        HStack(spacing: 12) {
            if let remaining = model.timerRemaining {
                Label {
                    Text("定时 \(max(remaining / 60, 1)) 分")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                } icon: {
                    Image(systemName: "timer")
                        .foregroundStyle(.secondary)
                }
            }
            Menu {
                Button("关闭定时", role: .destructive) { model.cancelTimer() }
                    .disabled(model.timerRemaining == nil)
                Divider()
                ForEach([15, 30, 60, 90], id: \.self) { minutes in
                    Button("\(minutes) 分钟") { model.startTimer(minutes: minutes) }
                }
            } label: {
                Label("定时停止", systemImage: "timer")
                    .font(.subheadline)
            }
            .accessibilityLabel("定时停止")
        }
    }
}

/// 音频「倍速」控件（B15）：0.5–2.0 倍速选择，与 `@AppStorage("audio_rate")` 同 key 持久化。
struct AudioRateMenu: View {
    @ObservedObject var model: AudioBookViewModel
    private static let rates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

    var body: some View {
        Menu {
            ForEach(Self.rates, id: \.self) { rate in
                Button {
                    model.setRate(rate: rate)
                } label: {
                    if model.rate == rate {
                        Label(Self.label(rate), systemImage: "checkmark")
                    } else {
                        Text(Self.label(rate))
                    }
                }
            }
        } label: {
            Label("倍速 \(Self.label(model.rate))", systemImage: "gauge")
                .font(.subheadline)
        }
        .accessibilityLabel("播放倍速")
    }

    /// "1x" / "1.25x"（整形去掉小数，其余保留）。
    private static func label(_ rate: Float) -> String {
        rate == rate.rounded() ? "\(Int(rate))x" : "\(rate)x"
    }
}

/// 音频「播放模式」控件（B15）：顺序 / 单曲循环 / 随机，与 `UserDefaults("audio_play_mode")` 同 key 持久化。
struct AudioPlayModeMenu: View {
    @ObservedObject var model: AudioBookViewModel

    var body: some View {
        Menu {
            ForEach(AudioPlaylistController.PlayMode.allCases, id: \.self) { mode in
                Button {
                    model.setPlayMode(mode)
                } label: {
                    if model.playMode == mode {
                        Label(Self.label(mode), systemImage: "checkmark")
                    } else {
                        Text(Self.label(mode))
                    }
                }
            }
        } label: {
            Label(Self.label(model.playMode), systemImage: "shuffle")
                .font(.subheadline)
        }
        .accessibilityLabel("播放模式")
    }

    private static func label(_ mode: AudioPlaylistController.PlayMode) -> String {
        switch mode {
        case .order: return String(localized: "顺序")
        case .single: return String(localized: "单曲")
        case .shuffle: return String(localized: "随机")
        }
    }
}

/// 视频书播放视图（B15：选集 + 富文本简介）。加载章节/简介，切章仅切换 AVPlayer item（复用同一 player 实例）。
struct VideoBookPlayerView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.dismiss) private var dismiss
    let book: Book
    /// 共享播放器控制器（B15-b 悬浮窗）：player 由页面提升到 App 级单例。
    @ObservedObject private var floating = FloatingVideoController.shared
    @State private var url: String?
    @State private var chapters: [Chapter] = []
    @State private var currentIndex = 0
    @State private var loaded = false
    @State private var showTOC = false
    @State private var showIntro = false
    // B15-a：弹幕。mock 数据源；真实源后续可替换。
    @State private var danmakuItems: [DanmakuItem] = DanmakuItem.mockDanmaku()
    @State private var showDanmaku = true

    private var currentChapter: Chapter? {
        chapters.indices.contains(currentIndex) ? chapters[currentIndex] : nil
    }

    private var currentChapterTitle: String { currentChapter?.title ?? "" }

    private var introHTML: String? {
        guard let intro = book.intro, !intro.isEmpty else { return nil }
        return BookIntroHTML.render(intro)
    }

    var body: some View {
        VStack(spacing: 0) {
            playerArea
            if let html = introHTML {
                introSection(html: html)
            }
        }
        .navigationTitle(book.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                // B15-b：悬浮小窗 —— 呼出悬浮窗并收起当前视频页，播放继续交给悬浮窗。
                Button {
                    floating.present()
                    dismiss()
                } label: {
                    Image(systemName: "pip.enter")
                }
                .accessibilityLabel("悬浮播放")
                if !chapters.isEmpty {
                    Button {
                        showTOC = true
                    } label: {
                        Image(systemName: "list.bullet")
                    }
                    .accessibilityLabel("选集")
                }
                // B15-a：弹幕开关（默认开）
                Button {
                    showDanmaku.toggle()
                } label: {
                    Image(systemName: showDanmaku ? "captions.bubble.fill" : "captions.bubble")
                }
                .accessibilityLabel("弹幕")
            }
        }
        .sheet(isPresented: $showTOC) {
            VideoChapterListView(chapters: chapters, currentIndex: currentIndex) { index in
                selectChapter(index)
            }
        }
        .task { await load() }
        .onDisappear {
            // B15-b：悬浮窗接管时不清停；仅当未进入悬浮模式（用户直接退出页面）才停止播放并清理。
            if !floating.isPresented {
                floating.stop()
            }
        }
    }

    @ViewBuilder
    private var playerArea: some View {
        Group {
            if let player = floating.player {
                VideoPlayer(player: player)
                    .ignoresSafeArea(edges: .bottom)
                    .overlay {
                        // B15-a：弹幕层（不拦截下方播放器手势）
                        if showDanmaku {
                            DanmakuView(items: danmakuItems, isPlaying: floating.isPlaying, currentTime: floating.currentTime)
                                .allowsHitTesting(false)
                        }
                    }
            } else if loaded {
                VStack(spacing: 12) {
                    Image(systemName: "video.slash").font(.largeTitle).foregroundStyle(.secondary)
                    Text("暂无视频地址").foregroundStyle(.secondary)
                }
            } else {
                ProgressView("加载中…")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) {
            if !currentChapterTitle.isEmpty {
                Text(currentChapterTitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.5), in: Capsule())
                    .padding(.top, 8)
            }
        }
    }

    private func introSection(html: String) -> some View {
        DisclosureGroup(isExpanded: $showIntro) {
            BookIntroWebView(html: html)
                .frame(height: 180)
        } label: {
            Text("简介")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func load() async {
        guard !loaded else { return }
        loaded = true
        var loadedChapters = (try? container.books.chapters(bookUrl: book.bookUrl)) ?? []
        if loadedChapters.isEmpty, let source = try? container.sources.getSource(book.origin) {
            loadedChapters =
                (try? await WebBook.getChapterListAwait(
                    bookSource: source, book: book, context: container.webBookContext())) ?? []
        }
        chapters = loadedChapters
        guard !chapters.isEmpty else { return }
        let idx = max(0, min(Int(book.durChapterIndex), chapters.count - 1))
        currentIndex = idx
        await resolveAndPlayChapter(idx)
    }

    /// 解析当前章节真实播放地址并播放（媒体 content rule；本地书/失败回退 chapter.url）。
    /// 同时接线真实弹幕：content rule 返回的 subContent → Bilibili XML/DPlayer JSON 解析；
    /// 无真实弹幕（本地书/解析失败）保留演示 mock（见 DanmakuItem.mockDanmaku 的『演示』标注）。
    private func resolveAndPlayChapter(_ index: Int) async {
        guard chapters.indices.contains(index) else { return }
        currentIndex = index
        let chapter = chapters[index]
        var playURL = chapter.url
        var hasRealDanmaku = false
        // 本地书（演示/UI 测试）直接用 chapter.url；网络书先跑 content rule 取真实媒体地址
        if !book.origin.hasPrefix("loc_"),
            let source = try? container.sources.getSource(book.origin),
            let mc = try? await WebBook.getMediaContentAwait(
                bookSource: source, book: book, chapter: chapter, context: container.webBookContext())
        {
            playURL = mc.playUrl
            if let danmaku = mc.danmaku, !danmaku.isEmpty {
                let entries = DanmakuParser.parse(danmaku)
                if !entries.isEmpty {
                    danmakuItems = entries.map(DanmakuItem.init(entry:))
                    hasRealDanmaku = true
                }
            }
        }
        if !hasRealDanmaku {
            danmakuItems = DanmakuItem.mockDanmaku()
        }
        setPlayer(url: playURL)
    }

    /// 切章/首次加载：转发给共享控制器（复用同一播放器，仅切换 URL）。
    private func setPlayer(url: String) {
        guard let videoURL = URL(string: url) else { return }
        floating.play(url: videoURL, title: currentChapterTitle)
        self.url = url
    }

    private func selectChapter(_ index: Int) {
        guard index >= 0 && index < chapters.count, index != currentIndex else { return }
        currentIndex = index
        Task { await resolveAndPlayChapter(index) }
        // 保存章节进度（与漫画/文本 saveProgress 一致）
        var b = book
        b.durChapterIndex = Int64(index)
        b.durChapterTitle = chapters[index].title
        try? container.books.saveBook(b)
    }
}

/// 视频播放视图（等价 Android VideoPlayerActivity；B15 后需传入 book 以加载选集/简介）
struct VideoPlayerView: View {
    let book: Book

    var body: some View {
        VideoBookPlayerView(book: book)
    }
}

/// 视频「选集」列表（B15）：sheet 呈现章节列表，仿漫画目录弹层。
private struct VideoChapterListView: View {
    let chapters: [Chapter]
    let currentIndex: Int
    let onSelect: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(Array(chapters.enumerated()), id: \.offset) { index, chapter in
                Button {
                    onSelect(index)
                    dismiss()
                } label: {
                    HStack {
                        Text(chapter.title)
                            .foregroundStyle(index == currentIndex ? Color.accentColor : .primary)
                        Spacer()
                        if index == currentIndex {
                            Image(systemName: "bookmark.fill")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }
            .navigationTitle("选集")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}

/// 书籍简介 WebView（B15）：WKWebView 渲染 intro HTML（html 变化时重载）。
struct BookIntroWebView: UIViewRepresentable {
    let html: String

    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.contentInsetAdjustmentBehavior = .never
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if context.coordinator.lastHTML != html {
            context.coordinator.lastHTML = html
            uiView.loadHTMLString(html, baseURL: nil)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var lastHTML: String?
    }
}

/// 将书籍简介（book.intro）渲染为可展示 HTML：已是 HTML 原样，纯文本则转义 + 分段。
enum BookIntroHTML {
    static func render(_ intro: String) -> String {
        let body =
            looksLikeHTML(intro)
            ? intro
            : escapeHTML(intro).replacingOccurrences(of: "\n", with: "<br>")
        let style =
            "body{font-family:-apple-system,system-ui;font-size:15px;line-height:1.6;padding:10px 14px;color:#3a3a3a;word-break:break-word;margin:0}"
        return """
            <html><head><meta name="viewport" content="width=device-width, initial-scale=1.0">
            <style>\(style)</style></head><body>\(body)</body></html>
            """
    }

    private static func looksLikeHTML(_ s: String) -> Bool {
        s.range(of: "<[a-zA-Z/][^>]*>", options: .regularExpression) != nil
    }

    private static func escapeHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

/// 漫画阅读（webtoon 纵向滚动，等价 Android ReadMangaActivity）
struct MangaReaderView: View {
    let imageURLs: [String]

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(imageURLs.enumerated()), id: \.offset) { _, url in
                    if let u = URL(string: url) {
                        // P2-13：带缓存加载，避免翻页时重复请求
                        CachedRemoteImage(url: u) { phase, _ in
                            switch phase {
                            case .success(let ui):
                                Image(uiImage: ui).resizable().scaledToFit()
                            case .failure:
                                Color.gray.frame(height: 120)
                                    .overlay(Image(systemName: "photo").foregroundStyle(.white))
                            case .empty:
                                ProgressView().frame(height: 120)
                            }
                        }
                    } else {
                        Color.gray.frame(height: 120)
                            .overlay(Image(systemName: "photo").foregroundStyle(.white))
                    }
                }
            }
        }
        .background(Color.black)
        .navigationTitle("漫画")
        .navigationBarTitleDisplayMode(.inline)
    }
}
