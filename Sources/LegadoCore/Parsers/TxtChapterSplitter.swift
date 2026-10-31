import Foundation

/// 本地 TXT 长章节拆分（对齐 Android 导入时的「拆分长章节」选项）。
///
/// 只切分章节范围，不读取正文：切点按 UTF-16 偏移计算，并回退到组合字符边界，
/// 避免把代理对（emoji/补充平面字符）或组合字符序列切断。`maxChars <= 0` 时原样返回。
public enum TxtChapterSplitter {

    public static func split(_ ranges: [TxtChapterRange], maxChars: Int, text: String) -> [TxtChapterRange] {
        guard maxChars > 0, !ranges.isEmpty else { return ranges }
        let ns = text as NSString
        var result: [TxtChapterRange] = []
        for range in ranges {
            let length = range.end - range.start
            guard length > maxChars else {
                result.append(range)
                continue
            }
            var partStart = range.start
            var part = 1
            while partStart < range.end {
                let limit = min(partStart + maxChars, range.end)
                let cut = safeBoundary(at: limit, upperBound: range.end, in: ns)
                let title = part == 1 ? range.title : "\(range.title) (\(part))"
                result.append(TxtChapterRange(title: title, start: partStart, end: cut))
                partStart = cut
                part += 1
            }
        }
        return result
    }

    /// 把切点收敛到组合字符边界：切点落在字符中间时向后推到该字符结束位置，
    /// 避免产生空章节或把代理对切断。保证结果不超过 `upperBound`。
    private static func safeBoundary(at offset: Int, upperBound: Int, in ns: NSString) -> Int {
        guard offset > 0, offset < upperBound, ns.length > 0 else { return min(offset, upperBound) }
        let sequence = ns.rangeOfComposedCharacterSequence(at: offset)
        let sequenceEnd = sequence.location + sequence.length
        if sequence.location < offset, sequenceEnd > offset {
            return min(sequenceEnd, upperBound)
        }
        return offset
    }
}
