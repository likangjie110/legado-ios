import SwiftUI
import UIKit

/// 可选中正文页（UITextView 只读 + 自定义编辑菜单：查词 / 朗读选中 / 复制）。
///
/// 历史：P0-4 曾用 UITextView 渲染正文，因「正文无换行」被整体撤回。根因是 `PageLayoutEngine.paginate`
/// 构建行时丢弃全部 `\n`；现引擎已保留段落换行（有 `preservesParagraphNewlines` 等单测），
/// 以与 SwiftUI 相同的字号/段落样式/文本容器内边距设置 UITextView，即可正确渲染段落换行。
/// 选词菜单通过 iOS 16 的 `editMenuForTextIn` 挂自定义 item，不改变既有正文渲染/分页/翻页逻辑。
struct SelectablePageView: UIViewRepresentable {
    let text: String
    let textColor: UIColor
    let backgroundColor: UIColor
    let fontSize: CGFloat
    let lineHeight: CGFloat
    let horizontalInset: CGFloat
    let verticalInset: CGFloat
    let paragraphSpacing: CGFloat
    let fontDesign: Int
    /// 朗读当前句在 `text` 内的范围（UTF-16）；nil 不高亮（4.6）。
    var highlightRange: NSRange?
    /// 点按（翻页/菜单）回调：坐标 + 视尺寸。
    var onTap: ((CGPoint, CGSize) -> Void)?
    /// 查词。
    var onLookup: ((String) -> Void)?
    /// 朗读选中。
    var onSpeak: ((String) -> Void)?

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.isEditable = false
        tv.isSelectable = true
        // 页级固定高（非滚动）；滚动模式不走本视图。
        tv.isScrollEnabled = false
        tv.backgroundColor = backgroundColor
        tv.textContainer.lineFragmentPadding = 0
        tv.textContainerInset = UIEdgeInsets(
            top: verticalInset, left: horizontalInset,
            bottom: verticalInset, right: horizontalInset
        )
        tv.delegate = context.coordinator
        context.coordinator.textView = tv
        context.coordinator.onTap = onTap
        context.coordinator.onLookup = onLookup
        context.coordinator.onSpeak = onSpeak
        context.coordinator.highlightRange = highlightRange
        // 长按先识别（让系统选词菜单有机会弹出），tap 仅在长按失败（快速点击）时通过——
        // 否则按住 1s 以上松开也会被 tap 识别，handleTap 清空 selectedRange 会把选词菜单弄丢。
        // UITapGestureRecognizer 没有按住时长上限，必须显式 require(toFail:)。
        let longPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.5
        longPress.cancelsTouchesInView = false
        longPress.delegate = context.coordinator
        tv.addGestureRecognizer(longPress)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.numberOfTouchesRequired = 1
        tap.require(toFail: longPress)
        tap.delegate = context.coordinator
        tv.addGestureRecognizer(tap)
        tv.attributedText = makeAttributed()
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        tv.textColor = textColor
        tv.backgroundColor = backgroundColor
        tv.textContainerInset = UIEdgeInsets(
            top: verticalInset, left: horizontalInset,
            bottom: verticalInset, right: horizontalInset
        )
        context.coordinator.onTap = onTap
        context.coordinator.onLookup = onLookup
        context.coordinator.onSpeak = onSpeak
        context.coordinator.highlightRange = highlightRange
        let attributed = makeAttributed()
        if tv.attributedText != attributed {
            // 仅文本变化时整体替换，避免刷新打断长按选词。
            let hadSelection = tv.selectedRange.location != NSNotFound && tv.selectedRange.length > 0
            tv.attributedText = attributed
            if !hadSelection {
                tv.selectedRange = NSRange(location: 0, length: 0)
            }
        }
    }

    private func makeAttributed() -> NSAttributedString {
        let ns = NSMutableAttributedString(string: text)
        let style = NSMutableParagraphStyle()
        style.lineSpacing = fontSize * (lineHeight - 1)
        style.paragraphSpacing = paragraphSpacing
        let range = NSRange(location: 0, length: ns.length)
        ns.addAttribute(.font, value: uiFont, range: range)
        ns.addAttribute(.paragraphStyle, value: style, range: range)
        ns.addAttribute(.foregroundColor, value: textColor, range: range)
        if let highlightRange {
            let maxLen = ns.length
            let start = min(max(highlightRange.location, 0), maxLen)
            let end = min(max(highlightRange.location + highlightRange.length, 0), maxLen)
            if end > start {
                ns.addAttribute(.backgroundColor, value: Self.highlightColor, range: NSRange(location: start, length: end - start))
            }
        }
        return ns
    }

    /// 朗读高亮背景色（半透明黄绿，暗色主题下也可辨识）。
    fileprivate static let highlightColor = UIColor.systemYellow.withAlphaComponent(0.32)

    private var uiFont: UIFont {
        let base = UIFont.systemFont(ofSize: fontSize)
        switch fontDesign {
        case 1:
            return UIFont(descriptor: base.fontDescriptor.withDesign(.serif) ?? base.fontDescriptor, size: fontSize)
        case 2:
            return UIFont(descriptor: base.fontDescriptor.withDesign(.monospaced) ?? base.fontDescriptor, size: fontSize)
        default:
            return base
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// 关键：UITextView 的 intrinsicContentSize 是「不换行文本内容宽度」，
    /// SwiftUI 若按其 intrinsic 布局会把页面撑宽（实测 1066pt，屏幕仅 402pt），
    /// 导致点击归一化错位。这里显式返回父提案尺寸，忽略 intrinsic。
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        return proposal.replacingUnspecifiedDimensions(by: .zero)
    }

    final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
        weak var textView: UITextView?
        var onTap: ((CGPoint, CGSize) -> Void)?
        var onLookup: ((String) -> Void)?
        var onSpeak: ((String) -> Void)?
        var highlightRange: NSRange?

        @objc func handleTap(_ tap: UITapGestureRecognizer) {
            guard let tv = textView else { return }
            // 短按翻页/菜单（不阻塞长按选词）；清空瞬态选中，避免遗留高亮。
            tv.selectedRange = NSRange(location: 0, length: 0)
            let loc = tap.location(in: tv)
            onTap?(loc, tv.bounds.size)
        }

        /// 长按由 UITextView 系统选择/编辑菜单处理，本手势仅作 tap 的失败依赖，不做动作。
        @objc func handleLongPress(_ longPress: UILongPressGestureRecognizer) {}

        /// 与文本视图内部手势（长按选词/滚动）同时识别，确保短按翻页与长按选词互不阻塞。
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }

        /// iOS 16+：自定义编辑菜单（查词/朗读选中）放在系统 Copy 之前。
        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            let selected = (textView.text as NSString).substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !selected.isEmpty else { return UIMenu(children: suggestedActions) }
            var children: [UIMenuElement] = []
            if let onLookup {
                children.append(UIAction(title: String(localized: "查词"), image: nil) { _ in onLookup(selected) })
            }
            if let onSpeak {
                children.append(UIAction(title: String(localized: "朗读选中"), image: nil) { _ in onSpeak(selected) })
            }
            return UIMenu(children: children + suggestedActions)
        }
    }
}
