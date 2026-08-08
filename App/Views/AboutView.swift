import SwiftUI

/// 关于页（等价 Android AboutActivity）：版本信息 + 开源许可
struct AboutView: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: "book.closed.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Legado for iOS")
                            .font(.title3)
                            .bold()
                        Text("版本 \(version)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
            }
            Section("说明") {
                Text("由 legado-E 改造的开源阅读器，支持书源搜索/发现、本地 TXT/EPUB、RSS、TTS 与 WebDAV 备份。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("开源许可") {
                Text("本项目基于 GPL-3.0 许可发布。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("书源规则与内容由用户自行导入，App 不提供任何内容。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("关于")
        .navigationBarTitleDisplayMode(.inline)
    }
}
