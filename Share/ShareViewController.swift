import UIKit
import UniformTypeIdentifiers

/// 系统分享接收扩展（com.apple.share-services）v1：
/// 读取分享的 URL/文本，编码进主 App 的 `legado://import?url=` 深链并打开主 App，
/// 由主 App 的 `AppRouter`/`ImportService` 自动识别（书源 JSON / RSS / 规则 / `#L:` 口令等）。
final class ShareViewController: UIViewController {

    private var processing = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        processInput()
    }

    private func processInput() {
        guard !processing else { return }
        processing = true
        guard let items = extensionContext?.inputItems as? [NSExtensionItem], !items.isEmpty else {
            complete(ok: false)
            return
        }
        let providers = items.flatMap { $0.attachments ?? [] }
        // 1) 分享的是 URL（网页/链接）
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { [weak self] obj, _ in
                self?.forward((obj as? URL)?.absoluteString)
            }
            return
        }
        // 2) 其次纯文本
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
            provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { [weak self] obj, _ in
                self?.forward(obj as? String)
            }
            return
        }
        complete(ok: false)
    }

    private func forward(_ text: String?) {
        DispatchQueue.main.async {
            let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !trimmed.isEmpty else {
                self.complete(ok: false)
                return
            }
            // B5-4：按内容启发式分流——「识别导入类型」写共享文件走导入；
            // URL 深链直投「加书架」；其余普通文本直投「搜索」（避免被当作导入内容误导）
            if Self.isImportContent(trimmed) {
                // B5-3：写入 App Group 共享容器（健壮兜底：不受 URL 长度/唤起限制），由主 App 前台读取导入
                Self.writeSharedImport(trimmed)
                self.openDeepLink(host: "import")
                return
            }
            if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
                self.openDeepLink(host: "addToBookshelf", query: ("url", trimmed))
                return
            }
            self.openDeepLink(host: "search", query: ("q", trimmed))
        }
    }

    /// B5-4：构建 `legado://<host>?<name>=<value>` 深链并唤起主 App（复用到 AppRouter 对应 case）。
    /// 用 URLQueryItem 编码，避免 query 值中的 `&`/`=`/`?`/中文 破坏参数解析。
    private func openDeepLink(host: String, query: (name: String, value: String)? = nil) {
        var components = URLComponents()
        components.scheme = "legado"
        components.host = host
        if let query {
            components.queryItems = [URLQueryItem(name: query.name, value: query.value)]
        }
        if let url = components.url {
            self.extensionContext?.open(url) { [weak self] _ in
                self?.complete(ok: true)
            }
        } else {
            self.complete(ok: false)
        }
    }

    /// B5-4：是否为「识别导入类型」内容（书源 JSON/RSS/规则/`#L:` 口令/`legado://` 深链）。
    /// 仅当含结构化标记，或以 `[`/`{` 开头且可被 JSON 解析时才判定为导入；
    /// 避免把 `[综漫] 完美世界` 这类普通文本误导入为主 App 的导入内容。
    private static func isImportContent(_ text: String) -> Bool {
        if text.hasPrefix("legado://") { return true }
        if text.contains("#L:") { return true }
        let markers = ["bookSourceUrl", "rssSource", "replaceRule", "txtTocRule", "dictRule", "httpTTS"]
        if markers.contains(where: { text.contains($0) }) { return true }
        if text.hasPrefix("{") || text.hasPrefix("[") {
            return (try? JSONSerialization.jsonObject(with: Data(text.utf8))) != nil
        }
        return false
    }

    /// 把分享内容写入 App Group 共享容器，供主 App 导入。
    private static func writeSharedImport(_ text: String) {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: "group.io.legado.app") else { return }
        let url = container.appendingPathComponent("legado-share-import.txt")
        try? text.data(using: .utf8)?.write(to: url, options: .atomic)
    }

    private func complete(ok: Bool) {
        extensionContext?.completeRequest(returningItems: nil)
    }
}
