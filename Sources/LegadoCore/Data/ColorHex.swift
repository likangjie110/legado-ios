import Foundation

/// HEX 颜色解析（纯逻辑可测）：`#RRGGBB` 或 `RRGGBB` → (r, g, b) ∈ [0,1]。
/// App 层（SwiftUI Color）与本层解耦，Core 不依赖 UIKit。
public enum ColorHex {

    /// 解析 6 位十六进制颜色（允许可选 `#` 前缀）。
    public static func parse(_ hex: String) -> (r: Double, g: Double, b: Double)? {
        var h = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let value = UInt32(h, radix: 16) else { return nil }
        return (
            Double((value >> 16) & 0xFF) / 255.0,
            Double((value >> 8) & 0xFF) / 255.0,
            Double(value & 0xFF) / 255.0
        )
    }
}
