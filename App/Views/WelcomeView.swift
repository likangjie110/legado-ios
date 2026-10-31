import LegadoCore
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WebKit

// MARK: - 欢迎页（等价 Android WelcomeActivity）

/// 首次启动欢迎页
struct WelcomeView: View {
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "books.vertical.fill")
                .font(.system(size: 64))
                .foregroundStyle(Color.accentColor)
            Text("欢迎使用 Legado")
                .font(.largeTitle)
                .bold()
            Text("开源阅读器：书源搜索、发现、本地 TXT/EPUB、RSS 订阅、TTS 朗读、WebDAV 备份。\n在「我的 → 书源管理」导入书源即可开始使用。")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Spacer()
            Button("开始使用") { onDone() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.bottom, 40)
        }
    }
}
