import LegadoCore
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

// MARK: - 书源调试器（等价 Android BookSourceDebugActivity）

/// 书源规则调试：输入内容与规则，逐步执行查看结果
struct BookSourceDebugView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var sources: [BookSource] = []
    @State private var selectedURL: String?
    @State private var content = ""
    @State private var rule = ""
    @State private var result = ""
    @State private var running = false

    var body: some View {
        Form {
            Section("书源") {
                Picker("选择书源", selection: $selectedURL) {
                    ForEach(sources, id: \.bookSourceUrl) { source in
                        Text(source.bookSourceName).tag(Optional(source.bookSourceUrl))
                    }
                }
            }
            Section("输入") {
                TextEditor(text: $content)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 100)
                TextField("规则（如 $.title 或 @js:...）", text: $rule)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Section("执行") {
                Button {
                    run()
                } label: {
                    HStack {
                        Text("执行规则")
                        if running {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(running || rule.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Section("结果") {
                Text(result.isEmpty ? String(localized: "（空）") : result)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .listTransparentBackground()
        .navigationTitle("书源调试")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            sources = (try? container.sources.allSources()) ?? []
            selectedURL = sources.first?.bookSourceUrl
        }
    }

    private func run() {
        guard let url = selectedURL, let source = sources.first(where: { $0.bookSourceUrl == url }) else { return }
        running = true
        result = ""
        Task {
            let bridge = SourceBridgeRegistry.bridge(for: source.bookSourceUrl, client: container.httpClient)
            let engine = LegadoScriptEngine(bridge: bridge)
            let analyzeRule = AnalyzeRule(variables: [:], source: bridge, engine: engine)
            analyzeRule.setContent(content.isEmpty ? String(localized: "测试内容") : content, baseUrl: source.bookSourceUrl)
            let value = analyzeRule.getString(rule)
            await MainActor.run {
                result = value
                running = false
            }
        }
    }
}
