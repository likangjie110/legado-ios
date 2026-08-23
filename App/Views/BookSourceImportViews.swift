import SwiftUI
import PhotosUI
import Vision
import AVFoundation
import LegadoCore

// MARK: - 网络导入书源

/// 网络导入地址（xiu2/yuedu CDN 分流，任选一个能用的）
enum BookSourceImportMirrors {
    static let all: [String] = [
        "https://bitbucket.org/xiu2/yuedu/raw/master/shuyuan",
        "https://jsd.onmicrosoft.cn/gh/XIU2/Yuedu/shuyuan",
        "https://cdn.jsdmirror.com/gh/XIU2/Yuedu/shuyuan",
        "https://wget.la/https://raw.githubusercontent.com/XIU2/Yuedu/master/shuyuan",
        "https://ghfast.top/https://raw.githubusercontent.com/XIU2/Yuedu/master/shuyuan",
        "https://gh.catmak.name/https://raw.githubusercontent.com/XIU2/Yuedu/master/shuyuan",
        "https://cdn.gh-proxy.org/https://raw.githubusercontent.com/XIU2/Yuedu/master/shuyuan"
    ]
}

/// 网络导入书源：预设镜像 + 自定义地址，导入成功后回调结果并关闭。
/// P1-E：自动导入（自动选择可用地址）+ 解析后预览确认，避免误导入。
struct NetworkImportView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.dismiss) private var dismiss
    let onImported: (BookSourceImportResult) -> Void

    @State private var customURL = ""
    @State private var importingURL: String?
    @State private var errorMessage: String?
    @State private var autoImporting = false
    // 预览确认
    @State private var showPreview = false
    @State private var parsedSources: [BookSource] = []
    @State private var existingUrls: Set<String> = []

    var body: some View {
        NavigationStack {
            List {
                Section {
                    TextField("粘贴书源地址（http/https）", text: $customURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    Button {
                        importURL(customURL)
                    } label: {
                        HStack {
                            Text("导入")
                            if importingURL == customURL.trimmingCharacters(in: .whitespacesAndNewlines) {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(importingURL != nil || autoImporting || !BookSourceImporter.isImportURL(customURL))
                } header: {
                    Text("自定义地址")
                }
                Section {
                    // P1-E：自动尝试候选地址（自定义优先），首个解析成功即进入预览确认
                    Button {
                        autoImport()
                    } label: {
                        HStack {
                            Text("自动导入（自动选择可用地址）")
                                .foregroundStyle(Color.accentColor)
                            if autoImporting {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(importingURL != nil || autoImporting)
                } footer: {
                    Text("自动按顺序尝试自定义地址与全部 CDN 镜像，首个能解析的地址将进入预览确认。")
                }
                Section {
                    ForEach(BookSourceImportMirrors.all, id: \.self) { url in
                        Button {
                            importURL(url)
                        } label: {
                            HStack(spacing: 8) {
                                Text(url)
                                    .font(.caption)
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                    .lineLimit(2)
                                Spacer()
                                if importingURL == url {
                                    ProgressView()
                                }
                            }
                        }
                    }
                } header: {
                    Text("预设 CDN 分流地址（任选一个能用的）")
                } footer: {
                    Text("网页打开乱码属正常现象，不影响 App 导入。")
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("网络导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .disabled(importingURL != nil || autoImporting)
            .sheet(isPresented: $showPreview) {
                importPreviewSheet
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// 解析结果预览（P1-E）：书源清单 + 新增/更新标记，确认后入库
    private var importPreviewSheet: some View {
        NavigationStack {
            List {
                Section("解析到 \(parsedSources.count) 个书源") {
                    ForEach(parsedSources, id: \.bookSourceUrl) { s in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(s.bookSourceName)
                                    .lineLimit(1)
                                Spacer()
                                Text(existingUrls.contains(s.bookSourceUrl) ? String(localized: "更新") : String(localized: "新增"))
                                    .font(.caption2)
                                    .foregroundStyle(existingUrls.contains(s.bookSourceUrl) ? .secondary : Color.accentColor)
                            }
                            Text(s.bookSourceUrl)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .navigationTitle("确认导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showPreview = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认导入") { confirmImport() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func importURL(_ url: String) {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard BookSourceImporter.isImportURL(trimmed) else {
            errorMessage = String(localized: "请输入 http/https 开头的地址")
            return
        }
        errorMessage = nil
        importingURL = trimmed
        Task {
            do {
                let text = try await BookSourceImporter.fetchText(url: trimmed, client: container.httpClient)
                let parsed = try BookSourceImporter.parsedFromJSON(text)
                await MainActor.run {
                    importingURL = nil
                    presentPreview(parsed)
                }
            } catch {
                await MainActor.run {
                    importingURL = nil
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    /// 自动导入：按顺序尝试自定义地址 + 镜像，首个解析成功进入预览确认
    private func autoImport() {
        guard !autoImporting else { return }
        var candidates = BookSourceImportMirrors.all
        let custom = customURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if BookSourceImporter.isImportURL(custom) {
            candidates.insert(custom, at: 0)
        }
        autoImporting = true
        errorMessage = nil
        Task {
            var lastError: String?
            for url in candidates {
                do {
                    let text = try await BookSourceImporter.fetchText(url: url, client: container.httpClient)
                    let parsed = try BookSourceImporter.parsedFromJSON(text)
                    await MainActor.run {
                        autoImporting = false
                        presentPreview(parsed)
                    }
                    return
                } catch {
                    lastError = error.localizedDescription
                }
            }
            await MainActor.run {
                autoImporting = false
                errorMessage = String(format: NSLocalizedString("所有地址均失败：%@", comment: ""), lastError ?? String(localized: "未知错误"))
            }
        }
    }

    /// 展示解析结果预览（MainActor）
    private func presentPreview(_ parsed: [BookSource]) {
        guard !parsed.isEmpty else {
            errorMessage = String(localized: "未解析到有效书源")
            return
        }
        existingUrls = Set((try? container.sources.allSources())?.map(\.bookSourceUrl) ?? [])
        parsedSources = parsed
        showPreview = true
    }

    /// 预览确认后入库
    private func confirmImport() {
        showPreview = false
        do {
            let result = try BookSourceImporter.importParsed(parsedSources, repo: container.sources)
            parsedSources = []
            onImported(result)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - 二维码导入书源

/// 二维码导入书源：相机实时扫码 + 相册选图兜底（模拟器/相机不可用时走相册）。
struct QRCodeImportView: View {
    @EnvironmentObject private var container: AppContainer
    @Environment(\.dismiss) private var dismiss
    let onImported: (BookSourceImportResult) -> Void

    @State private var isImporting = false
    @State private var didImport = false
    @State private var errorMessage: String?
    @State private var cameraDenied = false
    @State private var photoItem: PhotosPickerItem?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ZStack {
                        QRScannerView(
                            onFound: { handleScanned($0) },
                            onDenied: { cameraDenied = true }
                        )
                        .frame(height: 300)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.secondary.opacity(0.3)))

                        if cameraDenied {
                            permissionOverlay
                        }
                        if isImporting {
                            Color.black.opacity(0.4)
                                .overlay(ProgressView().tint(.white))
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                    }

                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label("从相册选择二维码图片", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(isImporting)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding()
            }
            .navigationTitle("二维码导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .onChange(of: scenePhase) { phase in
                if phase == .active {
                    refreshCameraPermission()
                }
            }
            .onAppear(perform: refreshCameraPermission)
        }
        .task(id: photoItem) {
            guard let item = photoItem, !didImport else { return }
            guard let data = try? await item.loadTransferable(type: Data.self) else {
                errorMessage = String(localized: "读取图片失败")
                return
            }
            guard let payload = Self.decodeQR(from: data) else {
                errorMessage = String(localized: "图片中未识别到二维码")
                return
            }
            handleScanned(payload)
        }
    }

    private var permissionOverlay: some View {
        VStack(spacing: 8) {
            Image(systemName: "camera.fill")
                .font(.largeTitle)
            Text("相机权限已关闭")
                .font(.headline)
            Text("请在系统设置中允许「阅读」使用相机，或从相册选择二维码图片")
                .font(.caption)
                .multilineTextAlignment(.center)
            Button("去设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private func refreshCameraPermission() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        cameraDenied = status == .denied || status == .restricted
    }

    private func handleScanned(_ content: String) {
        guard !isImporting, !didImport else { return }
        isImporting = true
        errorMessage = nil
        Task {
            do {
                let result = try await BookSourceImporter.importScanned(
                    content, client: container.httpClient, repo: container.sources)
                didImport = true
                isImporting = false
                onImported(result)
                dismiss()
            } catch {
                isImporting = false
                errorMessage = error.localizedDescription
            }
        }
    }

    /// 用 Vision 识别图片中的二维码（相册选图兜底）。
    private static func decodeQR(from data: Data) -> String? {
        guard let ui = UIImage(data: data), let cg = ui.cgImage else { return nil }
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(cgImage: cg)
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        return request.results?.first?.payloadStringValue
    }
}

// MARK: - 相机扫码视图（AVFoundation）

/// AVCaptureSession 二维码实时扫描（UIViewRepresentable 包装）。
struct QRScannerView: UIViewRepresentable {
    var onFound: (String) -> Void
    var onDenied: () -> Void

    func makeUIView(context: Context) -> QRPreviewView {
        let view = QRPreviewView()
        view.onFound = onFound
        view.onDenied = onDenied
        view.start()
        return view
    }

    func updateUIView(_ uiView: QRPreviewView, context: Context) {}

    static func dismantleUIView(_ uiView: QRPreviewView, coordinator: ()) {
        uiView.stop()
    }
}

/// 相机预览 + 元数据输出（扫码在后台队列执行，避免阻塞主线程）。
final class QRPreviewView: UIView {
    var onFound: ((String) -> Void)?
    var onDenied: (() -> Void)?

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "legado.qr.scan")
    private var previewLayer: AVCaptureVideoPreviewLayer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        previewLayer = layer
        self.layer.addSublayer(layer)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        previewLayer = layer
        self.layer.addSublayer(layer)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer?.frame = bounds
    }

    deinit {
        stop()
    }

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                if granted {
                    self?.configureSession()
                } else {
                    DispatchQueue.main.async { self?.onDenied?() }
                }
            }
        default:
            DispatchQueue.main.async { [weak self] in self?.onDenied?() }
        }
    }

    func stop() {
        if session.isRunning {
            session.stopRunning()
        }
    }

    private func configureSession() {
        queue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            defer { self.session.commitConfiguration() }
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  self.session.canAddInput(input) else { return }
            self.session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard self.session.canAddOutput(output) else { return }
            self.session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: self.queue)
            output.metadataObjectTypes = [.qr]
            self.session.startRunning()
        }
    }
}

extension QRPreviewView: AVCaptureMetadataOutputObjectsDelegate {
    func metadataOutput(_ output: AVCaptureMetadataOutput,
                        didOutput metadataObjects: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        guard let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = obj.stringValue, !value.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            self?.onFound?(value)
        }
    }
}
