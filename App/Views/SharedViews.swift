import SwiftUI
import UIKit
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
        Group {
            switch CoverDisplayPolicy.decide(
                hasCustomCoverFile: customCoverUrl?.isEmpty == false && FileManager.default.fileExists(atPath: customCoverUrl!),
                hasCoverUrl: coverUrl?.isEmpty == false,
                wifiOnly: coverWifiOnly,
                isOnWiFi: wifi.isOnWiFi
            ) {
            case .custom:
                customCoverImage
            case .network:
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
            case .placeholder:
                fallback
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    /// 本地自定义封面（v2）：按路径加载 UIImage；文件不可读回退占位。
    @ViewBuilder
    private var customCoverImage: some View {
        if let path = customCoverUrl, !path.isEmpty, let ui = UIImage(contentsOfFile: path) {
            Image(uiImage: ui).resizable().scaledToFill()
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

/// 全局图片缓存：内存字典 + URLCache 磁盘缓存（20MB 内存 / 100MB 磁盘）
@MainActor
final class RemoteImageCache {
    static let shared = RemoteImageCache()

    private let session: URLSession
    private var memory: [URL: UIImage] = [:]

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = URLCache(memoryCapacity: 20 * 1024 * 1024, diskCapacity: 100 * 1024 * 1024)
        session = URLSession(configuration: cfg)
    }

    func image(url: URL) async -> UIImage? {
        if let hit = memory[url] { return hit }
        do {
            let (data, _) = try await session.data(from: url)
            guard let ui = UIImage(data: data) else { return nil }
            memory[url] = ui
            return ui
        } catch {
            return nil
        }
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
