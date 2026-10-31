import LegadoCore
import SwiftUI

/// 目录弹层：章节/书签双 Tab + 搜索过滤 + 反转目录
struct ReaderTOCView: View {
    let chapters: [Chapter]
    let currentIndex: Int
    let bookmarks: [Bookmark]
    let onSelect: (Int) -> Void
    var onSelectBookmark: ((Bookmark) -> Void)?
    /// 书签编辑/删除回写（容器持久化）
    var onSaveBookmark: ((Bookmark) -> Void)?
    var onDeleteBookmark: ((Int64) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var scrollTarget: Int?
    @State private var keyword = ""
    @State private var tab = 0  // 0 章节 / 1 书签
    @State private var reversed = false
    /// 书签列表内部快照（编辑/删除后更新）
    @State private var bookmarkState: [Bookmark] = []
    /// 正在编辑的书签
    @State private var editingBookmark: Bookmark?

    private var chapterItems: [(index: Int, chapter: Chapter)] {
        let filtered = ChapterListFilter.filter(chapters, keyword: keyword)
        return reversed ? ChapterListFilter.reversed(filtered) : filtered
    }

    private var bookmarkItems: [Bookmark] {
        ChapterListFilter.filterBookmarks(bookmarkState, keyword: keyword)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("目录", selection: $tab) {
                    Text("章节（\(chapters.count)）").tag(0)
                    Text("书签（\(bookmarkState.count)）").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                if tab == 0 {
                    chapterList
                } else {
                    bookmarkList
                }
            }
            .navigationTitle("目录")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $keyword, prompt: tab == 0 ? String(localized: "搜索章节") : String(localized: "搜索书签"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if tab == 0 {
                        Button {
                            reversed.toggle()
                        } label: {
                            Image(systemName: reversed ? "arrow.up.arrow.down.circle.fill" : "arrow.up.arrow.down.circle")
                        }
                        .accessibilityLabel(reversed ? String(localized: "恢复正序") : String(localized: "反转目录"))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if tab == 0 {
                        Button("定位") { scrollTarget = currentIndex }
                            .accessibilityLabel("定位当前章")
                    }
                }
            }
            .sheet(item: $editingBookmark) { bm in
                ReaderBookmarkEditView(bookmark: bm) { updated in
                    onSaveBookmark?(updated)
                    if let idx = bookmarkState.firstIndex(where: { $0.time == updated.time }) {
                        bookmarkState[idx] = updated
                    }
                } onDelete: {
                    onDeleteBookmark?(bm.time)
                    bookmarkState.removeAll { $0.time == bm.time }
                }
            }
            .onAppear {
                bookmarkState = bookmarks
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var chapterList: some View {
        ScrollViewReader { proxy in
            List {
                if chapterItems.isEmpty {
                    Text(keyword.isEmpty ? String(localized: "暂无章节") : String(localized: "无匹配章节"))
                        .foregroundStyle(.secondary)
                        .font(.footnote)
                } else {
                    ForEach(chapterItems, id: \.index) { item in
                        Button {
                            onSelect(item.index)
                            dismiss()
                        } label: {
                            HStack {
                                Text(item.chapter.title)
                                    .foregroundStyle(item.index == currentIndex ? Color.accentColor : .primary)
                                    .multilineTextAlignment(.leading)
                                Spacer()
                                if item.index == currentIndex {
                                    Image(systemName: "bookmark.fill")
                                        .foregroundStyle(Color.accentColor)
                                        .font(.caption)
                                }
                            }
                        }
                        .id(item.index)
                    }
                }
            }
            .onAppear { scrollTarget = currentIndex }
            .onChange(of: scrollTarget) { target in
                if let target {
                    withAnimation { proxy.scrollTo(target, anchor: .center) }
                }
            }
        }
    }

    private var bookmarkList: some View {
        List {
            if bookmarkItems.isEmpty {
                Text(keyword.isEmpty ? String(localized: "暂无书签，可在阅读时添加") : String(localized: "无匹配书签"))
                    .foregroundStyle(.secondary)
                    .font(.footnote)
            } else {
                ForEach(bookmarkItems, id: \.time) { bm in
                    Button {
                        onSelectBookmark?(bm)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(bm.chapterName.isEmpty ? String(localized: "第 \(bm.chapterIndex + 1) 章") : bm.chapterName)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.primary)
                            if !bm.content.isEmpty {
                                Text(bm.content)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contextMenu {
                        Button {
                            editingBookmark = bm
                        } label: {
                            Label("编辑书签", systemImage: "pencil")
                        }
                        Button("删除", role: .destructive) {
                            onDeleteBookmark?(bm.time)
                            bookmarkState.removeAll { $0.time == bm.time }
                        }
                    }
                }
            }
        }
    }
}

/// 书签编辑对话框（对齐 Android BookmarkDialog：改章节名/摘要）
struct ReaderBookmarkEditView: View {
    @Environment(\.dismiss) private var dismiss
    let bookmark: Bookmark
    var onSave: (Bookmark) -> Void
    var onDelete: () -> Void
    let allowDelete: Bool

    @State private var chapterName: String
    @State private var content: String
    @State private var bookText: String

    init(bookmark: Bookmark, allowDelete: Bool = true, onSave: @escaping (Bookmark) -> Void, onDelete: @escaping () -> Void) {
        self.bookmark = bookmark
        self.onSave = onSave
        self.onDelete = onDelete
        self.allowDelete = allowDelete
        _chapterName = State(initialValue: bookmark.chapterName)
        _content = State(initialValue: bookmark.content)
        _bookText = State(initialValue: bookmark.bookText)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("章节名") {
                    TextField("章节名", text: $chapterName)
                }
                Section("书签原文") {
                    TextEditor(text: $bookText)
                        .frame(minHeight: 90)
                }
                Section("摘要") {
                    TextEditor(text: $content)
                        .frame(minHeight: 60)
                }
            }
            .navigationTitle("编辑书签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .destructiveAction) {
                    if allowDelete {
                        Button("删除", role: .destructive) {
                            onDelete()
                            dismiss()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        var updated = bookmark
                        updated.chapterName = chapterName
                        updated.content = content
                        updated.bookText = bookText
                        onSave(updated)
                        dismiss()
                    }
                }
            }
        }
    }
}
