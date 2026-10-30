import UIKit
import CoreImage
import LegadoCore

/// B9：漫画色彩滤镜 UIKit 桥接。`UIImage` 仅 iOS 可用，故放在 App target；
/// 核心逻辑在 `Sources/LegadoCore/Reader/ComicFilter.swift`（CGImage，可 mac 单测）。
extension ComicFilter {
    /// 应用色彩滤镜。`mode`: 0=正常 1=灰度 2=EInk 3=护眼；失败回退原图。
    static func apply(_ image: UIImage, mode: Int) -> UIImage {
        guard mode != 0, let cg = image.cgImage else { return image }
        guard let result = ComicFilter.apply(cg, mode: mode) else { return image }
        // 保留原图 scale / orientation，避免非 1x 图或带 EXIF 方向图错向/错尺寸
        return UIImage(cgImage: result, scale: image.scale, orientation: image.imageOrientation)
    }
}
