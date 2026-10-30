import SwiftUI
import UIKit
import ImageIO
import LegadoCore

// MARK: - 触觉反馈（P1-8：成功操作轻量反馈）

/// 触觉反馈工具。部署目标 iOS 16，因此不用 iOS 17+ 的 `.sensoryFeedback`，
/// 统一走 UIKit 生成器。
enum Haptics {
    /// 成功反馈（加入书架、下载完成等轻量成功操作）
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

// MARK: - 书籍封面（P1-5：书架/搜索/发现行统一封面）

/// 书籍封面：有 coverUrl 时异步加载，加载失败或无 URL 时回退到首字色块（3:4 比例）。
/// 4.3：新增「无封面时显示默认封面图」（内置渐变 + 书本图标，无需外部资源）与「仅 WiFi 加载封面」。
struct BookCoverView: View {
    let name: String
    let coverUrl: String?
    /// 本地自定义封面路径（v2：用户相册导入，存 Documents/covers）；未设置或文件不存在则忽略
    var customCoverUrl: String?
    var width: CGFloat = 48
    var height: CGFloat = 64
    /// 封面占位是否显示书名首字（P2 设置中心可关）
    @AppStorage("cover_show_name") private var showName = true
    /// 无封面时是否显示内置默认封面图（4.3）
    @AppStorage("cover_use_default") private var useDefaultCover = true
    /// 仅 WiFi 加载封面（4.3）：非 WiFi 时不加载网络封面，走占位
    @AppStorage("cover_wifi_only") private var coverWifiOnly = false
    /// WiFi 状态（4.3）
    @ObservedObject private var wifi = WifiMonitor.shared

    var body: some View {
        // 自定义封面路径只解析一次（避免决策与 .custom 分支各做一次文件系统 stat）
        let resolvedCustomCover = customCoverUrl.flatMap { CustomCoverStore.resolve($0) }
        Group {
            switch CoverDisplayPolicy.decide(
                hasCustomCoverFile: resolvedCustomCover != nil,
                hasCoverUrl: coverUrl?.isEmpty == false,
                wifiOnly: coverWifiOnly,
                isOnWiFi: wifi.isOnWiFi
            ) {
            case .custom:
                // 自定义封面：文件存在但解码失败时回落到网络 coverUrl 分支（符合 custom→coverUrl→占位优先级）。
                if let path = resolvedCustomCover,
                   let ui = UIImage(contentsOfFile: path) {
                    Image(uiImage: ui).resizable().scaledToFill()
                } else {
                    networkCover
                }
            case .network:
                networkCover
            case .placeholder:
                fallback
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    /// 网络封面分支（含加载中占位与失败回退到 `fallback`）。
    @ViewBuilder
    private var networkCover: some View {
        if let url = coverUrl.flatMap({ URL(string: $0) }) {
            CachedRemoteImage(url: url) { phase, _ in
                switch phase {
                case .success(let ui):
                    Image(uiImage: ui).resizable().scaledToFill()
                case .failure:
                    fallback
                case .empty:
                    ZStack {
                        Color.accentColor.opacity(0.15)
                        ProgressView()
                    }
                }
            }
        } else {
            fallback
        }
    }

    @ViewBuilder private var fallback: some View {
        if useDefaultCover {
            DefaultCoverArtwork(name: name, showName: showName)
        } else {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.accentColor.opacity(0.15))
                .overlay {
                    if showName {
                        Text(String(name.prefix(1)))
                            .font(.headline)
                            .foregroundStyle(Color.accentColor)
                    }
                }
        }
    }
}

/// 内置默认封面（4.3）：渐变配色 + 书本图标，无外部资源，占位时展示。
private struct DefaultCoverArtwork: View {
    let name: String
    let showName: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .fill(
                LinearGradient(
                    colors: [Color.accentColor.opacity(0.35), Color.accentColor.opacity(0.12)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay {
                VStack(spacing: 2) {
                    Image(systemName: "book.closed")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                    if showName {
                        Text(String(name.prefix(1)))
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
    }
}

// MARK: - 远程图片缓存（P2-13）

/// 远程图片加载阶段（API 对齐 `AsyncImagePhase`，区别是 `success` 提供 `UIImage`）
enum RemoteImagePhase {
    case empty
    case success(UIImage)
    case failure
}

/// 带内存 + 磁盘缓存的远程图片（URLCache-backed URLSession），
/// 避免封面/漫画重复请求造成的闪烁与流量浪费。
/// 打磨1：content 闭包提供 `retry` 回调，失败占位可触发重新加载。
struct CachedRemoteImage<Content: View>: View {
    let url: URL
    @ViewBuilder let content: (RemoteImagePhase, @escaping () -> Void) -> Content
    @State private var phase: RemoteImagePhase = .empty
    @State private var reloadToken = 0

    var body: some View {
        content(phase, { reloadToken += 1 })
            .task(id: "\(url.absoluteString)#\(reloadToken)") { await load() }
    }

    private func load() async {
        phase = .empty
        if let ui = await RemoteImageCache.shared.image(url: url) {
            phase = .success(ui)
        } else {
            phase = .failure
        }
    }
}

/// 全局图片缓存：NSCache 内存缓存（带字节上限 + 内存警告清空）+ URLCache 磁盘缓存（20MB 内存 / 100MB 磁盘）。
/// 解码统一走 ImageIO 降采样（视图尺寸 × scale × 2 为上限），避免漫画全分辨率图只进不出导致 OOM。
@MainActor
final class RemoteImageCache {
    static let shared = RemoteImageCache()

    private let session: URLSession
    private let memory: NSCache<NSURL, UIImage>
    private let memoryWarningObserver: NSObjectProtocol

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = URLCache(memoryCapacity: 20 * 1024 * 1024, diskCapacity: 100 * 1024 * 1024)
        session = URLSession(configuration: cfg)
        memory = NSCache<NSURL, UIImage>()
        memory.totalCostLimit = ImageDecoding.costLimit(physicalMemory: ProcessInfo.processInfo.physicalMemory)
        memory.evictsObjectsWithDiscardedContent = true
        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { [weak memory] _ in
            memory?.removeAllObjects()
        }
    }

    /// 加载图片（优先内存/磁盘缓存；磁盘命中后同样入内存缓存并降采样）。
    /// - Parameter maxPixelDimension: 缩略图最大边长；nil 时按屏幕尺寸 × scale × 2 计算。
    func image(url: URL, maxPixelDimension: CGFloat? = nil) async -> UIImage? {
        if let hit = memory.object(forKey: url as NSURL) {
            return hit
        }
        do {
            let (data, _) = try await session.data(from: url)
            let cap = maxPixelDimension
                ?? ImageDecoding.maxPixelDimension(
                    forViewPointSize: UIScreen.main.bounds.size,
                    scale: UIScreen.main.scale)
            guard let ui = Self.decode(data, maxPixelDimension: cap) ?? UIImage(data: data) else {
                return nil
            }
            memory.setObject(ui, forKey: url as NSURL, cost: ImageDecoding.byteCount(of: ui.size, scale: ui.scale))
            return ui
        } catch {
            return nil
        }
    }

    /// ImageIO 降采样解码：目标尺寸 ≥ 原图时同样返回原图（不放大不降质）。
    private static func decode(_ data: Data, maxPixelDimension: CGFloat) -> UIImage? {
        guard maxPixelDimension > 0,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelDimension,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}

// MARK: - 非模态 Toast（遗留3：统一提示组件）

/// 自动消失的非模态提示。`message` 非 nil 时底部显示，`duration` 后自动淡出；
/// 外部只需设置/清空 `message`，无需手动关闭。
struct ToastModifier: ViewModifier {
    let message: String?
    var duration: TimeInterval = 3.0

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let message {
                ToastLabel(text: message, duration: duration)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: message)
    }
}

private struct ToastLabel: View {
    let text: String
    let duration: TimeInterval
    @State private var visible = true

    var body: some View {
        if visible {
            Text(text)
                .font(.footnote)
                .lineLimit(2)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .foregroundStyle(.primary)
                .shadow(radius: 4, y: 2)
                .padding(.bottom, 24)
                .accessibilityIdentifier("toastMessage")
                .task {
                    try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
                    visible = false
                }
        }
    }
}

extension View {
    /// 显示自动消失的非模态提示（成功反馈等低频次、非阻塞场景）
    func toast(_ message: String?, duration: TimeInterval = 3.0) -> some View {
        modifier(ToastModifier(message: message, duration: duration))
    }
}

// MARK: - 任务5：壁纸透出（List/Form 背景透明）

/// 让 List/Form 隐藏其自带的不透明系统背景，透出 RootTabView 底层的 WallpaperBackground。
/// 页面如需保留材质观感，可叠加 `.background(.regularMaterial)`（见设置中心先例）。
extension View {
    func listTransparentBackground() -> some View {
        self.scrollContentBackground(.hidden)
    }
}

// MARK: - 任务5：自定义封面存储（Documents/covers/<bookId>.jpg）

/// 自定义封面（v2）的统一读写与路径解析。
/// 存储值：`customCoverUrl` 用**相对 Documents 的路径** `covers/<bookId>.jpg`（避免跨设备/备份恢复因绝对路径失效）；
/// 读取时经 `resolve(_:)` 兼容旧版绝对路径（文件存在则沿用）。
enum CustomCoverStore {
    /// 稳定文件名：以 bookUrl（URL 编码）为依据，保证同书每次保存落在同一路径。
    static func fileName(for bookUrl: String) -> String {
        let encoded = bookUrl.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "book"
        return encoded.isEmpty ? "book.jpg" : "\(encoded).jpg"
    }

    /// Documents/covers 目录（不存在则创建）。
    static func coversDirectory() -> URL? {
        guard let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let covers = dir.appendingPathComponent("covers", isDirectory: true)
        try? FileManager.default.createDirectory(at: covers, withIntermediateDirectories: true)
        return covers
    }

    /// 封面文件在 Documents 中的完整路径。
    static func fileURL(for bookUrl: String) -> URL? {
        coversDirectory()?.appendingPathComponent(fileName(for: bookUrl))
    }

    /// 写入 Book.customCoverUrl 的**相对路径**表示（相对 Documents）。
    static func storedValue(for bookUrl: String) -> String? {
        fileURL(for: bookUrl).map { "covers/\($0.lastPathComponent)" }
    }

    /// 把存储值解析为可用的绝对文件路径（存在才返回）：
    /// - 旧版绝对路径：文件存在则直接用，否则按相对解析；
    /// - 新版相对路径 `covers/<file>`：拼 Documents 目录解析。
    static func resolve(_ stored: String) -> String? {
        let trimmed = stored.trimmingCharacters(in: .whitespaces)
        let doc = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        if trimmed.hasPrefix("/") {
            // 旧版绝对路径：文件仍在则沿用
            if FileManager.default.fileExists(atPath: trimmed) { return trimmed }
            // 否则回退按相对解析：先试 covers/<file>，再试 Documents/<file>
            let name = (trimmed as NSString).lastPathComponent
            if let doc, !name.isEmpty {
                for candidate in [doc.appendingPathComponent("covers").appendingPathComponent(name),
                                  doc.appendingPathComponent(name)] {
                    if FileManager.default.fileExists(atPath: candidate.path) { return candidate.path }
                }
            }
            return nil
        }
        if trimmed.hasPrefix("covers/") {
            if let doc {
                let candidate = doc.appendingPathComponent(trimmed)
                if FileManager.default.fileExists(atPath: candidate.path) { return candidate.path }
            }
            return nil
        }
        // 其它相对路径：按 Documents 相对解析
        if let doc, !trimmed.isEmpty {
            let candidate = doc.appendingPathComponent(trimmed)
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate.path }
        }
        return nil
    }

    /// 删除某书的本地封面文件（删书/恢复默认时调用）。
    static func deleteCover(for bookUrl: String) {
        if let url = fileURL(for: bookUrl) {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
