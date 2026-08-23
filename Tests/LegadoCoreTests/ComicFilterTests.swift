import Testing
import CoreGraphics
@testable import LegadoCore

/// B9：漫画色彩滤镜（ComicFilter）单测 —— 在 macOS 上经 `swift test --filter ComicFilter` 运行。
struct ComicFilterTests {

    @Test func modeZeroReturnsOriginal() {
        let image = makeTestImage()
        let result = ComicFilter.apply(image, mode: 0)
        #expect(result === image)          // mode 0 应返回原图（同一引用）
        #expect(result?.width == image.width)
        #expect(result?.height == image.height)
    }

    @Test func modeOneNonEmptySameSize() {
        let image = makeTestImage()
        let result = ComicFilter.apply(image, mode: 1)
        #expect(result != nil)
        #expect(result!.width == image.width)
        #expect(result!.height == image.height)
    }

    @Test func allModesSucceedAndPreserveSize() {
        let image = makeTestImage()
        for mode in 1...3 {
            let result = ComicFilter.apply(image, mode: mode)
            #expect(result != nil)
            #expect(result!.width == image.width)
            #expect(result!.height == image.height)
        }
    }

    @Test func unknownModeReturnsOriginal() {
        let image = makeTestImage()
        let result = ComicFilter.apply(image, mode: 99)
        #expect(result === image)          // 未识别模式回退原图
    }

    @Test func blankInputDoesNotThrow() {
        let image = makeTestImage(alpha: 0)
        for mode in 0...3 {
            let result = ComicFilter.apply(image, mode: mode)
            #expect(result != nil)
        }
    }

    /// 生成一张单色 RGBA 测试图（4x4），确保滤镜可处理、尺寸可断言。
    private func makeTestImage(alpha: CGFloat = 1.0) -> CGImage {
        let width = 4, height = 4
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            preconditionFailure("CGContext 创建失败")
        }
        ctx.setFillColor(CGColor(red: 0.8, green: 0.5, blue: 0.2, alpha: alpha))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }
}
