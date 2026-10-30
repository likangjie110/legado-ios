import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// 二维码生成工具（CoreImage 实现）。
/// 供书源管理「二维码分享」生成二维码图片（B15）。
enum QRCode {
    /// 用 CoreImage 把文本生成二维码 UIImage。
    /// - 校验：文本非空、CIFilter 可设置、渲染成功；任一失败返回 nil。
    static func image(from text: String, scale: CGFloat = 8) -> UIImage? {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return nil }

        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(content.utf8)
        filter.correctionLevel = "M"
        guard let outputImage = filter.outputImage else { return nil }

        let scaled = outputImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
