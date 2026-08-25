import Foundation

/// 朗读高亮映射（4.6）。
///
/// 把整章文本切分为「可朗读段落」（按 `\n` 分、去除首尾空白、舍弃空段）与「句子」，
/// 记录每句在整章文本中的 UTF-16 范围。AVSpeechSynthesizer 的
/// `willSpeakRangeOfSpeechString` 回调给出的是「当前朗读段落串」内的 UTF-16 范围，
/// 本映射把它换算回整章文本的全局范围（用于页内高亮与自动翻页）。
public struct ReadAloudSentence: Equatable {
    /// 所属段落在 `ReadAloudSegments.paragraphs` 中的下标。
    public let paragraphIndex: Int
    /// 该句在整章文本中的 UTF-16 范围（用于高亮定位）。
    public let globalRange: NSRange
    /// 该句文本。
    public let text: String
}

public struct ReadAloudSegments: Equatable {
    /// 朗读段落序列（与 `TtsViewModel.speak` 的 `\n` 切分一致），用于真正朗读。
    public let paragraphs: [String]
    /// 每段文本在整章文本中的 UTF-16 起始偏移。
    public let paragraphOffsets: [Int]
    /// 全部句子（含段落下标与全局范围）。
    public let sentences: [ReadAloudSentence]
    /// 每段落包含的句子下标序列（对应 `sentences`）。
    public let paragraphSentenceIndices: [[Int]]

    public init(
        paragraphs: [String],
        paragraphOffsets: [Int],
        sentences: [ReadAloudSentence],
        paragraphSentenceIndices: [[Int]]
    ) {
        self.paragraphs = paragraphs
        self.paragraphOffsets = paragraphOffsets
        self.sentences = sentences
        self.paragraphSentenceIndices = paragraphSentenceIndices
    }

    /// 某段落的整段全局范围（用于段级高亮回退）。
    public func paragraphGlobalRange(_ paragraph: Int) -> NSRange? {
        guard paragraphs.indices.contains(paragraph) else { return nil }
        let len = (paragraphs[paragraph] as NSString).length
        return NSRange(location: paragraphOffsets[paragraph], length: len)
    }

    /// 把某段的「段内 UTF-16 范围」映射为整章文本中的全局范围。
    public func globalRange(forParagraph paragraph: Int, rangeInParagraph r: NSRange) -> NSRange? {
        guard paragraphs.indices.contains(paragraph) else { return nil }
        let start = paragraphOffsets[paragraph] + r.location
        return NSRange(location: start, length: r.length)
    }

    /// 把某段的「段内 UTF-16 范围」映射为句子（用于高亮）。未命中句子时回退返回该段首句。
    public func sentence(forParagraph paragraph: Int, rangeInParagraph r: NSRange) -> ReadAloudSentence? {
        let indices = paragraphSentenceIndices
        guard indices.indices.contains(paragraph) else { return nil }
        let list = indices[paragraph]
        guard !list.isEmpty else { return nil }
        let paragraphOffset = paragraphOffsets[paragraph]
        let localStart = r.location
        for sentenceIdx in list {
            let sentence = sentences[sentenceIdx]
            let sentStart = sentence.globalRange.location - paragraphOffset
            let sentEnd = sentStart + sentence.globalRange.length
            if localStart >= sentStart && localStart < sentEnd {
                return sentence
            }
        }
        // 命中段落首部（当前朗读可能落在段首空白/过长句），回退到该段首句。
        return sentences[list[0]]
    }
}

/// 可朗读文本分词映射器（纯逻辑，可单测）。
public enum ReadAloudMapper {

    /// 句子结束符（中英文句号/问号/感叹号/分号）。
    private static let terminators: Set<Character> = ["。", "！", "？", "．", ".", "!", "?", "；", ";"]

    /// 把整章文本切分为朗读段落与句子。
    public static func segments(for text: String) -> ReadAloudSegments {
        let ns = text as NSString
        let length = ns.length

        // 1. 按 \n 拆原始段落，记录每段的原始区间。
        var rawParagraphs: [(start: Int, text: String)] = []
        var segStart = 0
        var i = 0
        while i < length {
            if ns.character(at: i) == 0x0A { // '\n'
                rawParagraphs.append((segStart, ns.substring(with: NSRange(location: segStart, length: i - segStart))))
                segStart = i + 1
            }
            i += 1
        }
        rawParagraphs.append((segStart, ns.substring(with: NSRange(location: segStart, length: length - segStart))))

        // 2. 逐段：去除首尾空白（与 TtsViewModel.speak 一致），空的丢弃；再按句切分。
        var paragraphs: [String] = []
        var paragraphOffsets: [Int] = []
        var sentences: [ReadAloudSentence] = []
        var paragraphSentenceIndices: [[Int]] = []
        var paragraphIndex = 0

        for raw in rawParagraphs {
            let trimmed = raw.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            // 段内首尾空白长度：通过 range(of:) 取 trimmed 在 raw.text 中的位置。
            let trimmedRange = (raw.text as NSString).range(of: trimmed)
            let paragraphOffset = raw.start + trimmedRange.location
            let paragraphNS = trimmed as NSString

            paragraphs.append(trimmed)
            paragraphOffsets.append(paragraphOffset)

            var paragraphSentences: [Int] = []
            for (localRange, sentenceText) in splitSentences(trimmed) {
                let global = NSRange(location: paragraphOffset + localRange.location, length: localRange.length)
                let idx = sentences.count
                sentences.append(ReadAloudSentence(
                    paragraphIndex: paragraphIndex,
                    globalRange: global,
                    text: sentenceText
                ))
                paragraphSentences.append(idx)
            }
            // 段内无句子结束符时至少保留一整段（作为单个“句”）。
            if paragraphSentences.isEmpty {
                let global = NSRange(location: paragraphOffset, length: paragraphNS.length)
                let idx = sentences.count
                sentences.append(ReadAloudSentence(
                    paragraphIndex: paragraphIndex,
                    globalRange: global,
                    text: trimmed
                ))
                paragraphSentences.append(idx)
            }
            paragraphSentenceIndices.append(paragraphSentences)
            paragraphIndex += 1
        }

        return ReadAloudSegments(
            paragraphs: paragraphs,
            paragraphOffsets: paragraphOffsets,
            sentences: sentences,
            paragraphSentenceIndices: paragraphSentenceIndices
        )
    }

    /// 把一段文本切成句，返回「段内 UTF-16 范围 + 文本」。句子含结束符（及紧跟的空白）。
    ///
    /// 安全说明（P0 修复）：不再用 `NSString.character(at:) + UnicodeScalar(..)!` 逐 UTF-16 单元取值——
    /// 那会对代理对（emoji/补充平面字符）返回孤立的高代理 → `UnicodeScalar` 为 nil → 强解包崩溃。
    /// 改按「组合字符序列」（`rangeOfComposedCharacterSequence(at:)`）前进，序列长度即其 UTF-16 长度，
    /// 因此句子范围仍保持 UTF-16 偏移语义（供全文映射 / 页内高亮用）。
    static func splitSentences(_ paragraph: String) -> [(range: NSRange, text: String)] {
        let ns = paragraph as NSString
        let length = ns.length
        var result: [(range: NSRange, text: String)] = []
        var sentStart = 0
        var i = 0
        while i < length {
            // 取 UTF-16 位置 i 处的组合字符序列（代理对/组合标记作为一个整体）。
            let seqRange = ns.rangeOfComposedCharacterSequence(at: i)
            let seq = ns.substring(with: seqRange)
            let ch = Character(seq)
            if terminators.contains(ch) {
                // 包含结束符及其后连续空白。
                var j = NSMaxRange(seqRange)
                while j < length {
                    let c = ns.character(at: j)
                    if c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D { j += 1 } else { break }
                }
                let r = NSRange(location: sentStart, length: j - sentStart)
                result.append((r, ns.substring(with: r)))
                sentStart = j
                i = j
            } else {
                i = NSMaxRange(seqRange)
            }
        }
        if sentStart < length {
            let r = NSRange(location: sentStart, length: length - sentStart)
            result.append((r, ns.substring(with: r)))
        }
        return result
    }
}
