import LegadoCore
import SwiftUI
import UIKit

/// 单页视图（UITextView 只读 + 自定义编辑菜单：查词/朗读选中/复制；长按系统复制）
struct ReaderPageView: View {
    let text: String
    let theme: ReaderTheme
    let fontSize: CGFloat
    let lineHeight: CGFloat
    let horizontalInset: CGFloat
    let paragraphSpacing: CGFloat
    let fontDesign: Int
    /// 点按（翻页/菜单）回调：坐标 + 视尺寸。
    var onTap: ((CGPoint, CGSize) -> Void)?
    /// 查词。
    var onLookup: ((String) -> Void)?
    /// 朗读选中。
    var onSpeak: ((String) -> Void)?
    /// 朗读当前句在本页文本内的范围（UTF-16）；nil 不高亮（4.6）。
    var highlightLocalRange: NSRange?

    var body: some View {
        SelectablePageView(
            text: text,
            textColor: UIColor(theme.textColor),
            backgroundColor: UIColor(theme.background),
            fontSize: fontSize,
            lineHeight: lineHeight,
            horizontalInset: horizontalInset,
            verticalInset: 24,
            paragraphSpacing: paragraphSpacing,
            fontDesign: fontDesign,
            highlightRange: highlightLocalRange,
            onTap: onTap,
            onLookup: onLookup,
            onSpeak: onSpeak
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.background)
    }
}
