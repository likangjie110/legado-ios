import SwiftUI

/// Chapter loading, failure, and empty states shown before reader content is available.
struct ReaderLoadStateView: View {
    let isLoading: Bool
    let error: String?
    let isOnShelf: Bool
    let onRetry: () -> Void
    let onAddToShelf: () -> Void

    var body: some View {
        if isLoading {
            VStack(spacing: 10) {
                ProgressView("加载章节…")
            }
        } else if let error {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.title)
                    .foregroundStyle(.secondary)
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Text("可能原因：书源无法访问、目录规则不完整或网络异常。可将书籍加入书架，稍后在书架上重试。")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                HStack(spacing: 12) {
                    Button("重试", action: onRetry)
                        .buttonStyle(.borderedProminent)
                    if !isOnShelf {
                        Button("加入书架", action: onAddToShelf)
                            .buttonStyle(.bordered)
                    }
                }
            }
        } else {
            PlaceholderView(
                title: String(localized: "暂无章节"),
                systemImage: "list.bullet",
                message: String(localized: "无法获取目录")
            )
            .overlay(alignment: .bottom) {
                VStack(spacing: 8) {
                    if !isOnShelf {
                        Button("加入书架", action: onAddToShelf)
                            .buttonStyle(.bordered)
                    }
                    Button("重新加载", action: onRetry)
                        .buttonStyle(.bordered)
                }
                .padding(.bottom, 32)
            }
        }
    }
}
