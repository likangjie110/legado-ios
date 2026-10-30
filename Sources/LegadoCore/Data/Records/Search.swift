import Foundation
import GRDB

/// 搜索结果（对应 Android `SearchBook` / `searchBooks` 表）。
/// 外键 origin → book_sources.bookSourceUrl ON DELETE CASCADE。
public struct SearchBook: Codable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var bookUrl: String
    public var origin: String
    public var originName: String
    public var type: Int64
    public var name: String
    public var author: String
    public var kind: String?
    public var coverUrl: String?
    public var intro: String?
    public var wordCount: String?
    public var latestChapterTitle: String?
    public var tocUrl: String
    public var time: Int64
    public var variable: String?
    public var originOrder: Int64
    public var chapterWordCountText: String?
    public var chapterWordCount: Int64
    public var respondTime: Int64

    public init(
        bookUrl: String = "",
        origin: String = "",
        originName: String = "",
        type: Int64 = 0,
        name: String = "",
        author: String = "",
        kind: String? = nil,
        coverUrl: String? = nil,
        intro: String? = nil,
        wordCount: String? = nil,
        latestChapterTitle: String? = nil,
        tocUrl: String = "",
        time: Int64 = 0,
        variable: String? = nil,
        originOrder: Int64 = 0,
        chapterWordCountText: String? = nil,
        chapterWordCount: Int64 = -1,
        respondTime: Int64 = -1
    ) {
        self.bookUrl = bookUrl
        self.origin = origin
        self.originName = originName
        self.type = type
        self.name = name
        self.author = author
        self.kind = kind
        self.coverUrl = coverUrl
        self.intro = intro
        self.wordCount = wordCount
        self.latestChapterTitle = latestChapterTitle
        self.tocUrl = tocUrl
        self.time = time
        self.variable = variable
        self.originOrder = originOrder
        self.chapterWordCountText = chapterWordCountText
        self.chapterWordCount = chapterWordCount
        self.respondTime = respondTime
    }

    public static let databaseTableName = "searchBooks"
}

/// 搜索历史关键词（对应 Android `SearchKeyword` / `search_keywords` 表）。
public struct SearchKeyword: Codable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var word: String
    public var usage: Int64
    public var lastUseTime: Int64

    public init(word: String = "", usage: Int64 = 0, lastUseTime: Int64 = 0) {
        self.word = word
        self.usage = usage
        self.lastUseTime = lastUseTime
    }

    public static let databaseTableName = "search_keywords"
}

/// 替换净化规则（对应 Android `ReplaceRule` / `replace_rules` 表）。
public struct ReplaceRule: Codable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var id: Int64?
    public var name: String
    public var group: String?
    public var pattern: String
    public var replacement: String
    public var scope: String?
    public var scopeTitle: Bool
    public var scopeContent: Bool
    public var excludeScope: String?
    public var isEnabled: Bool
    public var isRegex: Bool
    public var timeoutMillisecond: Int64
    public var sortOrder: Int64

    public init(
        id: Int64? = nil,
        name: String = "",
        group: String? = nil,
        pattern: String = "",
        replacement: String = "",
        scope: String? = nil,
        scopeTitle: Bool = false,
        scopeContent: Bool = true,
        excludeScope: String? = nil,
        isEnabled: Bool = true,
        isRegex: Bool = true,
        timeoutMillisecond: Int64 = 3000,
        sortOrder: Int64 = 0
    ) {
        self.id = id
        self.name = name
        self.group = group
        self.pattern = pattern
        self.replacement = replacement
        self.scope = scope
        self.scopeTitle = scopeTitle
        self.scopeContent = scopeContent
        self.excludeScope = excludeScope
        self.isEnabled = isEnabled
        self.isRegex = isRegex
        self.timeoutMillisecond = timeoutMillisecond
        self.sortOrder = sortOrder
    }

    public static let databaseTableName = "replace_rules"

    /// AUTOINCREMENT 主键回填
    public mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

/// 书签（对应 Android `Bookmark` / `bookmarks` 表，主键 time）。
public struct Bookmark: Codable, Equatable, FetchableRecord, MutablePersistableRecord, Identifiable {
    public var id: Int64 { time }
    public var time: Int64
    /// 所属书籍 URL（v2 迁移新增列；删除书籍时按此精确级联清理）
    public var bookUrl: String?
    public var bookName: String
    public var bookAuthor: String
    public var chapterIndex: Int64
    public var chapterPos: Int64
    public var chapterName: String
    public var bookText: String
    public var content: String

    public init(
        time: Int64 = 0,
        bookUrl: String? = nil,
        bookName: String = "",
        bookAuthor: String = "",
        chapterIndex: Int64 = 0,
        chapterPos: Int64 = 0,
        chapterName: String = "",
        bookText: String = "",
        content: String = ""
    ) {
        self.time = time
        self.bookUrl = bookUrl
        self.bookName = bookName
        self.bookAuthor = bookAuthor
        self.chapterIndex = chapterIndex
        self.chapterPos = chapterPos
        self.chapterName = chapterName
        self.bookText = bookText
        self.content = content
    }

    public static let databaseTableName = "bookmarks"
}
