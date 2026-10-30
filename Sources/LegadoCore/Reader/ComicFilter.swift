import CoreImage
import CoreGraphics

/// B9：漫画色彩滤镜核心逻辑（跨平台，仅依赖 CoreImage/CoreGraphics，可在 macOS 上单测）。
///
/// 说明：UIKit 的 `UIImage` 在 macOS 上不可用，故本文件以 `CGImage` 为输入输出；
/// `UIImage` 桥接（`ComicFilter.apply(_:UIImage, mode:)`）放在 App target（见
/// `App/Views/Media/ComicFilter.swift`），仅 iOS 可编译。
public enum ComicFilter {
    /// 共享 `CIContext`：`apply` 每图调用频繁，避免重复创建（创建代价高）。
    private static let context = CIContext()

    /// 应用色彩滤镜。`mode`: 0=正常 1=灰度 2=EInk(高对比黑白) 3=护眼。
    /// 失败或不识别模式时返回原图。
    public static func apply(_ image: CGImage, mode: Int) -> CGImage? {
        guard mode != 0 else { return image }

        let ci = CIImage(cgImage: image)
        let filter: CIFilter?
        switch mode {
        case 1:
            filter = CIFilter(name: "CIPhotoEffectMono")
        case 2:
            filter = CIFilter(name: "CIPhotoEffectNoir")
        case 3:
            let cc = CIFilter(name: "CIColorControls")
            // 护眼：降低饱和、轻微压暗、稍增对比，避免高亮刺眼，且与灰度/Noir 明显区分
            cc?.setValue(0.5, forKey: "inputSaturation")
            cc?.setValue(-0.06, forKey: "inputBrightness")
            cc?.setValue(1.05, forKey: "inputContrast")
            filter = cc
        default:
            return image
        }

        filter?.setValue(ci, forKey: "inputImage")
        guard let output = filter?.outputImage else { return image }
        guard let cg = Self.context.createCGImage(output, from: ci.extent) else { return image }
        return cg
    }
}
