import Testing
import Foundation
@testable import LegadoCore

@Suite(.serialized)
struct DanmakuParserTests {

    @Test func parsesBilibiliScrollAndFixedModes() {
        let xml = """
        <i>
          <d p="12.5,1,25,16777215,1700000000,0,0,1">右向左</d>
          <d p="30.0,6,25,255,1700000001,0,0,2">左向右</d>
          <d p="5.2,5,25,16711680,1700000002,0,0,3">顶部</d>
          <d p="7.8,4,25,65280,1700000003,0,0,4">底部</d>
        </i>
        """
        let entries = DanmakuParser.parse(xml)
        #expect(entries.count == 4)
        #expect(entries[0].mode == 1)
        #expect(entries[0].time == 12.5)
        #expect(entries[0].text == "右向左")
        #expect(entries[0].colorHex == "#FFFFFF")
        #expect(entries[1].mode == 6)
        #expect(entries[1].time == 30.0)
        #expect(entries[1].text == "左向右")
        #expect(entries[1].colorHex == "#0000FF")
        #expect(entries[2].mode == 5)
        #expect(entries[2].time == 5.2)
        #expect(entries[2].text == "顶部")
        #expect(entries[2].colorHex == "#FF0000")
        #expect(entries[3].mode == 4)
        #expect(entries[3].time == 7.8)
        #expect(entries[3].text == "底部")
        #expect(entries[3].colorHex == "#00FF00")
    }

    @Test func parsesBilibiliWithoutColorDefaultsNil() {
        // p 属性只有 2 项（time,mode）时 colorHex 为 nil
        let xml = """
        <i>
          <d p="3.0,1">无颜色</d>
        </i>
        """
        let entries = DanmakuParser.parse(xml)
        #expect(entries.count == 1)
        #expect(entries[0].mode == 1)
        #expect(entries[0].time == 3.0)
        #expect(entries[0].text == "无颜色")
        #expect(entries[0].colorHex == nil)
    }

    @Test func parsesDPlayerJSON() {
        let json = """
        [
          {"time":1.5,"text":"right弹幕","color":16777215,"type":"right"},
          {"time":2.5,"text":"top弹幕","color":"#FF0000","type":"top"},
          {"time":3.5,"text":"bottom弹幕","color":65280,"type":"bottom"},
          {"time":4.5,"text":"left弹幕","type":"left"}
        ]
        """
        let entries = DanmakuParser.parse(json)
        #expect(entries.count == 4)
        #expect(entries[0].mode == 1)
        #expect(entries[0].time == 1.5)
        #expect(entries[0].text == "right弹幕")
        #expect(entries[0].colorHex == "#FFFFFF")
        #expect(entries[1].mode == 5)
        #expect(entries[1].text == "top弹幕")
        #expect(entries[1].colorHex == "#FF0000")
        #expect(entries[2].mode == 4)
        #expect(entries[2].text == "bottom弹幕")
        #expect(entries[2].colorHex == "#00FF00")
        #expect(entries[3].mode == 6)
        #expect(entries[3].text == "left弹幕")
        #expect(entries[3].colorHex == nil)
    }

    @Test func malformedInputReturnsEmptyOrSkips() {
        // 空串/非 XML 非 JSON
        #expect(DanmakuParser.parse("").isEmpty)
        #expect(DanmakuParser.parse("   \n").isEmpty)
        // 无效 JSON / 非数组 JSON
        #expect(DanmakuParser.parse("not json at all").isEmpty)
        #expect(DanmakuParser.parse("{\"a\":1}").isEmpty)

        // XML 中缺 p 属性的 <d> 跳过，非 <d> 元素忽略
        let malformedXML = """
        <i>
          <d>无p属性</d>
          <notad>
            <d p="1.0,1">正常</d>
          </notad>
        </i>
        """
        let entries = DanmakuParser.parse(malformedXML)
        #expect(entries.count == 1)
        #expect(entries[0].text == "正常")
    }

    @Test func ignoresInvalidTimeAndMode() {
        // 非法时间/模式 → 该条跳过
        let xml = """
        <i>
          <d p="abc,1">非法时间</d>
          <d p="1.0,xyz">非法模式</d>
          <d p="2.0,1">合法</d>
        </i>
        """
        let entries = DanmakuParser.parse(xml)
        #expect(entries.count == 1)
        #expect(entries[0].text == "合法")
        #expect(entries[0].time == 2.0)
    }

    @Test func decodesXmlEntitiesInText() {
        // 文本中的 XML 实体应被解码（&amp; → &，&lt; → <）
        let xml = """
        <i>
          <d p="1.0,1">A&amp;B &lt;tag&gt;</d>
        </i>
        """
        let entries = DanmakuParser.parse(xml)
        #expect(entries.count == 1)
        #expect(entries[0].text == "A&B <tag>")
    }

    @Test func hexColorConvertsDecimal() {
        #expect(DanmakuParser.hexColor(0) == "#000000")
        #expect(DanmakuParser.hexColor(16777215) == "#FFFFFF")
        #expect(DanmakuParser.hexColor(255) == "#0000FF")
        #expect(DanmakuParser.hexColor(16711680) == "#FF0000")
    }
}
