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
    var tts: TtsViewModel?
    var onPrevChapter: (() -> Void)?
    var onNextChapter: (() -> Void)?
    var onOpenTOC: (() -> Void)?
    var onDownload: (() -> Void)?

    @State private var fontSize: CGFloat = 18
    @State private var lineHeight: CGFloat = 1.6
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
                if pages.isEmpty {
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
                }
            }
            .onAppear {
                pageSize = geo.size
                recompute()
            }
            .onChange(of: fontSize) { _ in recompute() }
            .onChange(of: lineHeight) { _ in recompute() }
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
                if onDownload != nil {
                    Button {
                        onDownload?()
                    } label: {
                        Image(systemName: "arrow.down.circle")
                    }
                    .accessibilityLabel("下载本章")
                }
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
                    // 边缘横向滑动切换章节
                    guard pages.count > 1, let onPrevChapter, let onNextChapter else { return }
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
