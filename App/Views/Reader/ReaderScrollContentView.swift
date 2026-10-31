import LegadoCore
import SwiftUI

private struct ReaderFeedFramesKey: PreferenceKey {
    static var defaultValue: [ReaderChapterFeed.ChapterID: CGRect] = [:]

    static func reduce(
        value: inout [ReaderChapterFeed.ChapterID: CGRect],
        nextValue: () -> [ReaderChapterFeed.ChapterID: CGRect]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct ReaderFeedParagraphID: Hashable {
    let chapter: ReaderChapterFeed.ChapterID
    let index: Int
}

struct ReaderScrollContentView: View {
    struct ContentState {
        let displayContent: String
        let paragraphs: [String]
        let feed: [ReaderChapterFeed.Entry]
        let generation: UUID?
        let hasMoreFeed: Bool
        let chapterIndex: Int
        let chineseMode: ChineseConvertMode
        let isLoading: Bool
        let isAutoPaging: Bool
        let isTTSActive: Bool
        let highlightedParagraph: Int?
    }

    struct Typography {
        let theme: ReaderTheme
        let font: Font
        let fontSize: CGFloat
        let lineHeight: CGFloat
        let pageMargin: CGFloat
        let paragraphSpacing: CGFloat
    }

    struct Actions {
        let tap: (CGPoint) -> Void
        let previousChapter: (() -> Void)?
        let nextChapter: (() -> Void)?
        let stopAutoPage: () -> Void
        let visibleChapterChange: ((ReaderChapterFeed.ChapterID) -> Void)?
        let feedEnd: (() -> Void)?
    }

    let viewportHeight: CGFloat
    let content: ContentState
    let typography: Typography
    let actions: Actions

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if content.feed.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(content.paragraphs.indices, id: \.self) { index in
                                scrollParagraph(content.paragraphs[index], index: index, isCurrent: true)
                                    .id(index)
                            }
                        }
                        .padding(.horizontal, typography.pageMargin)
                        .padding(.vertical, 24)
                    } else {
                        ForEach(content.feed) { entry in
                            scrollChapter(entry)
                        }
                    }
                    if showFeedLoading {
                        HStack(spacing: 8) {
                            ProgressView().tint(typography.theme.textColor)
                            Text("加载下一章…")
                                .font(.caption)
                                .foregroundStyle(typography.theme.textColor.opacity(0.6))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                    }
                }
            }
            .coordinateSpace(name: "reader-feed-viewport")
            .background(typography.theme.background)
            // Keep the tap and drag recognizers on the ScrollView so vertical scrolling remains available.
            .simultaneousGesture(
                SpatialTapGesture().onEnded { event in
                    actions.tap(event.location)
                }
            )
            .simultaneousGesture(
                DragGesture().onEnded { value in
                    guard abs(value.translation.width) > 120,
                        abs(value.translation.width) > abs(value.translation.height)
                    else { return }
                    if content.isAutoPaging { actions.stopAutoPage() }
                    if value.translation.width > 0 {
                        actions.previousChapter?()
                    } else {
                        actions.nextChapter?()
                    }
                }
            )
            .onPreferenceChange(ReaderFeedFramesKey.self) { frames in
                guard !content.isLoading else { return }
                let positions = frames.map {
                    ReaderChapterFeed.Frame(
                        chapter: $0.key,
                        minY: Double($0.value.minY),
                        maxY: Double($0.value.maxY)
                    )
                }
                if let chapter = ReaderChapterFeed.chapterAtViewport(positions, height: Double(viewportHeight)) {
                    actions.visibleChapterChange?(chapter)
                }
                // onAppear also fires for offscreen layout; only load when the tail approaches the viewport.
                if content.hasMoreFeed, let tail = content.feed.last, let frame = frames[tail.id],
                    frame.maxY > 0, frame.maxY <= viewportHeight + 120
                {
                    actions.feedEnd?()
                }
            }
            .overlay {
                if content.isLoading {
                    ZStack {
                        typography.theme.background.opacity(0.55)
                        ProgressView("加载中…").tint(typography.theme.textColor)
                    }
                }
            }
            .onChange(of: content.highlightedParagraph) { index in
                guard content.isTTSActive, let index, index >= 0 else { return }
                withAnimation(.easeInOut(duration: 0.25)) {
                    if let entry = content.feed.first(where: { $0.id.index == content.chapterIndex }) {
                        proxy.scrollTo(ReaderFeedParagraphID(chapter: entry.id, index: index), anchor: .top)
                    } else {
                        proxy.scrollTo(index, anchor: .center)
                    }
                }
            }
        }
        // Appending content preserves the viewport; an explicit generation change resets it.
        .id(content.generation)
    }

    private var showFeedLoading: Bool {
        content.hasMoreFeed
            && !(content.feed.isEmpty ? content.displayContent.isEmpty : content.feed.allSatisfy { $0.text.isEmpty })
    }

    private func scrollChapter(_ entry: ReaderChapterFeed.Entry) -> some View {
        let text = ChineseConverter.convert(entry.text, mode: content.chineseMode)
        let paragraphs = ReadAloudMapper.segments(for: text).paragraphs
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(paragraphs.indices, id: \.self) { index in
                scrollParagraph(paragraphs[index], index: index, isCurrent: entry.id.index == content.chapterIndex)
                    .id(ReaderFeedParagraphID(chapter: entry.id, index: index))
            }
        }
        .padding(.horizontal, typography.pageMargin)
        .padding(.vertical, 24)
        .background {
            GeometryReader { geometry in
                Color.clear.preference(
                    key: ReaderFeedFramesKey.self,
                    value: [entry.id: geometry.frame(in: .named("reader-feed-viewport"))]
                )
            }
        }
        .id(entry.id)
    }

    private func scrollParagraph(_ text: String, index: Int, isCurrent: Bool) -> some View {
        Text(text)
            .font(typography.font)
            .lineSpacing(typography.fontSize * (typography.lineHeight - 1))
            .foregroundColor(typography.theme.textColor)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.bottom, typography.paragraphSpacing)
            .background(isCurrent ? scrollHighlightColor(index) : Color.clear)
    }

    private func scrollHighlightColor(_ index: Int) -> Color {
        content.isTTSActive && content.highlightedParagraph == index
            ? Color.yellow.opacity(0.3)
            : Color.clear
    }
}
