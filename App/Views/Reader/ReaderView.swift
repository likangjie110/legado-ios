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
                recompute()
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
                recompute()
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
            pageHeight: pageSize.height
        )
        pages = PageLayoutEngine.paginate(text: content, settings: settings)
        currentPage = min(currentPage, max(pages.count - 1, 0))
    }
}

/// 阅读设置面板（字号/行距/主题）
struct ReaderSettingsView: View {
    @Binding var fontSize: CGFloat
    @Binding var lineHeight: CGFloat
    @Binding var themeIndex: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("字号 \(Int(fontSize))") {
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
