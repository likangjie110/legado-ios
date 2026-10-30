import Foundation

/// 全文搜索摘要截取：以命中位置为中心做有边界的前后截取。
///
/// 关键点：前后偏移量都相对字符串起点计算并 clamp 到 `0...count`，
/// 不能相对命中下标再向前偏移（命中靠近章节末尾时会越界）。
public enum FullTextSearchSnippet {
    public static let contextBefore = 30
    public static let contextAfter = 60

    /// 返回包含首个命中的摘要；无命中或关键词为空返回 nil。
    public static func make(
        content: String,
        keyword: String,
        contextBefore: Int = FullTextSearchSnippet.contextBefore,
        contextAfter: Int = FullTextSearchSnippet.contextAfter
    ) -> String? {
        guard !keyword.isEmpty else { return nil }
        guard let range = content.range(of: keyword, options: .caseInsensitive) else { return nil }
        let hitStart = content.distance(from: content.startIndex, to: range.lowerBound)
        let hitEnd = content.distance(from: content.startIndex, to: range.upperBound)
        let startOffset = max(0, hitStart - max(0, contextBefore))
        let endOffset = min(content.count, hitEnd + max(0, contextAfter))
        guard startOffset < endOffset else { return nil }
        let start = content.index(content.startIndex, offsetBy: startOffset)
        let end = content.index(content.startIndex, offsetBy: endOffset)
        return String(content[start..<end])
    }
}
