import Foundation
import Testing
@testable import LegadoCore

/// Cloudflare 挑战标记检测单测（`swift test`，macOS）。
/// 纯字符串匹配，不依赖 WebView，确定性。
struct CFChallengeDetectorTests {

    // MARK: - 命中（应返回 true）

    @Test func detectsJustAMomentTitle() {
        #expect(CFChallengeDetector.detect(title: "Just a moment...", html: "<html></html>"))
    }

    @Test func detectsChallengePlatformInHtml() {
        #expect(CFChallengeDetector.detect(title: "正在验证", html: "<!-- challenge-platform -->"))
    }

    @Test func detectsCfChlClass() {
        #expect(CFChallengeDetector.detect(title: "", html: "<div class=\"cf-chl\"></div>"))
    }

    @Test func detectsAttentionRequired() {
        #expect(CFChallengeDetector.detect(title: "", html: "<h1>Attention Required</h1>"))
    }

    @Test func detectionIsCaseInsensitive() {
        #expect(CFChallengeDetector.detect(title: "JUST A MOMENT", html: "CF-CHL"))
    }

    // MARK: - 未命中（应返回 false）

    @Test func normalPageNotDetected() {
        #expect(!CFChallengeDetector.detect(title: "Mock 正常页面", html: "<h1>Hello</h1><p>some text</p>"))
    }

    @Test func emptyInputNotDetected() {
        #expect(!CFChallengeDetector.detect(title: "", html: ""))
    }

    @Test func unrelatedContentNotDetected() {
        #expect(!CFChallengeDetector.detect(title: "书籍详情", html: "<p>challenge 不是平台，是普通词汇</p>"))
    }
}
