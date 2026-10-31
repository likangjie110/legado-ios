import LegadoCore
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

// MARK: - 配置中心（等价 Android ConfigActivity，精选常用项 + P2 主题/封面/Web）

/// 任务2：预置 App 图标选项。`storageValue` 与 Info.plist CFBundleAlternateIcons 键一致（"default" 表示主图标）。
private struct AppIconOption: Identifiable {
    let nameKey: String
    let imageName: String
    let storageValue: String
    var id: String { storageValue }

    static let all: [AppIconOption] = [
        .init(nameKey: "默认", imageName: "icon_default", storageValue: "default"),
        .init(nameKey: "红色", imageName: "icon1", storageValue: "icon1"),
        .init(nameKey: "绿色", imageName: "icon2", storageValue: "icon2"),
        .init(nameKey: "橙色", imageName: "icon3", storageValue: "icon3"),
        .init(nameKey: "深色", imageName: "icon4", storageValue: "icon4"),
    ]
}

/// 设置中心：主题（强调色）、封面、搜索、阅读默认、Web 端口、缓存
struct ConfigSettingsView: View {
    @AppStorage("accent_color") private var accentHex = ""
    /// 4.2：夜间独立强调色
    @AppStorage("accent_color_dark") private var darkAccentHex = ""
    /// 4.3：无封面时显示内置默认封面图
    @AppStorage("cover_use_default") private var coverUseDefault = true
    /// 4.3：仅 WiFi 加载封面
    @AppStorage("cover_wifi_only") private var coverWifiOnly = false
    /// 4.2：壁纸模糊强度
    @AppStorage("wallpaper_blur") private var wallpaperBlur = 6.0
    @AppStorage("cover_show_name") private var coverShowName = true
    @AppStorage("search_concurrency") private var searchConcurrency = 6
    @AppStorage("reader_font_size") private var fontSize = 18.0
    @AppStorage("reader_line_height") private var lineHeight = 1.6
    @AppStorage("web_port") private var webPort = 8080
    @AppStorage("cleanup_cache_on_launch") private var cleanupOnLaunch = false
    @AppStorage("http_user_agent") private var userAgent = ""
    @AppStorage("custom_hosts") private var customHosts = ""
    @AppStorage("auto_refresh_shelf") private var autoRefreshShelf = false
    @AppStorage("auto_refresh_interval") private var autoRefreshInterval = 30
    @AppStorage("pre_download_chapter_count") private var preDownloadCount = 1
    /// 导入 TXT 时拆分长章节的字数阈值（0 = 不拆分）
    @AppStorage("txt_split_long_chapters") private var splitLongChapters = 0
    @AppStorage("book_export_file_name") private var exportFileNameJS = ""
    /// S4 i18n：语言（system/zh/en），启动时经 LegadoAppDelegate 写 AppleLanguages，重启生效
    @AppStorage("app_language") private var appLanguage = "system"
    /// 任务2：多启动图标。"default" 表示主图标，其余为预置备选图标名（与 Info.plist CFBundleAlternateIcons 键一致）。
    @AppStorage("app_icon") private var appIcon = "default"
    @State private var showRestartAlert = false
    /// 任务2：图标切换失败提示（系统限制/模拟器不支持，try? 容错后经 toast 反馈）。
    @State private var iconToast: String?
    /// 4.2：相册选壁纸（PhotosPicker，系统框架，无需相册读权限）
    @State private var showWallpaperPicker = false
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var wallpaperImage: UIImage?

    var body: some View {
        Form {
            Section {
                Text("日间").font(.subheadline).foregroundStyle(.secondary)
                accentGrid(selectedHex: $accentHex)
                Text("夜间").font(.subheadline).foregroundStyle(.secondary)
                accentGrid(selectedHex: $darkAccentHex)
            } header: {
                Text("主题")
            } footer: {
                Text("日/夜各设一套强调色，跟随系统深浅自动切换（书架/按钮/高亮等）。")
            }
            Section {
                Button {
                    showWallpaperPicker = true
                } label: {
                    Label("选择壁纸", systemImage: "photo")
                }
                if wallpaperImage != nil {
                    Button("清除壁纸", role: .destructive) {
                        WallpaperStore.shared.clear()
                        wallpaperImage = nil
                    }
                    VStack(alignment: .leading) {
                        HStack {
                            Text("模糊强度")
                            Spacer()
                            Text("\(Int(wallpaperBlur))").foregroundStyle(.secondary)
                        }
                        Slider(value: $wallpaperBlur, in: 0...30, step: 2)
                    }
                }
            } header: {
                Text("壁纸")
            } footer: {
                Text("从相册选择图片作为 App 全局背景（书架/设置等基础页面），可调模糊强度。")
            }
            Section {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 10) {
                    ForEach(AppIconOption.all) { option in
                        Button {
                            appIcon = option.storageValue
                        } label: {
                            VStack(spacing: 4) {
                                Image(uiImage: UIImage(named: option.imageName) ?? UIImage())
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 48, height: 48)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10)
                                            .stroke(
                                                appIcon == option.storageValue ? Color.primary : Color.gray.opacity(0.3),
                                                lineWidth: appIcon == option.storageValue ? 2.5 : 1)
                                    )
                                Text(LocalizedStringKey(option.nameKey))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            } header: {
                Text("App 图标")
            } footer: {
                Text("选择后立即切换启动图标；恢复默认可随时换回。")
            }
            Section {
                Picker("界面语言", selection: $appLanguage) {
                    Text("跟随系统").tag("system")
                    Text("中文").tag("zh")
                    Text("English").tag("en")
                }
                .pickerStyle(.menu)
            } header: {
                Text("语言")
            } footer: {
                Text("切换后重启 App 生效。")
            }
            Section {
                Toggle("封面占位显示书名", isOn: $coverShowName)
                Toggle("无封面时显示默认封面图", isOn: $coverUseDefault)
                Toggle("仅 WiFi 加载封面", isOn: $coverWifiOnly)
            } header: {
                Text("封面")
            } footer: {
                Text("封面规则（按书源规则生成封面）将在 v2 提供；书源详情封面已可用。")
            }
            Section("搜索") {
                Stepper(value: $searchConcurrency, in: 1...12) {
                    HStack {
                        Text("搜索线程数")
                        Spacer()
                        Text("\(searchConcurrency)").foregroundStyle(.secondary)
                    }
                }
            }
            Section("阅读器默认") {
                Stepper(value: $fontSize, in: 12...30, step: 1) {
                    HStack {
                        Text("默认字号")
                        Spacer()
                        Text("\(Int(fontSize))").foregroundStyle(.secondary)
                    }
                }
                Stepper(value: $lineHeight, in: 1.2...2.2, step: 0.1) {
                    HStack {
                        Text("默认行距")
                        Spacer()
                        Text(String(format: "%.1f", lineHeight)).foregroundStyle(.secondary)
                    }
                }
                Stepper(value: $preDownloadCount, in: 0...10, step: 1) {
                    HStack {
                        Text("预下载章数")
                        Spacer()
                        Text("\(preDownloadCount)").foregroundStyle(.secondary)
                    }
                }
                Picker("长章节拆分", selection: $splitLongChapters) {
                    Text("不拆分").tag(0)
                    Text("每 3000 字").tag(3000)
                    Text("每 5000 字").tag(5000)
                    Text("每 10000 字").tag(10000)
                }
                Text("仅对之后导入的本地 TXT 生效；已导入书籍不重新拆分。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Section {
                Stepper(value: $webPort, in: 1024...65530) {
                    HStack {
                        Text("Web 服务端口")
                        Spacer()
                        Text("\(webPort)").foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Web 服务")
            } footer: {
                Text("重启 Web 服务后生效（当前默认 8080）。")
            }
            Section("缓存") {
                Toggle("启动时清理过期缓存", isOn: $cleanupOnLaunch)
            }
            Section {
                Toggle("自动刷新书架目录", isOn: $autoRefreshShelf)
                Stepper(value: $autoRefreshInterval, in: 5...1440, step: 5) {
                    HStack {
                        Text("刷新间隔（分钟）")
                        Spacer()
                        Text("\(autoRefreshInterval)").foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("书架")
            } footer: {
                Text("开启后按间隔后台更新网络书目录；低于 5 分钟按 5 分钟算。")
            }
            Section {
                TextField("User-Agent（留空用默认）", text: $userAgent, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("自定义 Hosts（ip 域名，每行一条）", text: $customHosts, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: customHosts) { newValue in
                        HttpClient.setCustomHosts(CustomHosts(newValue))
                    }
            } header: {
                Text("网络")
            } footer: {
                Text("所有书源/详情/正文请求缺省携带该 UA；书源自带头时以源内为准。自定义 Hosts 命中 `ip 域名` 的 HTTP 请求会把主机改为该 IP 并带上原 Host 头（用于内网打通）。")
            }
            Section {
                TextField("导出文件名 JS（留空用默认：书名）", text: $exportFileNameJS, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("导出")
            } footer: {
                Text("配置 `bookExportFileName` 表达式（bindings：name/author/epubIndex）生成导出文件名；留空用默认：书名。")
            }
            Section {
                Text("设置自动保存（UserDefaults）。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .listTransparentBackground()
        .navigationTitle("配置中心")
        .navigationBarTitleDisplayMode(.inline)
        .photosPicker(isPresented: $showWallpaperPicker, selection: $pickedPhoto, matching: .images)
        .task {
            wallpaperImage = WallpaperStore.shared.image
        }
        .onChange(of: pickedPhoto) { newItem in
            Task { await loadWallpaper(from: newItem) }
        }
        .onChange(of: appLanguage) { newValue in
            // S4 i18n：立即写入 AppleLanguages，下次启动即按新语言；无需两次重启
            LegadoAppDelegate.applyAppLanguage(newValue)
            showRestartAlert = true
        }
        .alert("重启 App 生效", isPresented: $showRestartAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text("语言切换需重启 App 后生效。")
        }
        .onChange(of: appIcon) { newValue in
            // 任务2：切换启动图标。"default" → nil（恢复主图标）；其余为 CFBundleAlternateIcons 键。
            // 模拟器/CI 可能不支持真换图标，setAlternateIconName 用 completionHandler 容错，失败时 toast。
            let name = newValue == "default" ? nil : newValue
            UIApplication.shared.setAlternateIconName(name) { error in
                if error != nil {
                    DispatchQueue.main.async { iconToast = String(localized: "图标切换失败") }
                }
            }
        }
        .toast(iconToast)
    }

    /// 强调色色块网格（4.2 日/夜共用）。`selectedHex` 为绑定，写入对应存储 key。
    private func accentGrid(selectedHex: Binding<String>) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 10)], spacing: 10) {
            ForEach(AppTheme.presets) { preset in
                Button {
                    selectedHex.wrappedValue = preset.hex
                } label: {
                    VStack(spacing: 4) {
                        Circle()
                            .fill(AppTheme.color(hex: preset.hex))
                            .frame(width: 34, height: 34)
                            .overlay(
                                Circle().stroke(
                                    selectedHex.wrappedValue == preset.hex ? Color.primary : Color.gray.opacity(0.3),
                                    lineWidth: selectedHex.wrappedValue == preset.hex ? 2.5 : 1)
                            )
                        Text(LocalizedStringKey(preset.name))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }

    /// 从相册选中项加载图片并保存为壁纸（4.2）。
    private func loadWallpaper(from item: PhotosPickerItem?) async {
        guard let item else { return }
        guard let data = try? await item.loadTransferable(type: Data.self),
            let image = UIImage(data: data)
        else { return }
        if WallpaperStore.shared.save(image: image) {
            wallpaperImage = image
        }
    }
}
