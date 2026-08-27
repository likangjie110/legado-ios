import Testing
import Foundation
import CoreGraphics
@testable import LegadoCore

/// 图片降采样策略（P0-1）：纯函数边界
struct ImageDecodingTests {

    @Test func maxPixelDimension() {
        // 屏幕 390×844 @2x → 最大边 844×2×2 = 3376
        #expect(ImageDecoding.maxPixelDimension(forViewPointSize: CGSize(width: 390, height: 844), scale: 2) == 3376)
        // 3x 屏幕
        #expect(ImageDecoding.maxPixelDimension(forViewPointSize: CGSize(width: 390, height: 844), scale: 3) == 5064)
        // 非法输入 -> 1（按原图解码，不放大）
        #expect(ImageDecoding.maxPixelDimension(forViewPointSize: .zero, scale: 1) == 1)
        #expect(ImageDecoding.maxPixelDimension(forViewPointSize: CGSize(width: 100, height: 100), scale: 0) == 1)
        // 极小输入不放大
        #expect(ImageDecoding.maxPixelDimension(forViewPointSize: CGSize(width: 0.1, height: 0.1), scale: 1) == 1)
    }

    @Test func byteCount() {
        // 1080×1620 @1x RGBA = 6,998,400
        #expect(ImageDecoding.byteCount(of: CGSize(width: 1080, height: 1620), scale: 1) == 1080 * 1620 * 4)
        // @2x：cost 按像素算
        #expect(ImageDecoding.byteCount(of: CGSize(width: 100, height: 100), scale: 2) == 200 * 200 * 4)
        // 非法尺寸按最小 1 计算，不崩溃
        #expect(ImageDecoding.byteCount(of: .zero, scale: 1) == 4)
    }

    @Test func costLimit() {
        // 128MB 上限在 4GB 设备上生效（1/4 = 1GB > 128MB）
        #expect(ImageDecoding.costLimit(physicalMemory: 4_294_967_296) == 128 * 1024 * 1024)
        // 512MB 设备 → 1/4=128MB 恰好
        #expect(ImageDecoding.costLimit(physicalMemory: 536_870_912) == 128 * 1024 * 1024)
        // 128MB 设备 → 1/4 = 32MB
        #expect(ImageDecoding.costLimit(physicalMemory: 134_217_728) == 32 * 1024 * 1024)
    }
}
