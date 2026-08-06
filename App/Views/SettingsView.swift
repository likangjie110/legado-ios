import SwiftUI

/// “我的”：书源管理 / Web 服务 / 备份 / TTS / WebDAV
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
                    NavigationLink {
                        BackupRestoreView()
                    } label: {
                        Label("备份与恢复", systemImage: "arrow.triangle.2.circlepath")
                    }
                    NavigationLink {
                        WebDavSettingsView()
                    } label: {
                        Label("WebDAV 同步", systemImage: "externaldrive")
                    }
                }
                Section("服务") {
                    NavigationLink {
                        WebServerView()
                    } label: {
                        Label("局域网 Web 服务", systemImage: "network")
                    }
                    NavigationLink {
                        TtsSettingsView()
                    } label: {
                        Label("TTS 设置", systemImage: "speaker.wave.2")
                    }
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
