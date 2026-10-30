import SwiftUI
import Network

/// WiFi 网络状态监听（4.3：仅 WiFi 加载封面）。
/// `NWPathMonitor` 提供当前路径与接口类型，`@Published isOnWiFi` 供封面等订阅。
/// 默认按「无线网」判定；未满足/无路径时视为非 WiFi（安全回退占位而非误加载）。
@MainActor
final class WifiMonitor: ObservableObject {
    static let shared = WifiMonitor()

    @Published private(set) var isOnWiFi = true

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "io.legado.wifi-monitor")

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let onWiFi = path.status == .satisfied && path.usesInterfaceType(.wifi)
            Task { @MainActor in
                self?.isOnWiFi = onWiFi
            }
        }
        monitor.start(queue: queue)
    }
}
