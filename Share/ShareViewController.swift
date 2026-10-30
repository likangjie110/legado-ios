import UIKit
import UniformTypeIdentifiers

/// 系统分享接收扩展：导入内容可靠写入共享收件箱后唤起主 App，URL/文本走对应深链。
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
                do {
                    try Self.writeSharedImport(trimmed)
                } catch {
                    self.showFailure(error)
                    return
                }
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
            self.extensionContext?.open(url) { [weak self] opened in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if opened {
                        self.complete(ok: true)
                    } else {
                        self.showFailure(ShareError.cannotOpenApp)
                    }
                }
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
    /// 每次分享独立任务文件（时间戳 + UUID），避免并发分享互相覆盖、也避免主 App 导入前误删。
    /// Share target 直接编译同一份 Foundation 源文件，保存失败必须传播到界面。
    private static func writeSharedImport(_ text: String) throws {
        let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: "group.io.legado.app")
        try ShareImportInbox.enqueue(text: text, in: container)
    }

    private func complete(ok: Bool) {
        if ok {
            extensionContext?.completeRequest(returningItems: nil)
        } else {
            showFailure(ShareError.unsupportedContent)
        }
    }

    private func showFailure(_ error: Error) {
        let alert = UIAlertController(title: "分享失败", message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "关闭", style: .cancel) { [weak self] _ in
            self?.extensionContext?.cancelRequest(withError: error)
        })
        present(alert, animated: true)
    }

    private enum ShareError: LocalizedError {
        case unsupportedContent
        case cannotOpenApp

        var errorDescription: String? {
            switch self {
            case .unsupportedContent: return "无法读取分享内容，请分享文本或链接"
            case .cannotOpenApp: return "无法打开阅读；已保存的导入任务可在下次打开阅读时继续处理"
            }
        }
    }
}
