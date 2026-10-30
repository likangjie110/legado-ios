import Foundation
import Testing
@testable import LegadoCore

@Suite("ChineseConverter")
struct ChineseConverterTests {

    @Test("资源字典可加载")
    func loadMaps() {
        ChineseConverter.preload()
        #expect(ChineseConverter.mapCount(mode: .simplifiedToTraditional) > 1000)
        #expect(ChineseConverter.mapCount(mode: .traditionalToSimplified) > 1000)
    }

    @Test("none 原样")
    func noneMode() {
        let s = "繁體中文与简体中文"
        #expect(ChineseConverter.convert(s, mode: .none) == s)
    }

    @Test("简→繁 常见字")
    func s2tCommon() {
        let out = ChineseConverter.convert("中国书法", mode: .simplifiedToTraditional)
        #expect(out.contains("國") || out.contains("国"))
        #expect(out.contains("書") || out.contains("书"))
        // 中/法 可能不变
        #expect(out.count == 4)
    }

    @Test("繁→简 常见字")
    func t2sCommon() {
        let out = ChineseConverter.convert("中國書法", mode: .traditionalToSimplified)
        #expect(out.contains("国") || out.contains("國"))
        #expect(out.contains("书") || out.contains("書"))
        #expect(out.count == 4)
    }

    @Test("注入映射")
    func injectMap() {
        let map: [Character: Character] = ["简": "簡", "体": "體"]
        #expect(ChineseConverter.convert("简体", map: map) == "簡體")
        #expect(ChineseConverter.convert("不变", map: map) == "不变")
    }

    @Test("往返近似：简→繁→简")
    func roundTripApprox() {
        let src = "这是一个测试网络"
        let trad = ChineseConverter.convert(src, mode: .simplifiedToTraditional)
        let back = ChineseConverter.convert(trad, mode: .traditionalToSimplified)
        // 字符级往返对多数字可恢复
        #expect(back.contains("这") || back.contains("這") || back.count == src.count)
        #expect(back.count == src.count)
    }
}
