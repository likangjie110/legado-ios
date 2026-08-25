import Foundation
import Testing
@testable import LegadoCore

@Suite("ReadAloudMapper")
struct ReadAloudMapperTests {

    @Test("段落切分与偏移")
    func paragraphs() {
        let text = "第一句。第二句！\n\n第三段？第四段。\n末段"
        let segs = ReadAloudMapper.segments(for: text)
        // 三个段落（空段被丢弃）
        #expect(segs.paragraphs == ["第一句。第二句！", "第三段？第四段。", "末段"])
        // 每段在整章中的起始偏移
        let nsLen = (text as NSString).length
        #expect(segs.paragraphOffsets.count == 3)
        // 第一段从 0 开始
        #expect(segs.paragraphOffsets[0] == 0)
        // 第二段在 "\n\n" 之后
        #expect(segs.paragraphOffsets[1] == ("第一句。第二句！" as NSString).length + 2)
        // 最后一段偏移不超过全文
        #expect(segs.paragraphOffsets[2] < nsLen)
    }

    @Test("句子切分（中英文结束符）")
    func sentences() {
        let segs = ReadAloudMapper.segments(for: "你好。world! 结束")
        #expect(segs.paragraphs == ["你好。world! 结束"])
        // 三个句子
        #expect(segs.sentences.count == 3)
        #expect(segs.sentences[0].text == "你好。")
        #expect(segs.sentences[1].text == "world! ")
        #expect(segs.sentences[2].text == "结束")
        // 全局范围连续且递增
        #expect(segs.sentences[0].globalRange.location == 0)
        #expect(segs.sentences[1].globalRange.location == segs.sentences[0].globalRange.length)
        #expect(segs.sentences[2].globalRange.location == segs.sentences[1].globalRange.location + segs.sentences[1].globalRange.length)
    }

    @Test("段内范围映射到句子")
    func sentenceMapping() {
        let segs = ReadAloudMapper.segments(for: "甲句。乙句。")
        // 段内范围落在第一句
        let s0 = segs.sentence(forParagraph: 0, rangeInParagraph: NSRange(location: 0, length: 1))
        #expect(s0?.text == "甲句。")
        // 落在第二句
        let s1 = segs.sentence(forParagraph: 0, rangeInParagraph: NSRange(location: 3, length: 1))
        #expect(s1?.text == "乙句。")
    }

    @Test("段首范围回退到首句")
    func sentenceFallback() {
        let segs = ReadAloudMapper.segments(for: "甲句。乙句。")
        // 段首（例如发音落在段首，范围起点为 0 但可能未命中句边界）回退首句
        let s = segs.sentence(forParagraph: 0, rangeInParagraph: NSRange(location: 0, length: 2))
        #expect(s?.text == "甲句。")
    }

    @Test("越界段落返回 nil")
    func outOfRange() {
        let segs = ReadAloudMapper.segments(for: "甲句。")
        #expect(segs.sentence(forParagraph: 5, rangeInParagraph: NSRange(location: 0, length: 1)) == nil)
        #expect(segs.paragraphGlobalRange(5) == nil)
    }

    @Test("段级全局范围")
    func paragraphGlobalRange() {
        let segs = ReadAloudMapper.segments(for: "第一段。\n第二段。")
        let r = segs.paragraphGlobalRange(1)
        let expected = NSRange(location: ("第一段。" as NSString).length + 1, length: ("第二段。" as NSString).length)
        #expect(r == expected)
    }

    @Test("把段内范围换算为全局范围")
    func globalRangeConversion() {
        let segs = ReadAloudMapper.segments(for: "第一段。\n第二段。")
        let paraOffset = segs.paragraphOffsets[1]
        let g = segs.globalRange(forParagraph: 1, rangeInParagraph: NSRange(location: 0, length: 3))
        #expect(g?.location == paraOffset)
        #expect(g?.length == 3)
    }
}
