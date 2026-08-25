import Foundation

/// 封面展示决策结果（纯逻辑，可单测）。
/// App 层 `BookCoverView` 据此决定加载网络封面或走占位。
public enum CoverDisplayMode: Equatable {
    /// 加载网络封面
    case network
    /// 走占位（首字色块 / 内置默认封面图）
    case placeholder
}

/// 封面展示决策策略（4.3：仅 WiFi 加载封面等）。
/// 与 UIKit/网络无关，仅依赖输入布尔，便于 `swift test` 单测。
public enum CoverDisplayPolicy {

    /// 是否应加载网络封面。
    ///
    /// 规则：
    /// - 无封面 URL → `.placeholder`。
    /// - 开启「仅 WiFi 加载封面」且当前非 WiFi → `.placeholder`。
    /// - 其余 → `.network`。
    ///
    /// - Parameters:
    ///   - hasCoverUrl: 书籍是否配置了封面 URL
    ///   - wifiOnly: 是否开启「仅 WiFi 加载封面」设置
    ///   - isOnWiFi: 当前网络是否 WiFi
    public static func decide(hasCoverUrl: Bool, wifiOnly: Bool, isOnWiFi: Bool) -> CoverDisplayMode {
        guard hasCoverUrl else { return .placeholder }
        if wifiOnly && !isOnWiFi { return .placeholder }
        return .network
    }
}
