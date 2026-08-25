import SwiftUI
import UIKit

/// 壁纸存储（4.2 最小可用版）：
/// 从相册选图后把 JPEG 拷贝到 Documents/`wallpaper.jpg`，路径存 UserDefaults（`wallpaper_path`），
/// 启动时经 `loadImage()` 读取。模糊强度存 `wallpaper_blur`（0...30）。
/// 使用 `@MainActor` 单例，`@Published image` 供根视图与设置中心观察即时刷新。
@MainActor
final class WallpaperStore: ObservableObject {
    static let shared = WallpaperStore()

    /// 当前壁纸图（nil 表示未设置）。设置/清除后即时更新。
    @Published private(set) var image: UIImage?

    let pathKey = "wallpaper_path"
    let fileName = "wallpaper.jpg"

    private init() {
        image = Self.loadImageFromDisk(fileName: fileName)
    }

    /// 壁纸文件在 Documents 中的 URL（不存在文件时仍能算出路径）。
    static func wallpaperURL(fileName: String = "wallpaper.jpg") -> URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent(fileName)
    }

    /// 从磁盘加载壁纸图（无文件返回 nil）。
    private static func loadImageFromDisk(fileName: String) -> UIImage? {
        guard let url = wallpaperURL(fileName: fileName),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    /// 保存选中的图片：写 JPEG 到 Documents + 记录路径 + 更新 `@Published image`。
    /// 失败（无法编码/写入）返回 nil，调用方可提示。
    @discardableResult
    func save(image: UIImage) -> Bool {
        guard let data = image.jpegData(compressionQuality: 0.85),
              let url = Self.wallpaperURL(fileName: fileName) else { return false }
        do {
            try data.write(to: url)
            UserDefaults.standard.set(url.path, forKey: pathKey)
            self.image = image
            return true
        } catch {
            return false
        }
    }

    /// 清除壁纸：删除文件 + 清空路径。
    func clear() {
        if let url = Self.wallpaperURL(fileName: fileName) {
            try? FileManager.default.removeItem(at: url)
        }
        UserDefaults.standard.removeObject(forKey: pathKey)
        image = nil
    }
}
