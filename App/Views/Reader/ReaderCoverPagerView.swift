import LegadoCore
import SwiftUI

/// Cover and no-animation page transitions for the currently selected reader page.
struct ReaderCoverPagerView: View {
    let text: String
    let page: ReaderPage
    let theme: ReaderTheme
    let fontSize: CGFloat
    let lineHeight: CGFloat
    let horizontalInset: CGFloat
    let paragraphSpacing: CGFloat
    let fontDesign: Int
    let currentPage: Int
    let animationRaw: Int
    let pageTurnForward: Bool
    let onTap: ((CGPoint, CGSize) -> Void)?
    let onLookup: ((String) -> Void)?
    let onSpeak: ((String) -> Void)?
    let highlightLocalRange: NSRange?

    var body: some View {
        ZStack {
            ReaderPageView(
                text: PageLayoutEngine.slice(text, page: page),
                theme: theme,
                fontSize: fontSize,
                lineHeight: lineHeight,
                horizontalInset: horizontalInset,
                paragraphSpacing: paragraphSpacing,
                fontDesign: fontDesign,
                onTap: onTap,
                onLookup: onLookup,
                onSpeak: onSpeak,
                highlightLocalRange: highlightLocalRange
            )
            .id(currentPage)
            .transition(transition)
        }
        .animation(animationRaw == 2 ? nil : .easeInOut(duration: 0.22), value: currentPage)
    }

    private var transition: AnyTransition {
        if animationRaw == 2 {
            return .identity
        }
        return .asymmetric(
            insertion: .move(edge: pageTurnForward ? .trailing : .leading),
            removal: .identity
        )
    }
}
