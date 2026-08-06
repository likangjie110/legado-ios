import SwiftUI

/// “我的”占位页（P4+ 接入书源管理、TTS、备份等设置项）。
struct SettingsView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("阅读") {
                    NavigationLink {
                        ReaderView(title: "阅读器演示", content: Self.demoContent)
                    } label: {
                        Label("阅读器演示（P3）", systemImage: "book")
                    }
                }
                Section("数据") {
                    Label("书源管理（P2）", systemImage: "list.bullet.rectangle")
                    Label("TTS 设置（P4）", systemImage: "speaker.wave.2")
                    Label("备份与恢复（P5）", systemImage: "arrow.triangle.2.circlepath")
                }
                Section("关于") {
                    Label("Legado for iOS", systemImage: "book")
                    Text("由 legado-E 改造 · GPL-3.0")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("我的")
        }
    }

    /// 演示文本（P3 阅读器占位；正式接入书架书籍后移除）
    private static let demoContent = """
    第一章 缘起

    山风拂过峰顶，少年负手而立，望着远方的云海出神。
    这是故事的开始，也是所有命运的起点。
    没有人知道，这一眼望出去的，是怎样的波澜壮阔。

    他缓缓开口，声音在山谷间回荡："既已至此，便再无退路。"

    第二章 相遇

    城中烟雨朦胧，青石板上倒映着两道人影。
    她撑伞而立，衣袂飘飘，轻声说道："你终于来了。"
    少年怔了怔，随即笑了："让姑娘久等了。"

    雨水顺着伞沿滑落，在地上溅起细碎的水花。
    这一幕，许多年后仍会在两人的记忆中反复浮现。

    第三章 抉择

    灯下，一卷残破的古籍摊开。
    "此去凶险，你可想清楚了？"老者沉声道。
    少年合上书卷，目光坚定："想清楚了。"

    窗外夜色如墨，远处传来更鼓声。
    他推开木门，踏入了那片未知的黑暗之中。
    前路茫茫，但他知道，有些路，非走不可。

    —— 全文完 ——
    """
}
