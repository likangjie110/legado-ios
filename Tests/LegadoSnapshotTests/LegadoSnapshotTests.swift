import XCTest
import SwiftUI
import UIKit
import SnapshotTesting
import LegadoCore
@testable import Legado

/// 快照测试（iOS，hosted in Legado.app）：
/// - 固定渲染尺寸 393×852@3x、关动画（`UIView.setAnimationsEnabled(false)`）
/// - colorScheme light/dark + locale en/zh：`\.locale`/`\.colorScheme` 环境注入 + `AppleLanguages`
///   强制 bundle 优先语言（使 `NSLocalizedString`/`String(localized:)` 与目标 locale 一致）
/// - 隔离宿主 App 的 UserDefaults（AppStorage）与搜索历史（DB），保证基线稳定
///
/// 首批覆盖：配置中心（ConfigSettingsView）与搜索页空态（SearchView）。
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
    }

    /// 强制 bundle 优先语言，使 `NSLocalizedString`/`String(localized:)`（经 `Bundle.main`）与目标 locale 一致。
    private func setProcessLanguage(_ lang: String) {
        UserDefaults.standard.set([lang], forKey: "AppleLanguages")
        UserDefaults.standard.synchronize()
    }

    /// 固定 trait + locale/colorScheme 环境的 SwiftUI 快照（393×852@3x）。
    private func snapshot<V: View>(_ view: V, style: UIUserInterfaceStyle, locale: String,
                                   named name: String, testName: String = #function) {
        let root = view
            .environment(\.locale, Locale(identifier: locale))
            .environment(\.colorScheme, style == .dark ? .dark : .light)
        let traits = UITraitCollection(traitsFrom: [
            Self.snapshotTraits,
            UITraitCollection(userInterfaceStyle: style),
        ])
        assertSnapshot(
            of: root,
            as: .image(layout: .fixed(width: 393, height: 852), traits: traits),
            named: name,
            testName: testName
        )
    }

    // MARK: - 配置中心（4.2/4.3 视觉回归）

    func testConfigSettingsLightEN() {
        setProcessLanguage("en")
        snapshot(ConfigSettingsView(), style: .light, locale: "en",
                 named: "ConfigSettings-light-en", testName: #function)
    }

    func testConfigSettingsDarkZH() {
        setProcessLanguage("zh")
        snapshot(ConfigSettingsView(), style: .dark, locale: "zh",
                 named: "ConfigSettings-dark-zh", testName: #function)
    }

    // MARK: - 搜索页空态

    func testSearchEmptyLightEN() {
        setProcessLanguage("en")
        clearSearchHistory()
        snapshot(
            SearchView()
                .environmentObject(AppContainer.shared)
                .environmentObject(AppRouter()),
            style: .light, locale: "en",
            named: "SearchEmpty-light-en", testName: #function
        )
    }

    private func clearSearchHistory() {
        let container = AppContainer.shared
        _ = try? container.search.db.write { db in
            try SearchKeyword.deleteAll(db)
        }
        _ = try? container.search.clearSearchResults()
    }
}
