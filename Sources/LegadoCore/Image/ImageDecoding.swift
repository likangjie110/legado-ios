import Foundation
import CoreGraphics

/// 远程图片解码策略（P0-1 降采样）：纯函数，便于单测。
/// App 层 `RemoteImageCache` 据此计算缩略图边长。
public enum ImageDecoding {

    /// 目标缩略图最大边长：视图尺寸 × scale 的 2 倍（兼顾清晰度与内存；
    /// 2× 为用户在 1x-3x 屏幕上浏览时的常见视觉上限）。
    /// - Parameter viewPointSize: 视图点尺寸（如屏幕 bounds）。
    /// - Parameter scale: 屏幕 scale（1/2/3）。
    /// - Returns: 最大边长（>= 1）；输入非法返回 1（不放大原始图，按原尺寸解码）。
    public static func maxPixelDimension(forViewPointSize viewPointSize: CGSize, scale: CGFloat) -> CGFloat {
        let s = max(viewPointSize.width, viewPointSize.height) * scale * 2
        return s > 1 ? ceil(s) : 1
    }

    /// 图片像素字节数（NSCache cost 依据；含 scale 因子）。
    public static func byteCount(of size: CGSize, scale: CGFloat) -> Int {
        let w = max(size.width * scale, 1)
        let h = max(size.height * scale, 1)
        return Int(w * h * 4)
    }

    /// 缓存字节上限：128MB 与 设备物理内存 1/4 的较小值。
    public static func costLimit(physicalMemory: UInt64) -> Int {
        let deviceQuarter = Int(physicalMemory / 4)
        return min(128 * 1024 * 1024, deviceQuarter)
    }
}
