import Foundation

/// Cloudflare 挑战合规检测（纯逻辑，可单测）。
///
/// 背景：Cloudflare Turnstile / JS 挑战在原生 App 中必须放 WKWebView 内执行才能通过。
/// 本 App 只做**合规处理**：检测挑战标记 → 提示用户等待 JS 自动通过；未通过时提示用户手动完成。
/// **不自动点击、不注入脚本绕过**（属违规），仅做标记检测与 UI 提示。
///
/// 检测标记（来自官方观察）：
/// - 标题含 `Just a moment`（Cloudflare 拦截过渡页标题）
/// - HTML/正文含 `challenge-platform`、`cf-chl`（Turnstile/JS 挑战平台标识）
/// - HTML/正文含 `Attention Required`（Cloudflare 错误页文案）
public enum CFChallengeDetector {

    /// 标题命中即视为挑战页
    private static let titleMarkers = ["just a moment"]

    /// 页面 HTML/正文命中之一即视为挑战页
    private static let contentMarkers = ["challenge-platform", "cf-chl", "attention required"]

    /// 判断页面是否命中 Cloudflare 挑战标记。
    ///
    /// 大小写不敏感（Cloudflare 产物大小写不稳定）。
    /// - Parameters:
    ///   - title: 页面标题（通常取自 `WKWebView.title`）
    ///   - html: 页面完整 HTML（`document.documentElement.outerHTML`），
    ///           用于匹配 `cf-chl` / `challenge-platform` / `Attention Required`
    /// - Returns: 命中任一标记返回 `true`。
    public static func detect(title: String, html: String) -> Bool {
        let t = title.lowercased()
        let h = html.lowercased()
        for marker in titleMarkers where t.contains(marker) {
            return true
        }
        for marker in contentMarkers where h.contains(marker) {
            return true
        }
        return false
    }
}
