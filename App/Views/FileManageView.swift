import LegadoCore
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

// MARK: - 文件管理（等价 Android FileManageActivity，Documents 浏览）

/// 文件管理：浏览 Documents、打开/分享/删除、导入
struct FileManageView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var files: [URL] = []
    @State private var showImporter = false
    @State private var message: String?

    private var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    }

    var body: some View {
        List {
            Section("Documents（\(files.count)）") {
                ForEach(files, id: \.path) { url in
                    ShareLink(item: url) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(url.lastPathComponent).font(.body).lineLimit(1)
                            Text(sizeText(url)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { offsets in
                    for i in offsets {
                        try? FileManager.default.removeItem(at: files[i])
                    }
                    reload()
                }
            }
            if let message {
                Section { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .listTransparentBackground()
        .navigationTitle("文件管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showImporter = true
                } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                .accessibilityLabel("导入文件")
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                var count = 0
                for url in urls {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) {
                        let dest = documents.appendingPathComponent(url.lastPathComponent)
                        if (try? data.write(to: dest)) != nil { count += 1 }
                    }
                }
                message = String(localized: "已导入 \(count) 个文件")
                reload()
            }
        }
        .onAppear(perform: reload)
    }

    private func reload() {
        files = (try? FileManager.default.contentsOfDirectory(at: documents, includingPropertiesForKeys: [.fileSizeKey])) ?? []
    }

    private func sizeText(_ url: URL) -> String {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if size > 1024 * 1024 { return String(format: "%.1f MB", Double(size) / 1024 / 1024) }
        return "\(size / 1024) KB"
    }
}
