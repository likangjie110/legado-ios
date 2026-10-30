import SwiftUI
import UniformTypeIdentifiers
import LegadoCore

/// 局域网 Web 服务（浏览器访问 Vue3 书架界面）
struct WebServerView: View {
    @EnvironmentObject private var container: AppContainer
    @StateObject private var controller: WebServerController

    init(container: AppContainer) {
        _controller = StateObject(wrappedValue: WebServerController(container: container))
    }

    var body: some View {
        List {
            Section {
                Toggle("启用 Web 服务", isOn: Binding(
                    get: { controller.isRunning },
                    set: { on in
                        if on { controller.start() } else { controller.stop() }
                    }
                ))
                if controller.isRunning {
                    LabeledContent("访问地址") {
                        Text(controller.urlString)
                            .font(.caption)
                            .textSelection(.enabled)
                    }
                    Button("复制地址") {
                        UIPasteboard.general.string = controller.urlString
                    }
                    LabeledContent("访问令牌") {
                        Text(controller.authToken)
                            .font(Font.system(size: 12).monospaced())
                            .textSelection(.enabled)
                    }
                    Button("复制令牌") {
                        UIPasteboard.general.string = controller.authToken
                    }
                }
                if let errorMessage = controller.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            } footer: {
                Text("手机与电脑在同一局域网时，浏览器打开上述地址可访问 Web 书架（Vue3 前端）与书源编辑器。首次访问需在页面输入访问令牌（API 与 WebSocket 均要求令牌，浏览器 WS 握手还会校验 Origin）。")
            }
        }
        .listTransparentBackground()
        .navigationTitle("局域网 Web 服务")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            controller.stop()
        }
    }
}

/// 备份与恢复（JSON 备份 + Android zip 兼容导入）
struct BackupRestoreView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var showImporter = false
    @State private var message: String?
    @State private var password = ""
    @State private var restoreIgnore: Set<BackupManager.RestoreCategory> = []

    var body: some View {
        List {
            Section("导出") {
                Button("导出备份（JSON）") { export() }
            }
            Section {
                Button("导入备份（JSON / Android zip）") { showImporter = true }
                if password.isEmpty == false {
                    SecureField("Android 备份密码（如加密）", text: $password)
                }
                DisclosureGroup("Android 备份密码") {
                    TextField("留空表示未加密", text: $password)
                        .textInputAutocapitalization(.never)
                }
            } header: {
                Text("导入")
            } footer: {
                Text("支持导入 legado-E 导出的 .zip 备份（含 AES 加密文件）。")
            }
            Section {
                Toggle("书", isOn: Binding(
                    get: { restoreIgnore.contains(.books) },
                    set: { toggleIgnore(.books, on: $0) }
                ))
                Toggle("章节", isOn: Binding(
                    get: { restoreIgnore.contains(.chapters) },
                    set: { toggleIgnore(.chapters, on: $0) }
                ))
                Toggle("书源", isOn: Binding(
                    get: { restoreIgnore.contains(.bookSources) },
                    set: { toggleIgnore(.bookSources, on: $0) }
                ))
                Toggle("分组", isOn: Binding(
                    get: { restoreIgnore.contains(.bookGroups) },
                    set: { toggleIgnore(.bookGroups, on: $0) }
                ))
            } header: {
                Text("恢复忽略清单")
            } footer: {
                Text("勾选的类别在导入 JSON 备份时将被跳过（不影响 Android zip 导入）。")
            }
            if let message {
                Section {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .listTransparentBackground()
        .navigationTitle("备份与恢复")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json, .zip, .data, .plainText],
            allowsMultipleSelection: false
        ) { result in
            importFile(result)
        }
    }

    private func export() {
        do {
            let data = try BackupManager.export(database: container.database)
            let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            let url = dir.appendingPathComponent("legado-backup-\(Int(Date().timeIntervalSince1970)).json")
            try data.write(to: url)
            message = String(localized: "已导出到 Documents/\(url.lastPathComponent)")
        } catch {
            message = String(localized: "导出失败: \(error.localizedDescription)")
        }
    }

    private func importFile(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else {
                message = String(localized: "读取文件失败")
                return
            }
            do {
                if url.pathExtension.lowercased() == "zip" {
                    let r = try AndroidBackupImporter.importZip(data: data, password: password, database: container.database)
                    message = String(localized: "已导入 Android 备份：书籍 \(r.books) · 书源 \(r.bookSources) · 分组 \(r.bookGroups)")
                } else {
                    let count = try BackupManager.importBackup(data: data, database: container.database, ignore: restoreIgnore)
                    message = String(localized: "已恢复 \(count) 本书")
                }
            } catch {
                message = String(localized: "导入失败: \(error.localizedDescription)")
            }
        case .failure(let error):
            message = error.localizedDescription
        }
    }

    private func toggleIgnore(_ category: BackupManager.RestoreCategory, on: Bool) {
        if on {
            restoreIgnore.insert(category)
        } else {
            restoreIgnore.remove(category)
        }
    }
}

/// TTS 设置（语速/音调/HTTP 引擎）
struct TtsSettingsView: View {
    @EnvironmentObject private var container: AppContainer
    @State private var httpTTSList: [HttpTTS] = []

    var body: some View {
        List {
            Section("语速 \(String(format: "%.1f", container.tts.rate))") {
                Slider(value: Binding(
                    get: { container.tts.rate },
                    set: { v in
                        container.tts.rate = v
                        UserDefaults.standard.set(v, forKey: "tts_rate")
                    }
                ), in: 0.2...0.8)
            }
            Section("音调 \(String(format: "%.1f", container.tts.pitch))") {
                Slider(value: Binding(
                    get: { container.tts.pitch },
                    set: { v in
                        container.tts.pitch = v
                        UserDefaults.standard.set(v, forKey: "tts_pitch")
                    }
                ), in: 0.5...1.5)
            }
            Section("TTS 引擎") {
                Button("系统朗读（AVSpeechSynthesizer）") {
                    container.tts.setEngine(AVSpeechTtsEngine())
                }
                ForEach(httpTTSList, id: \.id) { tts in
                    Button("HTTP TTS：\(tts.name)") {
                        container.tts.setEngine(HttpTtsEngine(httpTts: tts, client: container.httpClient))
                    }
                }
            }
            Section {
                if let remain = container.tts.timerRemaining {
                    LabeledContent("剩余时间") {
                        Text("\(remain / 60) 分 \(remain % 60) 秒")
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 8) {
                    ForEach([10, 15, 30, 60, 90, 180], id: \.self) { minutes in
                        Button("\(minutes)") {
                            container.tts.startTimer(minutes: minutes)
                        }
                        .buttonStyle(.bordered)
                        .font(.caption)
                    }
                }
                Button("关闭定时", role: .destructive) {
                    container.tts.cancelTimer()
                }
                .disabled(container.tts.timerRemaining == nil)
            } header: {
                Text("定时停止")
            } footer: {
                Text("定时到点后自动停止朗读（分钟）。")
            }
        }
        .listTransparentBackground()
        .navigationTitle("TTS 设置")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            httpTTSList = (try? container.system.allTTS()) ?? []
        }
    }
}

/// WebDAV 配置与备份同步（P2：含自动备份配置）
struct WebDavSettingsView: View {
    @EnvironmentObject private var container: AppContainer
    @AppStorage("webdav_url") private var baseURL = ""
    @AppStorage("webdav_user") private var username = ""
    @AppStorage("webdav_pass") private var password = ""
    /// 显式允许明文 HTTP（默认关闭：Basic 凭证不应明文传输）
    @AppStorage("webdav_allow_insecure") private var allowInsecure = false
    @State private var message: String?
    @State private var autoBackup = WebDavBackupConfig()
    @AppStorage("webdav_keep_latest") private var keepLatestOnly = false
    @State private var existingKeep = 5

    private var client: WebDavClient? {
        guard !baseURL.isEmpty else { return nil }
        // 独立标准 TLS 客户端；http 地址仅在用户显式开启时可用
        return WebDavClient(
            config: WebDavConfig(
                baseURL: baseURL, username: username, password: password,
                allowInsecureHTTP: allowInsecure))
    }

    private var scheduler: WebDavBackupScheduler {
        WebDavBackupScheduler()
    }

    var body: some View {
        List {
            Section {
                TextField("WebDAV 地址（https://…）", text: $baseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("用户名", text: $username)
                    .textInputAutocapitalization(.never)
                SecureField("密码", text: $password)
                Toggle("允许 HTTP 明文连接", isOn: $allowInsecure)
            } header: {
                Text("服务器")
            } footer: {
                Text("备份与同步携带 Basic 凭证，默认仅允许 https 并执行标准证书校验；开启明文连接会使密码可被网络监听。")
            }
            Section("操作") {
                Button("测试连接") { test() }
                Button("上传备份") { upload() }
                Button("同步阅读进度") { syncProgress() }
            }
            Section {
                Toggle("自动备份", isOn: $autoBackup.enabled)
                Stepper(value: $autoBackup.intervalHours, in: 1...168) {
                    Text("间隔 \(autoBackup.intervalHours) 小时")
                }
                Stepper(value: $autoBackup.keepLatest, in: 1...50) {
                    Text("保留最近 \(autoBackup.keepLatest) 份")
                }
                .disabled(keepLatestOnly)
                Toggle("仅保留最新备份", isOn: $keepLatestOnly)
            } header: {
                Text("自动备份")
            } footer: {
                Text("到点自动导出 JSON 到 /legado-backup/，并按保留份数清理旧备份（配置随保存生效）。")
            }
            if let message {
                Section {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .listTransparentBackground()
        .navigationTitle("WebDAV")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            autoBackup = scheduler.config
            if keepLatestOnly {
                existingKeep = max(autoBackup.keepLatest, 5)
                autoBackup.keepLatest = 1
            }
        }
        .onChange(of: autoBackup) { config in
            scheduler.config = config
        }
        .onChange(of: keepLatestOnly) { only in
            if only {
                existingKeep = autoBackup.keepLatest
                autoBackup.keepLatest = 1
            } else {
                autoBackup.keepLatest = existingKeep
            }
        }
    }

    private func test() {
        Task {
            guard let client else {
                message = String(localized: "请先填写服务器地址")
                return
            }
            do {
                let items = try await client.list("/")
                message = String(localized: "连接成功，根目录 \(items.count) 个条目")
            } catch {
                message = String(localized: "连接失败: \(error.localizedDescription)")
            }
        }
    }

    private func upload() {
        Task {
            guard let client else {
                message = String(localized: "请先填写服务器地址")
                return
            }
            do {
                try await client.mkdir("/legado-backup/")
                let data = try BackupManager.export(database: container.database)
                try await client.put("/legado-backup/legado-\(Int(Date().timeIntervalSince1970 * 1000)).json", data: data)
                scheduler.markRun() // 手动备份同样记录时间，避免与自动备份撞期
                message = String(localized: "备份已上传")
            } catch {
                message = String(localized: "上传失败: \(error.localizedDescription)")
            }
        }
    }

    private func syncProgress() {
        Task {
            guard let client else {
                await MainActor.run { message = String(localized: "请先填写服务器地址") }
                return
            }
            do {
                let data: Data
                do {
                    data = try await client.get("/legado-backup/legado-progress.json")
                } catch let webdavError as WebDavClient.WebDavError {
                    // 404（含目录/文件不存在）视为远端无进度文件
                    if case .http(let code) = webdavError, code == 404 {
                        await MainActor.run { message = String(localized: "远端无进度文件") }
                        return
                    }
                    throw webdavError
                }
                let remote = try JSONDecoder().decode([ProgressEntry].self, from: data)
                let local = ProgressSync.entries(from: (try? container.books.allBooks()) ?? [])
                let merged = ProgressSync.merge(local: local, remote: remote)
                try ProgressSync.apply(merged, into: container.books)
                await MainActor.run { message = String(localized: "已同步 \(merged.count) 条进度") }
            } catch {
                await MainActor.run { message = String(localized: "同步失败: \(error.localizedDescription)") }
            }
        }
    }
}
