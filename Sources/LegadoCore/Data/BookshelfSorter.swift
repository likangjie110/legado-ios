import Foundation

/// 书架分组与排序的纯逻辑（对齐 Android `BookGroup` 内置常量与 `BookSort`）。
public enum BookshelfGroup {
    /// 根/全部（Android IdRoot=-100 / IdAll=-1）
    public static let idAll: Int64 = -1
    /// 本地书（Android IdLocal=-2）
    public static let idLocal: Int64 = -2
    /// 音频书（Android IdAudio=-3）
    public static let idAudio: Int64 = -3
    /// 视频书（Android IdVideo=-6）
    public static let idVideo: Int64 = -6
    /// 更新失败（Android IdError=-11）
    public static let idError: Int64 = -11

    /// 自定义分组在 `Book.group` 位掩码中的位（groupId 从 1 起）。
    public static func groupBit(_ groupId: Int64) -> Int64 {
        1 << groupId
    }

    /// 按分组过滤书架。
    /// - Parameters:
    ///   - books: 全部书架书
    ///   - groupId: 负值为内置分组，正值（>0）为自定义分组位掩码
    public static func filter(_ books: [Book], groupId: Int64) -> [Book] {
        switch groupId {
        case idAll, 0:
            return books
        case idLocal:
            return books.filter { $0.origin.hasPrefix("loc_") }
        case idAudio:
            return books.filter { $0.type == 1 }
        case idVideo:
            return books.filter { $0.type == 3 }
        case idError:
            return books.filter { $0.lastCheckCount > 0 }
        default:
            guard groupId > 0 else { return books }
            let bit = groupBit(groupId)
            return books.filter { ($0.group & bit) != 0 }
        }
    }
}

/// 书架排序方式（对齐 Android `BookSort`：0 最近阅读 / 1 最近更新 / 2 书名 / 3 自定义 / 4 综合 / 5 作者）。
public enum BookshelfSort: Int64, CaseIterable {
    case recentRead = 0
    case recentUpdate = 1
    case name = 2
    case custom = 3
    case combined = 4
    case author = 5

    /// 对书架排序。name/author 用本地化比较（中文按拼音，等价 Android cnCompare）；
    /// locale 默认系统，测试可传固定 locale 消除宿主语言依赖。
    public func apply(_ books: [Book], locale: Locale = .current) -> [Book] {
        switch self {
        case .recentRead:
            return books.sorted { $0.durChapterTime > $1.durChapterTime }
        case .recentUpdate:
            return books.sorted { $0.latestChapterTime > $1.latestChapterTime }
        case .name:
            return books.sorted {
                LocalizedSort.compare($0.name, $1.name, locale: locale) == .orderedAscending
            }
        case .custom:
            return books.sorted { ($0.order, $0.name) < ($1.order, $1.name) }
        case .combined:
            return books.sorted { combinedTime($0) > combinedTime($1) }
        case .author:
            return books.sorted { lhs, rhs in
                if lhs.author.isEmpty && rhs.author.isEmpty {
                    return LocalizedSort.compare(lhs.name, rhs.name, locale: locale) == .orderedAscending
                }
                if lhs.author.isEmpty { return false }  // 空作者垫底
                if rhs.author.isEmpty { return true }
                let c = LocalizedSort.compare(lhs.author, rhs.author, locale: locale)
                if c == .orderedSame {
                    return LocalizedSort.compare(lhs.name, rhs.name, locale: locale) == .orderedAscending
                }
                return c == .orderedAscending
            }
        }
    }

    /// 综合排序：max(最近更新, 最近阅读)
    private func combinedTime(_ book: Book) -> Int64 {
        max(book.latestChapterTime, book.durChapterTime)
    }
}
