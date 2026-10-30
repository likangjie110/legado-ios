import SwiftUI

/// “我的”：书源管理 / RSS / 数据管理 / Web 服务 / 备份 / TTS / WebDAV / 媒体
///
/// S4 i18n 迁移模式（本文件为首批示范）：
/// - key = 中文原文：`Text("书源管理")` / `Label("书源管理", ...)` 的 key 即中文原文，
///   SwiftUI 的 `Text`/`Label`/`Section`/`navigationTitle` 默认走本地化（`LocalizedStringKey`）。
/// - zh-Hans.lproj/Localizable.strings：value = 中文原文（zh 下 UI 不变，XCUITest 中文 label 仍命中）。
/// - en.lproj/Localizable.strings：value = English。
/// - key 未命中时回退 key 本身（中文原文），未迁移文件不受影响。
/// 其余视图（MyDataViews/ToolViews/Phase3Views/...）按此模式在 S4-2..N 逐文件迁移。
struct SettingsView: View {
    @EnvironmentObject private var container: AppContainer
    var body: some View {
        NavigationStack {
            List {
                Section("订阅") {
                    NavigationLink {
                        RssSourcesView()
                    } label: {
                        Label("RSS 订阅", systemImage: "dot.radiowaves.left.and.right")
                    }
                    NavigationLink {
                        RssFavoritesView()
                    } label: {
                        Label("RSS 收藏", systemImage: "star")
                    }
                }
                Section("数据") {
                    NavigationLink {
                        SourceManagementView()
                    } label: {
                        Label("书源管理", systemImage: "list.bullet.rectangle")
                    }
                    NavigationLink {
                        ReplaceRulesView()
                    } label: {
                        Label("替换规则", systemImage: "arrow.left.arrow.right")
                    }
                    NavigationLink {
                        BookmarksView()
                    } label: {
                        Label("全部书签", systemImage: "bookmark")
                    }
                    NavigationLink {
                        CacheSettingsView()
                    } label: {
                        Label("缓存管理", systemImage: "internaldrive")
                    }
                    NavigationLink {
                        ReadRecordView()
                    } label: {
                        Label("阅读记录", systemImage: "clock")
                    }
                    NavigationLink {
                        TxtTocRulesView()
                    } label: {
                        Label("TXT 目录规则", systemImage: "text.paragraph")
                    }
                    NavigationLink {
                        DictRulesView()
                    } label: {
                        Label("词典规则", systemImage: "character.book.closed")
                    }
                    NavigationLink {
                        RuleSubsView()
                    } label: {
                        Label("规则订阅", systemImage: "arrow.down.circle")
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
                        WebServerView(container: container)
                    } label: {
                        Label("局域网 Web 服务", systemImage: "network")
                    }
                    NavigationLink {
                        TtsSettingsView()
                    } label: {
                        Label("TTS 设置", systemImage: "speaker.wave.2")
                    }
                    NavigationLink {
                        AudioBookView()
                    } label: {
                        Label("音频播放", systemImage: "headphones")
                    }
                    NavigationLink {
                        WebBrowserView()
                    } label: {
                        Label("内置浏览器", systemImage: "safari")
                    }
                    NavigationLink {
                        ConfigSettingsView()
                    } label: {
                        Label("配置中心", systemImage: "gearshape.2")
                    }
                    NavigationLink {
                        LocalPasswordView()
                    } label: {
                        Label("本地密码", systemImage: "lock")
                    }
                    NavigationLink {
                        FileManageView()
                    } label: {
                        Label("文件管理", systemImage: "folder")
                    }
                }
                Section("关于") {
                    NavigationLink {
                        AboutView()
                    } label: {
                        Label("关于 Legado", systemImage: "info.circle")
                    }
                    Text("由 legado-E 改造 · GPL-3.0")
                        .foregroundStyle(.secondary)
                }
            }
            .listTransparentBackground()
            .navigationTitle("我的")
        }
    }
}
