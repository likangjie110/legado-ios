import Testing
import Foundation
@testable import LegadoCore

/// 日/夜独立强调色解析（4.2）—— 纯逻辑单测。
struct AccentThemePolicyTests {

    @Test func lightModeUsesLightHex() {
        #expect(AccentThemePolicy.resolveHex(lightHex: "FF0000", darkHex: "0000FF", isDark: false) == "FF0000")
    }

    @Test func darkModeUsesDarkHexWhenSet() {
        #expect(AccentThemePolicy.resolveHex(lightHex: "FF0000", darkHex: "0000FF", isDark: true) == "0000FF")
    }

    @Test func darkModeFallsBackToLightWhenNoDark() {
        // 夜间未配置 → 回退日间色
        #expect(AccentThemePolicy.resolveHex(lightHex: "FF0000", darkHex: "", isDark: true) == "FF0000")
        #expect(AccentThemePolicy.resolveHex(lightHex: "FF0000", darkHex: nil, isDark: true) == "FF0000")
    }

    @Test func returnsEmptyWhenLightUnset() {
        // 全空 → 空串（系统默认强调色）
        #expect(AccentThemePolicy.resolveHex(lightHex: "", darkHex: "", isDark: false) == "")
        #expect(AccentThemePolicy.resolveHex(lightHex: nil, darkHex: nil, isDark: true) == "")
    }
}
