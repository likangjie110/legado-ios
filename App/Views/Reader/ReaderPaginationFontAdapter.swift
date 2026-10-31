import CoreText
import LegadoCore
import UIKit

/// Keeps UIKit font selection at the App boundary while Core owns the pagination algorithm.
enum ReaderPaginationFontAdapter {
    static func paginate(text: String, settings: ReaderPageSettings) -> [ReaderPage] {
        PageLayoutEngine.paginate(text: text, settings: settings, font: make(for: settings))
    }

    private static func make(for settings: ReaderPageSettings) -> ReaderPaginationFont {
        let systemFont = UIFont.systemFont(ofSize: settings.fontSize)
        let measurementFont: UIFont
        switch settings.fontDesign {
        case 1:
            measurementFont = UIFont(
                descriptor: systemFont.fontDescriptor.withDesign(.serif) ?? systemFont.fontDescriptor,
                size: settings.fontSize
            )
        case 2:
            measurementFont = UIFont(
                descriptor: systemFont.fontDescriptor.withDesign(.monospaced) ?? systemFont.fontDescriptor,
                size: settings.fontSize
            )
        default:
            measurementFont = systemFont
        }

        let coreTextFont = CTFontCreateWithName(
            measurementFont.fontName as CFString,
            measurementFont.pointSize,
            nil
        )
        return ReaderPaginationFont(
            coreTextFont: coreTextFont,
            baseLineHeight: systemFont.lineHeight
        )
    }
}
