import SwiftUI
import LegadoCore

/// 关于页（等价 Android AboutActivity）：版本信息 + 开源许可 + 检查更新
struct AboutView: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    @State private var updateInfo: UpdateInfo?
    @State private var toastMessage: String?

    private var latestTag: String {
        updateInfo?.tagName ?? ""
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
                        Text(String(format: NSLocalizedString("版本 %@", comment: ""), version))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
                Button {
                    Task { await checkUpdate() }
                } label: {
                    Text("检查更新")
                }
            }
            Section("说明") {
                Text("由 legado-E 改造的开源阅读器，支持书源搜索/发现、本地 TXT/EPUB、RSS、TTS 与 WebDAV 备份。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("更新日志") {
                DisclosureGroup("v1.0（2026-08）") {
                    Text(String(localized: """
                    · 阅读器：替换净化、正文支持长按复制（查词/朗读选中已暂停，后续版本恢复）、整本下载、页内进度、TTS 定时
                    · 书架：分组/排序/列表网格布局
                    · 书源：检测、批量管理、排序筛选、Cookie 登录、调试
                    · RSS：分类 Tab、布局切换、WebView 正文
                    · 数据：TXT/EPUB 导出、WebDAV 自动备份、书签导出
                    · 导入：深链全类型、剪贴板口令、二维码
                    · Widget 最近阅读、本地密码、主题强调色
                    """))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .font(.footnote)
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
        .listTransparentBackground()
        .navigationTitle("关于")
        .navigationBarTitleDisplayMode(.inline)
        .toast(toastMessage)
        .alert(String(format: String(localized: "发现新版本 %@"), latestTag),
               isPresented: Binding(
                   get: { updateInfo != nil },
                   set: { if !$0 { updateInfo = nil } }
               )) {
            Button(String(localized: "去更新")) {
                if let url = URL(string: updateInfo?.htmlUrl ?? "") {
                    UIApplication.shared.open(url)
                }
                updateInfo = nil
            }
            Button(String(localized: "忽略"), role: .cancel) {
                updateInfo = nil
            }
        } message: {
            Text(latestTag)
        }
    }

    /// 检查更新：请求 GitHub Releases/latest，有新版弹 Alert（去更新/忽略），无新版/失败 Toast。
    @MainActor
    private func checkUpdate() async {
        do {
            let latest = try await UpdateChecker(httpClient: AppContainer.shared.httpClient).latestRelease()
            if UpdateChecker.compareVersions(latest.tagName, version) == .orderedDescending {
                updateInfo = latest
            } else {
                toastMessage = String(localized: "已是最新版本")
            }
        } catch {
            toastMessage = String(localized: "检查更新失败")
        }
    }
}
