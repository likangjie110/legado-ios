import Foundation

/// 发现分类/控件（对齐 Android `ExploreKind`）。
public struct ExploreKind: Decodable, Equatable, Hashable {
    public var title: String
    public var url: String?
    public var type: String
    public var action: String?
    public var chars: [String?]?
    public var `default`: String?

    enum CodingKeys: String, CodingKey {
        case title, url, type, action, chars
        case `default` = "default"
    }

    public init(
        title: String = "",
        url: String? = nil,
        type: String = "url",
        action: String? = nil,
        chars: [String?]? = nil,
        `default`: String? = nil
    ) {
        self.title = title
        self.url = url
        self.type = type
        self.action = action
        self.chars = chars
        self.`default` = `default`
    }

    /// 容错解码：缺省字段用默认值（对齐 Android GSON，缺 `type` 视为 `url`）。
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        url = try c.decodeIfPresent(String.self, forKey: .url)
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? ExploreKind.TypeConst.url
        action = try c.decodeIfPresent(String.self, forKey: .action)
        chars = try c.decodeIfPresent([String?].self, forKey: .chars)
        `default` = try c.decodeIfPresent(String.self, forKey: .default)
    }

    public enum TypeConst {
        public static let url = "url"
        public static let text = "text"
        public static let button = "button"
        public static let toggle = "toggle"
        public static let select = "select"
    }
}

/// 解析 `exploreUrl` 为 `[ExploreKind]`（对齐 Android `BookSource.exploreKinds()` 的 v1 子集）。
///
/// - JSON 数组 → 解码为完整控件模型。
/// - 其余 → 按换行/`&&` 切分，每段 `title::url`，type 默认 `url`。
/// - `@js:` / `<js>` 的 JS 解析不在此函数内（需 JS 引擎 + infoMap），由调用方先求值出 ruleStr 再传入；本函数对非 JSON/非列表输入返回空。
public enum ExploreKindsParser {
    public static func parse(_ input: String) -> [ExploreKind] {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, (s.hasPrefix("[") || s.contains("::") || s.contains("\n") || s.contains("&&")) else {
            return []
        }
        if let data = s.data(using: .utf8),
           let arr = try? JSONDecoder().decode([ExploreKind].self, from: data) {
            return arr
        }
        var kinds: [ExploreKind] = []
        for line in s.components(separatedBy: .newlines) {
            for seg in line.components(separatedBy: "&&") {
                let trimmed = seg.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { continue }
                let parts = trimmed.split(separator: "::", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
                guard let title = parts.first, !title.isEmpty else { continue }
                let url = parts.count > 1 ? parts[1] : nil
                kinds.append(ExploreKind(title: title, url: url, type: ExploreKind.TypeConst.url))
            }
        }
        return kinds
    }
}
