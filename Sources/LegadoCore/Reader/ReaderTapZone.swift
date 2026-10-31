import CoreGraphics
import Foundation

/// 点击区动作（对齐 Android 点击区域动作；九宫格可按格独立配置）。
public enum ReaderTapAction: String, Codable, CaseIterable, Equatable, Sendable {
    case prevPage
    case nextPage
    case prevChapter
    case nextChapter
    case toggleMenu
    case openTOC
    case toggleBookmark
    case toggleTTS
    case toggleAutoPage
    case openSettings
    case toggleChineseMode
    case toggleTheme
    case toggleProgressMode
    case changeSource
    case none
}

/// 九宫格 / 三列点击区解析（纯函数）。
public enum ReaderTapZone {
    /// 布局：`columns3` 左中右三列；`grid3x3` 完整九宫（边角与中列同列动作）。
    public enum Layout: String, Equatable, Sendable {
        case columns3
        case grid3x3
    }

    /// 根据触点归一化坐标解析动作。
    /// - Parameters:
    ///   - x: 0...1 水平（左→右）
    ///   - y: 0...1 垂直（上→下）
    public static func action(
        x: CGFloat,
        y: CGFloat,
        layout: Layout = .columns3
    ) -> ReaderTapAction {
        let nx = min(max(x, 0), 1)
        let ny = min(max(y, 0), 1)
        let col = nx < 1.0 / 3.0 ? 0 : (nx < 2.0 / 3.0 ? 1 : 2)
        switch layout {
        case .columns3:
            return columnAction(col)
        case .grid3x3:
            // v1：九宫按列动作（上中下同行一致）；中心格 toggleMenu
            let row = ny < 1.0 / 3.0 ? 0 : (ny < 2.0 / 3.0 ? 1 : 2)
            if col == 1 && row == 1 { return .toggleMenu }
            return columnAction(col)
        }
    }

    /// 像素坐标版。
    public static func action(
        point: CGPoint,
        in size: CGSize,
        layout: Layout = .columns3
    ) -> ReaderTapAction {
        guard size.width > 0, size.height > 0 else { return .none }
        return action(x: point.x / size.width, y: point.y / size.height, layout: layout)
    }

    /// 像素坐标 + 九宫格配置版：按格子读取用户配置的动作。
    public static func action(
        point: CGPoint,
        in size: CGSize,
        actions: ReaderTapActions
    ) -> ReaderTapAction {
        guard size.width > 0, size.height > 0 else { return .none }
        let nx = min(max(point.x / size.width, 0), 1)
        let ny = min(max(point.y / size.height, 0), 1)
        let row = ny < 1.0 / 3.0 ? 0 : (ny < 2.0 / 3.0 ? 1 : 2)
        let column = nx < 1.0 / 3.0 ? 0 : (nx < 2.0 / 3.0 ? 1 : 2)
        return actions.action(row: row, column: column)
    }

    private static func columnAction(_ col: Int) -> ReaderTapAction {
        switch col {
        case 0: return .prevPage
        case 1: return .toggleMenu
        default: return .nextPage
        }
    }
}

/// 进度条模式与映射。
public enum ReaderProgressMode: Int, Equatable, CaseIterable, Sendable {
    case page = 0
    case chapter = 1
}

public enum ReaderProgress {
    /// 滑块 0...1 → 页索引（0-based）。
    public static func pageIndex(slider: Double, pageCount: Int) -> Int {
        guard pageCount > 0 else { return 0 }
        if pageCount == 1 { return 0 }
        let t = min(max(slider, 0), 1)
        return min(Int((t * Double(pageCount - 1)).rounded()), pageCount - 1)
    }

    /// 滑块 0...1 → 章索引。
    public static func chapterIndex(slider: Double, chapterCount: Int) -> Int {
        pageIndex(slider: slider, pageCount: chapterCount)
    }

    /// 页索引 → 滑块 0...1。
    public static func sliderValue(page: Int, pageCount: Int) -> Double {
        guard pageCount > 1 else { return 0 }
        let p = min(max(page, 0), pageCount - 1)
        return Double(p) / Double(pageCount - 1)
    }

    /// 章索引 → 滑块 0...1。
    public static func sliderValue(chapter: Int, chapterCount: Int) -> Double {
        sliderValue(page: chapter, pageCount: chapterCount)
    }
}
