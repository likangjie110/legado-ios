import SwiftUI
import LegadoCore

/// 主题配置（P2 设置中心）：预设强调色 + UserDefaults 持久化。
/// 空 hex 表示使用系统默认强调色（Assets AccentColor）。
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

    static var currentHex: String {
        get { UserDefaults.standard.string(forKey: "accent_color") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "accent_color") }
    }

    /// 当前强调色（空 hex → 系统默认）
    static var accentColor: Color {
        color(hex: currentHex)
    }

    /// hex → SwiftUI Color（非法 hex 回退系统默认）
    static func color(hex: String) -> Color {
        guard !hex.isEmpty, let (r, g, b) = ColorHex.parse(hex) else {
            return Color.accentColor
        }
        return Color(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}
