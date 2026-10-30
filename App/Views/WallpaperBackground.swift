import SwiftUI
import UIKit

/// App 全局壁纸背景层（4.2）：在 RootTabView 的 ZStack 底层渲染。
/// 有壁纸时铺满并模糊（模糊强度读取 `wallpaper_blur`），无壁纸时透明。
struct WallpaperBackground: View {
    @ObservedObject private var store = WallpaperStore.shared
    @AppStorage("wallpaper_blur") private var blur = 6.0

    var body: some View {
        Group {
            if let image = store.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: blur)
            } else {
                Color.clear
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
