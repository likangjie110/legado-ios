import SwiftUI
import UniformTypeIdentifiers
import LegadoCore

/// 局域网 Web 服务（浏览器访问 Vue3 书架界面）
struct WebServerView: View {
    @EnvironmentObject private var container: AppContainer
    @StateObject private var controller: WebServerController

    init() {
        _controller = StateObject(wrappedValue: WebServerController(container: .shared))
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
                }
                if let errorMessage = controller.errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            } footer: {
                Text("手机与电脑在同一局域网时，浏览器打开上述地址可访问 Web 书架（Vue3 前端）与书源编辑器。")
            }
        }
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
            if let message {
                Section {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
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
            message = "已导出到 Documents/\(url.lastPathComponent)"
        } catch {
            message = "导出失败: \(error.localizedDescription)"
        }
    }

    private func importFile(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else {
                message = "读取文件失败"
                return
            }
            do {
                if url.pathExtension.lowercased() == "zip" {
                    let r = try AndroidBackupImporter.importZip(data: data, password: password, database: container.database)
                    message = "已导入 Android 备份：书籍 \(r.books) · 书源 \(r.bookSources) · 分组 \(r.bookGroups)"
                } else {
                    let count = try BackupManager.importBackup(data: data, database: container.database)
                    message = "已恢复 \(count) 本书"
                }
            } catch {
                message = "导入失败: \(error.localizedDescription)"
            }
        case .failure(let error):
            message = error.localizedDescription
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
        }
        .navigationTitle("TTS 设置")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            httpTTSList = (try? container.system.allTTS()) ?? []
        }
    }
}

/// WebDAV 配置与备份同步
struct WebDavSettingsView: View {
    @EnvironmentObject private var container: AppContainer
    @AppStorage("webdav_url") private var baseURL = ""
    @AppStorage("webdav_user") private var username = ""
    @AppStorage("webdav_pass") private var password = ""
    @State private var message: String?

    private var client: WebDavClient? {
        guard !baseURL.isEmpty else { return nil }
        return WebDavClient(config: WebDavConfig(baseURL: baseURL, username: username, password: password),
                            client: container.httpClient)
    }

    var body: some View {
        List {
            Section("服务器") {
                TextField("WebDAV 地址（https://…）", text: $baseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("用户名", text: $username)
                    .textInputAutocapitalization(.never)
                SecureField("密码", text: $password)
            }
            Section("操作") {
                Button("测试连接") { test() }
                Button("上传备份") { upload() }
            }
            if let message {
                Section {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("WebDAV")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func test() {
        Task {
            guard let client else {
                message = "请先填写服务器地址"
                return
            }
            do {
                let items = try await client.list("/")
                message = "连接成功，根目录 \(items.count) 个条目"
            } catch {
                message = "连接失败: \(error.localizedDescription)"
            }
        }
    }

    private func upload() {
        Task {
            guard let client else {
                message = "请先填写服务器地址"
                return
            }
            do {
                try await client.mkdir("/legado-backup/")
                let data = try BackupManager.export(database: container.database)
                try await client.put("/legado-backup/legado-\(Int(Date().timeIntervalSince1970)).json", data: data)
                message = "备份已上传"
            } catch {
                message = "上传失败: \(error.localizedDescription)"
            }
        }
    }
}
