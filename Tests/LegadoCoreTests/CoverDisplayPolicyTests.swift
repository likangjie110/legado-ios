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

    // MARK: - 自定义封面（v2）

    @Test func customCoverWinsOverNetworkAndWifiOnly() {
        // 本地自定义封面文件存在：优先展示，不受仅 WiFi 限制
        #expect(CoverDisplayPolicy.decide(hasCustomCoverFile: true, hasCoverUrl: true, wifiOnly: true, isOnWiFi: false) == .custom)
        #expect(CoverDisplayPolicy.decide(hasCustomCoverFile: true, hasCoverUrl: false, wifiOnly: false, isOnWiFi: true) == .custom)
    }

    @Test func noCustomCoverFallsBackToNetworkPolicy() {
        // 无自定义封面：回退到原 coverUrl/wifiOnly 决策
        #expect(CoverDisplayPolicy.decide(hasCustomCoverFile: false, hasCoverUrl: true, wifiOnly: false, isOnWiFi: true) == .network)
        #expect(CoverDisplayPolicy.decide(hasCustomCoverFile: false, hasCoverUrl: true, wifiOnly: true, isOnWiFi: false) == .placeholder)
        #expect(CoverDisplayPolicy.decide(hasCustomCoverFile: false, hasCoverUrl: false, wifiOnly: false, isOnWiFi: true) == .placeholder)
    }

    // MARK: - 封面规则 v2（coverRule 优先序）

    @Test func coverRuleWinsOverStandardCoverUrl() {
        // coverRule 提取成功：优先于标准 coverUrl
        #expect(CoverDisplayPolicy.resolveCoverUrl(standardCoverUrl: "https://a/cover.jpg", coverRuleUrl: "https://b/rule.jpg") == "https://b/rule.jpg")
    }

    @Test func coverRuleEmptyFallsBackToStandard() {
        // coverRule 提取为空：回退标准 coverUrl
        #expect(CoverDisplayPolicy.resolveCoverUrl(standardCoverUrl: "https://a/cover.jpg", coverRuleUrl: "") == "https://a/cover.jpg")
        #expect(CoverDisplayPolicy.resolveCoverUrl(standardCoverUrl: "https://a/cover.jpg", coverRuleUrl: nil) == "https://a/cover.jpg")
    }

    @Test func coverRuleFailedAndNoStandardReturnsNil() {
        // 两者皆空/无：nil（走默认封面/首字回退）
        #expect(CoverDisplayPolicy.resolveCoverUrl(standardCoverUrl: nil, coverRuleUrl: nil) == nil)
        #expect(CoverDisplayPolicy.resolveCoverUrl(standardCoverUrl: "", coverRuleUrl: "") == nil)
        #expect(CoverDisplayPolicy.resolveCoverUrl(standardCoverUrl: nil, coverRuleUrl: "https://b/rule.jpg") == "https://b/rule.jpg")
    }
}
