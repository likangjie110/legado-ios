import Foundation

/// 日/夜独立强调色解析（4.2，纯逻辑可单测）。
/// App 层 `AppTheme` 据此根据系统深浅模式选择对应强调色 hex。
/// Core 不依赖 SwiftUI，仅处理 hex 字符串，便于 `swift test`。
public enum AccentThemePolicy {

    /// 解析当前应使用的强调色 hex。
    ///
    /// - Parameters:
    ///   - lightHex: 日间（浅色）强调色 hex，可为空（空 = 系统默认）
    ///   - darkHex: 夜间（深色）强调色 hex，可为空
    ///   - isDark: 当前是否处于深色模式
    /// - Returns: 实际使用的 hex；空字符串表示走系统默认强调色。
    ///
    /// 规则：深色模式下若配置了夜间色则用夜间色，否则回退日间色；
    /// 浅色模式恒用日间色。
    public static func resolveHex(lightHex: String?, darkHex: String?, isDark: Bool) -> String {
        if isDark, let darkHex, !darkHex.isEmpty {
            return darkHex
        }
        return lightHex ?? ""
    }
}
