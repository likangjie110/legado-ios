import SwiftUI

/// 下载全书期间显示的进度遮罩。
struct ReaderDownloadProgressOverlay: View {
    let progress: (done: Int, total: Int)?

    var body: some View {
        if let progress {
            ZStack {
                Color.black.opacity(0.35).ignoresSafeArea()
                VStack(spacing: 12) {
                    ProgressView("下载 \(progress.done)/\(progress.total) 章")
                        .tint(.white)
                    Text("已跳过已缓存章节")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.8))
                }
                .padding(24)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
    }
}

/// 查词 sheet 的 Identifiable 包装。
struct LookupWordEntry: Identifiable, Equatable {
    let id = UUID()
    let word: String
}
