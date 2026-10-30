import SwiftUI
import LegadoCore

/// 词典查询结果（重新实现被撤回的 DictLookupView，v1 纯文本按规则分节展示）。
/// 复用 Core `DictQuery.query`；无启用规则时提示用户到「词典规则」配置/导入。
struct DictLookupView: View {
    @EnvironmentObject private var container: AppContainer
    let word: String
    @State private var results: [DictQueryResult]?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let results {
                    if results.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "character.book.closed")
                                .font(.largeTitle)
                                .foregroundStyle(.secondary)
                            Text(String(localized: "未配置词典规则"))
                                .font(.headline)
                            Text(String(localized: "请到「我的 → 词典规则」添加或导入默认词典。"))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(32)
                    } else {
                        List {
                            ForEach(results) { r in
                                Section {
                                    if let err = r.error, !err.isEmpty {
                                        Text(String(localized: "查询失败：\(err)"))
                                            .font(.footnote)
                                            .foregroundStyle(.red)
                                    } else if r.content.isEmpty {
                                        Text(String(localized: "（无结果）"))
                                            .font(.footnote)
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text(r.content)
                                            .font(.body)
                                    }
                                } header: {
                                    Text(r.ruleName)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } else {
                    ProgressView(String(localized: "正在查询 \(word)…"))
                }
            }
            .navigationTitle("查词")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .task {
            let rules = (try? container.system.enabledDictRules()) ?? []
            if rules.isEmpty {
                results = []
            } else {
                results = await DictQuery.query(
                    word: word,
                    rules: rules,
                    client: container.httpClient,
                    webJsExecutor: container.webBookContext().webJsExecutor
                )
            }
        }
    }
}
