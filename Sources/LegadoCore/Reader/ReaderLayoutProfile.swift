import Foundation

/// 阅读排版方案（字体/行距/边距/段距/字体设计/主题的可保存快照）。
///
/// 设计取舍：现有安装的排版参数仍以 `reader_font_size` 等 UserDefaults 键为唯一真源；
/// 方案只是"一键写入这些键"的预设，避免出现第二套生效路径。方案库本身以 JSON 持久化，
/// 解码与导入时统一做范围收敛，防止外部文件把字号/行距写坏。
public struct ReaderLayoutProfile: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var fontSize: Double
    public var lineHeight: Double
    public var pageMargin: Double
    public var paragraphSpacing: Double
    /// 0 默认 / 1 衬线 / 2 等宽 / 3 宋体 / 4 楷体
    public var fontDesign: Int
    /// 主题索引（与 ReaderTheme.all 对齐）
    public var themeIndex: Int

    public init(
        id: String = UUID().uuidString,
        name: String,
        fontSize: Double,
        lineHeight: Double,
        pageMargin: Double,
        paragraphSpacing: Double,
        fontDesign: Int,
        themeIndex: Int
    ) {
        self.id = id
        self.name = name
        self.fontSize = fontSize
        self.lineHeight = lineHeight
        self.pageMargin = pageMargin
        self.paragraphSpacing = paragraphSpacing
        self.fontDesign = fontDesign
        self.themeIndex = themeIndex
    }

    /// 内置 5 套预设（覆盖小字/标准/大字/紧凑/宽松）。
    public static let presets: [ReaderLayoutProfile] = [
        ReaderLayoutProfile(
            id: "preset-compact", name: "紧凑", fontSize: 16, lineHeight: 1.4,
            pageMargin: 12, paragraphSpacing: 0, fontDesign: 0, themeIndex: 0),
        ReaderLayoutProfile(
            id: "preset-small", name: "小字", fontSize: 17, lineHeight: 1.5,
            pageMargin: 16, paragraphSpacing: 0, fontDesign: 0, themeIndex: 0),
        ReaderLayoutProfile(
            id: "preset-standard", name: "标准", fontSize: 18, lineHeight: 1.6,
            pageMargin: 20, paragraphSpacing: 0, fontDesign: 0, themeIndex: 0),
        ReaderLayoutProfile(
            id: "preset-large", name: "大字", fontSize: 22, lineHeight: 1.8,
            pageMargin: 24, paragraphSpacing: 6, fontDesign: 1, themeIndex: 0),
        ReaderLayoutProfile(
            id: "preset-loose", name: "宽松", fontSize: 20, lineHeight: 2.0,
            pageMargin: 28, paragraphSpacing: 8, fontDesign: 1, themeIndex: 0),
    ]

    /// 收敛到可用范围：字号 12...40、行距 1.2...2.6、边距 0...64、段距 0...48、
    /// 字体设计 0...4、主题 0...3（与 ReaderTheme 数量一致）。名称去空白，空名回退"自定义"。
    public func clamped() -> ReaderLayoutProfile {
        var copy = self
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.name = trimmed.isEmpty ? "自定义" : String(trimmed.prefix(24))
        copy.fontSize = min(max(fontSize, 12), 40)
        copy.lineHeight = min(max(lineHeight, 1.2), 2.6)
        copy.pageMargin = min(max(pageMargin, 0), 64)
        copy.paragraphSpacing = min(max(paragraphSpacing, 0), 48)
        copy.fontDesign = min(max(fontDesign, 0), 4)
        copy.themeIndex = min(max(themeIndex, 0), 3)
        return copy
    }

    /// 解码方案库：空串或非法 JSON 回退内置预设；逐项收敛并去重 id/名称。
    public static func decodeLibrary(_ raw: String) -> [ReaderLayoutProfile] {
        guard !raw.isEmpty, let data = raw.data(using: .utf8) else { return presets }
        guard let decoded = try? JSONDecoder().decode([ReaderLayoutProfile].self, from: data) else {
            return presets
        }
        var seenIDs = Set<String>()
        var seenNames = Set<String>()
        var result: [ReaderLayoutProfile] = []
        for profile in decoded {
            let fixed = profile.clamped()
            guard !seenIDs.contains(fixed.id) else { continue }
            var name = fixed.name
            var suffix = 2
            while seenNames.contains(name) {
                name = "\(fixed.name) \(suffix)"
                suffix += 1
            }
            seenIDs.insert(fixed.id)
            seenNames.insert(name)
            var renamed = fixed
            renamed.name = name
            result.append(renamed)
        }
        return result.isEmpty ? presets : result
    }

    /// 编码方案库；编码失败回退空串（解码时空串即预设）。
    public static func encodeLibrary(_ profiles: [ReaderLayoutProfile]) -> String {
        guard let data = try? JSONEncoder().encode(profiles) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// 从当前生效参数构造"当前排版"方案（用于"保存当前为新方案"）。
    public static func current(
        id: String = UUID().uuidString,
        name: String,
        fontSize: Double,
        lineHeight: Double,
        pageMargin: Double,
        paragraphSpacing: Double,
        fontDesign: Int,
        themeIndex: Int
    ) -> ReaderLayoutProfile {
        ReaderLayoutProfile(
            id: id, name: name, fontSize: fontSize, lineHeight: lineHeight,
            pageMargin: pageMargin, paragraphSpacing: paragraphSpacing,
            fontDesign: fontDesign, themeIndex: themeIndex
        ).clamped()
    }
}
