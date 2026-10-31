import LegadoCore
import SwiftUI

/// 点击动作的界面名称（本地化 key 使用中文原文，缺失译文时回退为中文）。
enum ReaderTapActionLabels {
    static func title(_ action: ReaderTapAction) -> String {
        switch action {
        case .prevPage: return String(localized: "上一页")
        case .nextPage: return String(localized: "下一页")
        case .prevChapter: return String(localized: "上一章")
        case .nextChapter: return String(localized: "下一章")
        case .toggleMenu: return String(localized: "菜单")
        case .openTOC: return String(localized: "目录")
        case .toggleBookmark: return String(localized: "书签")
        case .toggleTTS: return String(localized: "听书")
        case .toggleAutoPage: return String(localized: "自动翻页")
        case .openSettings: return String(localized: "阅读设置")
        case .toggleChineseMode: return String(localized: "繁简转换")
        case .toggleTheme: return String(localized: "切换主题")
        case .toggleProgressMode: return String(localized: "进度模式")
        case .changeSource: return String(localized: "换源")
        case .none: return String(localized: "无操作")
        }
    }
}

/// 九宫格点击动作编辑器：3×3 每格独立选择动作（对齐 Android 自定义点击区域）。
struct ReaderTapActionsEditor: View {
    let actions: ReaderTapActions
    let onChange: (ReaderTapActions) -> Void

    var body: some View {
        VStack(spacing: 6) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { column in
                        Menu {
                            ForEach(ReaderTapAction.allCases, id: \.self) { action in
                                Button {
                                    onChange(actions.replacing(row: row, column: column, with: action))
                                } label: {
                                    if actions.action(row: row, column: column) == action {
                                        Label(ReaderTapActionLabels.title(action), systemImage: "checkmark")
                                    } else {
                                        Text(ReaderTapActionLabels.title(action))
                                    }
                                }
                            }
                        } label: {
                            Text(ReaderTapActionLabels.title(actions.action(row: row, column: column)))
                                .font(.caption2)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity, minHeight: 34)
                                .background(
                                    Color.accentColor.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                        }
                        .accessibilityLabel(
                            String(
                                localized:
                                    "第 \(row + 1) 行第 \(column + 1) 列：\(ReaderTapActionLabels.title(actions.action(row: row, column: column)))"
                            )
                        )
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}
