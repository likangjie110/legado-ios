import SwiftUI

/// 发现占位页（P2 接入书源 Explore 规则）。
struct ExploreView: View {
    var body: some View {
        NavigationStack {
            PlaceholderView(
                title: "发现",
                systemImage: "safari",
                message: "P2 阶段接入书源发现规则"
            )
            .navigationTitle("发现")
        }
    }
}
