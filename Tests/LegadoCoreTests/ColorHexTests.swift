import Testing
import Foundation
@testable import LegadoCore

/// HEX 颜色解析（ColorHex）
struct ColorHexTests {

    @Test func parsesWithHash() {
        let c = ColorHex.parse("#FF8000")
        #expect(c != nil)
        #expect(abs(c!.r - 1.0) < 0.001)
        #expect(abs(c!.g - 128.0 / 255.0) < 0.001)
        #expect(c!.b == 0)
    }

    @Test func parsesWithoutHash() {
        let c = ColorHex.parse("0000FF")
        #expect(c != nil)
        #expect(c!.r == 0)
        #expect(c!.g == 0)
        #expect(abs(c!.b - 1.0) < 0.001)
    }

    @Test func parsesBlackAndWhite() {
        #expect(ColorHex.parse("#000000").map { $0.r + $0.g + $0.b } == 0)
        let white = ColorHex.parse("#FFFFFF")
        #expect(white.map { $0.r + $0.g + $0.b } == 3)
    }

    @Test func trimsWhitespace() {
        let c = ColorHex.parse("  #336699  ")
        #expect(c != nil)
        #expect(abs(c!.r - 0x33 / 255.0) < 0.001)
    }

    @Test func invalidInputs() {
        #expect(ColorHex.parse("") == nil)
        #expect(ColorHex.parse("#FFF") == nil)   // 3 位不支持
        #expect(ColorHex.parse("#GGGGGG") == nil)
        #expect(ColorHex.parse("12345") == nil)  // 5 位
        #expect(ColorHex.parse("#1234567") == nil) // 7 位
    }

    @Test func parsesAllLetterHex() {
        let c = ColorHex.parse("#ABCDEF")
        #expect(c != nil)
        #expect(abs(c!.r - 0xAB / 255.0) < 0.001)
        #expect(abs(c!.g - 0xCD / 255.0) < 0.001)
        #expect(abs(c!.b - 0xEF / 255.0) < 0.001)
    }
}
