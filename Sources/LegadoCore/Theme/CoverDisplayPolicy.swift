import Foundation

/// 封面展示决策结果（纯逻辑，可单测）。
/// App 层 `BookCoverView` 据此决定加载自定义/网络封面或走占位。
public enum CoverDisplayMode: Equatable {
    /// 展示本地自定义封面（用户相册导入，`customCoverUrl` 指向本地文件）
    case custom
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

    /// 含自定义封面的决策（v2）：本地自定义封面文件存在则优先展示（不受仅 WiFi 限制）。
    ///
    /// 优先级：`customCoverUrl`（本地文件存在）→ 原 coverUrl/wifiOnly 逻辑 → 占位。
    /// （coverRule 提取在解析期已落入 `coverUrl`，故此处不再单列。）
    public static func decide(
        hasCustomCoverFile: Bool,
        hasCoverUrl: Bool,
        wifiOnly: Bool,
        isOnWiFi: Bool
    ) -> CoverDisplayMode {
        if hasCustomCoverFile { return .custom }
        return decide(hasCoverUrl: hasCoverUrl, wifiOnly: wifiOnly, isOnWiFi: isOnWiFi)
    }

    /// 封面 URL 优先级（解析期 v2）：coverRule 提取成功 → 标准 coverUrl 提取。
    ///
    /// `coverRuleUrl` 为已对书源内容应用 `coverRule` 规则后的提取结果；非空则优先于
    /// 标准 `standardCoverUrl`。两者皆空返回 nil（走默认封面/首字回退）。
    public static func resolveCoverUrl(standardCoverUrl: String?, coverRuleUrl: String?) -> String? {
        if let coverRuleUrl, !coverRuleUrl.isEmpty { return coverRuleUrl }
        return standardCoverUrl?.isEmpty == false ? standardCoverUrl : nil
    }
}
