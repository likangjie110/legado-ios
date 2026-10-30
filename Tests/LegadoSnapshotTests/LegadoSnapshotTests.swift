import XCTest
import SwiftUI
import UIKit
import SnapshotTesting
@testable import Legado

/// 快照测试（iOS，hosted in Legado.app）：
/// - 固定渲染尺寸 393×852@3x、关动画（`UIView.setAnimationsEnabled(false)`）
/// - colorScheme light/dark + locale en/zh 经 `\.locale`/`\.colorScheme` 环境注入（SwiftUI
///   `Text(LocalizedStringKey)` 均随环境解析；配置中心强调色名/图标名已改为 `LocalizedStringKey`，
///   无需运行期改 bundle 语言）
/// - 隔离宿主 App 的 UserDefaults（AppStorage）与壁纸，保证基线稳定
///
/// 首批覆盖：配置中心（ConfigSettingsView）4 组合（light/dark × en/zh），覆盖 4.2/4.3 视觉回归。
@MainActor
final class LegadoSnapshotTests: XCTestCase {

    private static let snapshotTraits = UITraitCollection(traitsFrom: [
        UITraitCollection(displayScale: 3),
        UITraitCollection(horizontalSizeClass: .compact),
        UITraitCollection(verticalSizeClass: .regular),
    ])

    override func setUp() {
        super.setUp()
        UIView.setAnimationsEnabled(false)
        // 固定宿主 App 偏好（UserDefaults），避免受本机设置影响导致基线漂移
        UserDefaults.standard.set("", forKey: "accent_color")
        UserDefaults.standard.set("", forKey: "accent_color_dark")
        UserDefaults.standard.set(true, forKey: "cover_use_default")
        UserDefaults.standard.set(false, forKey: "cover_wifi_only")
        UserDefaults.standard.set(6.0, forKey: "wallpaper_blur")
        UserDefaults.standard.set(true, forKey: "cover_show_name")
        UserDefaults.standard.set(6, forKey: "search_concurrency")
        UserDefaults.standard.set(18.0, forKey: "reader_font_size")
        UserDefaults.standard.set(1.6, forKey: "reader_line_height")
        UserDefaults.standard.set(8080, forKey: "web_port")
        UserDefaults.standard.set(false, forKey: "cleanup_cache_on_launch")
        UserDefaults.standard.set("", forKey: "http_user_agent")
        UserDefaults.standard.set("", forKey: "custom_hosts")
        UserDefaults.standard.set(false, forKey: "auto_refresh_shelf")
        UserDefaults.standard.set(30, forKey: "auto_refresh_interval")
        UserDefaults.standard.set(1, forKey: "pre_download_chapter_count")
        UserDefaults.standard.set("", forKey: "book_export_file_name")
        UserDefaults.standard.set("system", forKey: "app_language")
        UserDefaults.standard.set("default", forKey: "app_icon")
        // 清除壁纸（避免遗留 wallpaper.jpg / wallpaper_path 导致配置中心基线漂移）
        WallpaperStore.shared.clear()
    }

    private func traits(for style: UIUserInterfaceStyle) -> UITraitCollection {
        UITraitCollection(traitsFrom: [Self.snapshotTraits, UITraitCollection(userInterfaceStyle: style)])
    }

    /// 固定 trait + locale/colorScheme 环境的 SwiftUI 快照（393×852@3x）。
    private func snapshotConfig<V: View>(_ view: V, style: UIUserInterfaceStyle, locale: String,
                                         named name: String, testName: String) {
        let root = view
            .environment(\.locale, Locale(identifier: locale))
            .environment(\.colorScheme, style == .dark ? .dark : .light)
        assertSnapshot(
            of: root,
            // 不同模拟器运行时/字体栅格化会有 <0.1% 的抗锯齿差异；99% 像素精度仍能捕获布局/配色回归
            as: .image(precision: 0.99, layout: .fixed(width: 393, height: 852), traits: traits(for: style)),
            named: name,
            testName: testName
        )
    }

    // MARK: - 配置中心（4.2/4.3 视觉回归，light/dark × en/zh）

    func testConfigSettingsLightEN() {
        snapshotConfig(ConfigSettingsView(), style: .light, locale: "en",
                       named: "ConfigSettings-light-en", testName: #function)
    }

    func testConfigSettingsDarkEN() {
        snapshotConfig(ConfigSettingsView(), style: .dark, locale: "en",
                       named: "ConfigSettings-dark-en", testName: #function)
    }

    func testConfigSettingsLightZH() {
        snapshotConfig(ConfigSettingsView(), style: .light, locale: "zh-Hans",
                       named: "ConfigSettings-light-zh", testName: #function)
    }

    func testConfigSettingsDarkZH() {
        snapshotConfig(ConfigSettingsView(), style: .dark, locale: "zh-Hans",
                       named: "ConfigSettings-dark-zh", testName: #function)
    }

    // MARK: - 阅读器页（分页测量与渲染一致性：混排 + 大字号）

    private static let readerSampleText = """
    第一章 风起

    这是中文正文，用于验证分页测量与渲染一致：字体、行距、段落间距都应与 UITextView 排版一致，页面右侧不应溢出。

    Mixed English words, numbers 12345, and punctuation should wrap naturally without overflow or clipped lines.

    第三段：分页边界不能切出半个字符，emoji 😀 与中文混排也要保持完整。
    """

    private func snapshotReaderPage(style: UIUserInterfaceStyle, fontSize: CGFloat,
                                    named name: String) {
        let theme = style == .dark ? ReaderTheme.all[3] : ReaderTheme.all[0]
        let view = ReaderPageView(
            text: Self.readerSampleText,
            theme: theme,
            fontSize: fontSize,
            lineHeight: 1.6,
            horizontalInset: 20,
            paragraphSpacing: 6,
            fontDesign: 0,
            highlightLocalRange: nil
        )
        .frame(width: 393, height: 852)
        assertSnapshot(
            of: view,
            as: .image(precision: 0.99, layout: .fixed(width: 393, height: 852), traits: traits(for: style)),
            named: name,
            testName: "LegadoSnapshotTests"
        )
    }

    /// 常规字号、浅色主题（中文 + 英文混排）
    func testReaderPageMixedLight() {
        snapshotReaderPage(style: .light, fontSize: 18, named: "ReaderPage-mixed-light")
    }

    /// 大字号、夜间主题（长词/emoji 换行与段落间距）
    func testReaderPageLargeFontDark() {
        snapshotReaderPage(style: .dark, fontSize: 28, named: "ReaderPage-large-dark")
    }
}
