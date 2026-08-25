import Foundation

/// 弹幕条目（Core，Codable，无 UIKit 依赖；供解析器产出与单测）。
/// 模式与 Bilibili 一致：1=右→左滚动 / 6=左→右 / 5=顶部 / 4=底部。
public struct DanmakuEntry: Codable, Equatable, Identifiable {
    public let id: Int
    /// 触发时间（秒，相对视频开头）
    public let time: Double
    /// 弹幕文本
    public let text: String
    /// 模式（见 `DanmakuMode` 枚举值）
    public let mode: Int
    /// 颜色 hex（`#RRGGBB`；nil 表示默认白色）
    public let colorHex: String?

    public init(id: Int, time: Double, text: String, mode: Int, colorHex: String? = nil) {
        self.id = id
        self.time = time
        self.text = text
        self.mode = mode
        self.colorHex = colorHex
    }
}

/// 弹幕模式枚举（与 Bilibili 弹幕 `mode` 字段对齐）。
public enum DanmakuMode: Int {
    case scrollRL = 1   // 右→左滚动
    case bottom = 4     // 底部固定
    case top = 5        // 顶部固定
    case scrollLR = 6   // 左→右滚动
}

/// 弹幕数据解析器：兼容 Bilibili XML 与 DPlayer JSON 两种来源。
///
/// - Bilibili XML：`<d p="time,mode,size,color,ts,pool,userhash,rowid">text</d>`，
///   解析 `p` 属性前 2 项 time/mode，第 4 项 color（十进制）转换为 hex。
/// - DPlayer JSON：`[{"time":..,"text":..,"color":..,"type":"right|top|bottom|left"}]`。
///
/// 判定：内容首字符 `<` 按 XML 解析，否则尝试 JSON；两者都失败返回空数组。
public enum DanmakuParser {

    public static func parse(_ raw: String) -> [DanmakuEntry] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if trimmed.hasPrefix("<") {
            return parseBilibiliXML(trimmed)
        }
        return parseDPlayerJSON(trimmed)
    }

    // MARK: - Bilibili XML

    private static func parseBilibiliXML(_ xml: String) -> [DanmakuEntry] {
        guard let data = xml.data(using: .utf8) else { return [] }
        var result: [DanmakuEntry] = []
        let delegate = BilibiliDelegate { entry in result.append(entry) }
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return result
    }

    private static func makeBilibiliEntry(p: String, text: String, id: Int) -> DanmakuEntry? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let parts = p.components(separatedBy: ",")
        guard parts.count >= 2, let time = Double(parts[0]), let mode = Int(parts[1]) else { return nil }
        var colorHex: String?
        if parts.count > 3, let colorInt = Int(parts[3]) {
            colorHex = hexColor(colorInt)
        }
        return DanmakuEntry(id: id, time: time, text: text, mode: mode, colorHex: colorHex)
    }

    // MARK: - DPlayer JSON

    private static func parseDPlayerJSON(_ json: String) -> [DanmakuEntry] {
        guard let data = json.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }
        return arr.enumerated().compactMap { index, item in makeDPlayerEntry(item, id: index) }
    }

    private static func makeDPlayerEntry(_ item: [String: Any], id: Int) -> DanmakuEntry? {
        guard let text = item["text"] as? String, !text.isEmpty else { return nil }
        let time = (item["time"] as? NSNumber)?.doubleValue ?? 0
        let type = (item["type"] as? String)?.lowercased() ?? ""
        let mode: Int
        switch type {
        case "top": mode = DanmakuMode.top.rawValue
        case "bottom": mode = DanmakuMode.bottom.rawValue
        case "left": mode = DanmakuMode.scrollLR.rawValue
        case "right", "": mode = DanmakuMode.scrollRL.rawValue
        default: mode = DanmakuMode.scrollRL.rawValue
        }
        var colorHex: String?
        if let color = item["color"] {
            if let n = color as? NSNumber {
                colorHex = hexColor(n.intValue)
            } else if let s = color as? String, !s.isEmpty {
                colorHex = s.hasPrefix("#") ? s : "#\(s)"
            }
        }
        return DanmakuEntry(id: id, time: time, text: text, mode: mode, colorHex: colorHex)
    }

    // MARK: - 工具

    /// 十进制颜色 → `#RRGGBB`。
    static func hexColor(_ value: Int) -> String {
        String(format: "#%06X", value & 0xFFFFFF)
    }

    /// Bilibili XML 解析委托。
    private final class BilibiliDelegate: NSObject, XMLParserDelegate {
        private let onEntry: (DanmakuEntry) -> Void
        private var p = ""
        private var buffer = ""
        private var seq = 0

        init(onEntry: @escaping (DanmakuEntry) -> Void) {
            self.onEntry = onEntry
        }

        func parser(_ parser: XMLParser,
                    didStartElement elementName: String,
                    namespaceURI: String?,
                    qualifiedName: String?,
                    attributes attributeDict: [String: String] = [:]) {
            if elementName == "d" {
                p = attributeDict["p"] ?? ""
                buffer = ""
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if !p.isEmpty { buffer += string }
        }

        func parser(_ parser: XMLParser,
                    didEndElement elementName: String,
                    namespaceURI: String?,
                    qualifiedName: String?) {
            guard elementName == "d" else { return }
            if let entry = DanmakuParser.makeBilibiliEntry(p: p, text: buffer, id: seq) {
                onEntry(entry)
            }
            seq += 1
            p = ""
            buffer = ""
        }
    }
}
