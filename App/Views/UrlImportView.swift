import SwiftUI
import LegadoCore

/// 书架「网址导入」：粘贴书籍详情 URL，按 bookUrlPattern 匹配书源后拉详情/目录入库。
struct UrlImportView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.dismiss) private var dismiss

    @State private var urlText = ""
    @State private var loading = false
    @State private var message: String?
    @State private var isError = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://…/book/…", text: $urlText, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .lineLimit(2...4)
                        .accessibilityLabel("书籍网址")
                } header: {
                    Text("书籍详情页网址")
                } footer: {
                    Text("需书源已配置 bookUrlPattern 且与网址匹配。成功后自动加入书架并拉取目录。")
                }

                if let message {
                    Section {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(isError ? .red : .secondary)
                    }
                }

                Section {
                    Button {
                        Task { await importURL() }
                    } label: {
                        if loading {
                            HStack {
                                ProgressView()
                                Text("导入中…")
                            }
                        } else {
                            Label("导入并加入书架", systemImage: "plus.circle")
                        }
                    }
                    .disabled(loading || urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .listTransparentBackground()
            .navigationTitle("网址导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func importURL() async {
        loading = true
        message = nil
        isError = false
        defer { loading = false }
        let sources = (try? container.sources.allEnabledSources()) ?? []
        do {
            let result = try await BookshelfUrlImporter.importBook(
                url: urlText,
                sources: sources,
                context: container.webBookContext()
            )
            try container.books.saveBook(result.book)
            if !result.chapters.isEmpty {
                try container.books.saveChapters(result.chapters)
            }
            message = String(localized: "已加入《\(result.book.name)》（\(result.sourceName)，\(result.chapters.count) 章）")
            isError = false
            Haptics.success()
        } catch {
            message = error.localizedDescription
            isError = true
        }
    }
}
