import SwiftUI
import LegadoCore

/// 主题配置（P2 设置中心）：预设强调色 + UserDefaults 持久化。
/// 空 hex 表示使用系统默认强调色（Assets AccentColor）。
/// 4.2：日/夜两套独立强调色，跟随系统深浅模式自动切换。
enum AppTheme {
    struct Preset: Identifiable, Equatable {
        let id: String
        let name: String
        let hex: String
    }

    static let presets: [Preset] = [
        Preset(id: "default", name: "默认", hex: ""),
        Preset(id: "red", name: "红", hex: "E5484D"),
        Preset(id: "orange", name: "橙", hex: "FF8A3D"),
        Preset(id: "gold", name: "金", hex: "D9A514"),
        Preset(id: "green", name: "绿", hex: "30A46C"),
        Preset(id: "teal", name: "青", hex: "12A594"),
        Preset(id: "blue", name: "蓝", hex: "0090FF"),
        Preset(id: "purple", name: "紫", hex: "8E4EC6"),
        Preset(id: "pink", name: "粉", hex: "D6409F")
    ]

    /// 日间（浅色）强调色 hex。兼容旧 key `accent_color`（保持既有导入/设置链路）。
    static var currentHex: String {
        get { UserDefaults.standard.string(forKey: "accent_color") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "accent_color") }
    }

    /// 夜间（深色）强调色 hex（4.2 新增）。
    static var darkHex: String {
        get { UserDefaults.standard.string(forKey: "accent_color_dark") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "accent_color_dark") }
    }

    /// 响应式强调色（4.2，供 SwiftUI `@AppStorage`/`@Environment` 驱动重渲染）。
    /// `lightHex`/`darkHex` 由调用方从 `@AppStorage` 读取，值变化时自动刷新视图。
    static func accentColor(lightHex: String, darkHex: String, scheme: ColorScheme) -> Color {
        color(hex: AccentThemePolicy.resolveHex(lightHex: lightHex, darkHex: darkHex, isDark: scheme == .dark))
    }

    /// hex → SwiftUI Color（非法 hex 回退系统默认）
    static func color(hex: String) -> Color {
        guard !hex.isEmpty, let (r, g, b) = ColorHex.parse(hex) else {
            return Color.accentColor
        }
        return Color(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}
