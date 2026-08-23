import Foundation

/// 导入内容类型（等价 Android OnLineImportActivity 的 path 分派类型）。
public enum ImportKind: String, Equatable, CaseIterable {
    case bookSource = "bookSource"
    case rssSource = "rssSource"
    case replaceRule = "replaceRule"
    case txtTocRule = "txtTocRule"
    case dictRule = "dictRule"
    case httpTTS = "httpTTS"
    case unknown = "unknown"

    /// 展示名
    public var displayName: String {
        switch self {
        case .bookSource: return "书源"
        case .rssSource: return "RSS 源"
        case .replaceRule: return "替换规则"
        case .txtTocRule: return "TXT 目录规则"
        case .dictRule: return "词典规则"
        case .httpTTS: return "HTTP TTS"
        case .unknown: return "未知"
        }
    }
}

/// 导入文本识别（纯逻辑可测）：按 JSON 关键字段判定类型，支持数组与单个对象。
public enum ImportRecognizer {

    /// 识别文本的导入类型。
    public static func recognize(_ text: String) -> ImportKind {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) else {
            return .unknown
        }
        if let arr = obj as? [Any] {
            guard let first = arr.first else { return .unknown }
            return recognizeObject(first)
        }
        return recognizeObject(obj)
    }

    private static func recognizeObject(_ obj: Any) -> ImportKind {
        guard let dict = obj as? [String: Any] else { return .unknown }
        if dict["bookSourceUrl"] != nil || dict["bookSourceName"] != nil {
            return .bookSource
        }
        if dict["sourceUrl"] != nil || dict["sourceName"] != nil {
            return .rssSource
        }
        if dict["pattern"] != nil && dict["replacement"] != nil {
            return .replaceRule
        }
        if dict["rule"] != nil || dict["serialNumber"] != nil {
            return .txtTocRule
        }
        if dict["urlRule"] != nil {
            return .dictRule
        }
        if dict["url"] != nil && dict["contentType"] != nil {
            return .httpTTS
        }
        return .unknown
    }
}
