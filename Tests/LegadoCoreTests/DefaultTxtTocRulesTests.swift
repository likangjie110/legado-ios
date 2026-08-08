import Testing
import Foundation
@testable import LegadoCore

/// 默认 TXT 目录规则（内置默认规则解析中英文章节；启发式要求章节间隔 >1000 字）
struct DefaultTxtTocRulesTests {

    private func defaultRules() -> [TxtTocRule] {
        DefaultData.defaultTxtTocRules.enumerated().map { i, item in
            var rule = TxtTocRule()
            rule.id = Int64(i)
            rule.name = item.name
            rule.rule = item.rule
            rule.enable = true
            rule.serialNumber = Int64(i)
            return rule
        }
    }

    /// 生成章节间填充（>1000 字，符合真实书籍比例）
    private func padded(_ chapters: [(title: String, body: String)]) -> String {
        let filler = String(repeating: "内容填充……", count: 300) // 约 1500 字
        var lines: [String] = []
        for (i, ch) in chapters.enumerated() {
            if i > 0 { lines.append(filler) }
            lines.append(ch.title)
            lines.append(ch.body)
        }
        return lines.joined(separator: "\n")
    }

    @Test func parsesChineseChapters() {
        let text = padded([
            ("第一章 起点", "夜已深。"),
            ("第二章 石村", "群山万壑。"),
            ("第一百零三章 终章", "完。"),
        ])
        let chapters = TxtParser.parse(text: text, rules: defaultRules())
        #expect(chapters.count == 3)
        #expect(chapters[0].title.contains("第一章"))
        #expect(chapters[1].title.contains("第二章"))
        #expect(chapters[2].title.contains("第一百零三章"))
    }

    @Test func parsesEnglishChapters() {
        // Gutenberg 风格（此前验收仅解析 1 章）
        let text = padded([
            ("CHAPTER I. DOWN THE RABBIT-HOLE", "Alice was beginning to get very tired."),
            ("CHAPTER II. THE POOL OF TEARS", "Curiouser and curiouser!"),
        ])
        let chapters = TxtParser.parse(text: text, rules: defaultRules())
        #expect(chapters.count == 2)
        #expect(chapters[0].title.contains("CHAPTER I"))
        #expect(chapters[1].title.contains("CHAPTER II"))
    }

    @Test func parsesBracketChapters() {
        let text = padded([
            ("【一章】", "text one"),
            ("【二章】", "text two"),
        ])
        let chapters = TxtParser.parse(text: text, rules: defaultRules())
        #expect(chapters.count == 2)
    }
}
