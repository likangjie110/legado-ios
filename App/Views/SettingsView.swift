import SwiftUI

/// “我的”占位页（P4+ 接入书源管理、TTS、备份等设置项）。
struct SettingsView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("数据") {
                    NavigationLink {
                        SourceManagementView()
                    } label: {
                        Label("书源管理", systemImage: "list.bullet.rectangle")
                    }
                    Label("TTS 设置（P4）", systemImage: "speaker.wave.2")
                    Label("备份与恢复（P5）", systemImage: "arrow.triangle.2.circlepath")
                }
                Section("关于") {
                    Label("Legado for iOS", systemImage: "book")
                    Text("由 legado-E 改造 · GPL-3.0")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("我的")
        }
    }
}
