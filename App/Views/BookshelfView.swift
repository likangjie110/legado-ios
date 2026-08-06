import SwiftUI
import LegadoCore

/// 书架占位页（P0）。P2 接入 flowBooks() 响应式数据与分组位掩码。
struct BookshelfView: View {
    var body: some View {
        NavigationStack {
            PlaceholderView(
                title: "书架",
                systemImage: "books.vertical",
                message: "P2 阶段接入书籍数据（GRDB flowBooks）"
            )
            .navigationTitle("书架")
        }
    }
}

/// iOS 16 兼容的空态占位视图（ContentUnavailableView 需 iOS 17+）。
struct PlaceholderView: View {
    let title: String
    let systemImage: String
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 52))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.title2)
                .fontWeight(.semibold)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
