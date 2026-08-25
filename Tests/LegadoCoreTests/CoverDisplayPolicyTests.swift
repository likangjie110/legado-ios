import Testing
import Foundation
@testable import LegadoCore

/// 封面展示决策（4.3：仅 WiFi 加载封面）—— 纯逻辑单测。
struct CoverDisplayPolicyTests {

    @Test func placeholderWhenNoCoverUrl() {
        // 无封面 URL：即使 WiFi 开启也走占位
        #expect(CoverDisplayPolicy.decide(hasCoverUrl: false, wifiOnly: false, isOnWiFi: true) == .placeholder)
        #expect(CoverDisplayPolicy.decide(hasCoverUrl: false, wifiOnly: true, isOnWiFi: false) == .placeholder)
    }

    @Test func networkWhenWifiOnlyOffAndHasCover() {
        // 未开启仅 WiFi：有封面 URL → 加载网络封面（无论是否 WiFi）
        #expect(CoverDisplayPolicy.decide(hasCoverUrl: true, wifiOnly: false, isOnWiFi: false) == .network)
        #expect(CoverDisplayPolicy.decide(hasCoverUrl: true, wifiOnly: false, isOnWiFi: true) == .network)
    }

    @Test func networkWhenOnWifiAndWifiOnlyOn() {
        // 开启仅 WiFi 且在 WiFi：加载网络封面
        #expect(CoverDisplayPolicy.decide(hasCoverUrl: true, wifiOnly: true, isOnWiFi: true) == .network)
    }

    @Test func placeholderWhenWifiOnlyOnAndNotOnWifi() {
        // 开启仅 WiFi 且非 WiFi：即使有封面 URL 也走占位
        #expect(CoverDisplayPolicy.decide(hasCoverUrl: true, wifiOnly: true, isOnWiFi: false) == .placeholder)
    }
}
