import Foundation

// MARK: - 书源规则模型（对齐 Android data/entities/rule/*）

/// 列表型规则基类（SearchRule/ExploreRule 共用字段）
public struct BookListRule: Codable, Equatable {
    public var bookList: String?
    public var name: String?
    public var author: String?
    public var intro: String?
    public var kind: String?
    public var lastChapter: String?
    public var updateTime: String?
    public var bookUrl: String?
    public var coverUrl: String?
    public var wordCount: String?

    public init(bookList: String? = nil, name: String? = nil, author: String? = nil,
                intro: String? = nil, kind: String? = nil, lastChapter: String? = nil,
                updateTime: String? = nil, bookUrl: String? = nil, coverUrl: String? = nil,
                wordCount: String? = nil) {
        self.bookList = bookList
        self.name = name
        self.author = author
        self.intro = intro
        self.kind = kind
        self.lastChapter = lastChapter
        self.updateTime = updateTime
        self.bookUrl = bookUrl
        self.coverUrl = coverUrl
        self.wordCount = wordCount
    }
}

/// 搜索规则（对齐 SearchRule.kt）
public struct SearchRule: Codable, Equatable {
    public var checkKeyWord: String?
    public var bookList: String?
    public var name: String?
    public var author: String?
    public var intro: String?
    public var kind: String?
    public var lastChapter: String?
    public var updateTime: String?
    public var bookUrl: String?
    public var coverUrl: String?
    public var wordCount: String?

    public init(checkKeyWord: String? = nil, bookList: String? = nil, name: String? = nil,
                author: String? = nil, intro: String? = nil, kind: String? = nil,
                lastChapter: String? = nil, updateTime: String? = nil, bookUrl: String? = nil,
                coverUrl: String? = nil, wordCount: String? = nil) {
        self.checkKeyWord = checkKeyWord
        self.bookList = bookList
        self.name = name
        self.author = author
        self.intro = intro
        self.kind = kind
        self.lastChapter = lastChapter
        self.updateTime = updateTime
        self.bookUrl = bookUrl
        self.coverUrl = coverUrl
        self.wordCount = wordCount
    }

    var asBookListRule: BookListRule {
        BookListRule(bookList: bookList, name: name, author: author, intro: intro,
                     kind: kind, lastChapter: lastChapter, updateTime: updateTime,
                     bookUrl: bookUrl, coverUrl: coverUrl, wordCount: wordCount)
    }
}

/// 书籍详情规则（对齐 BookInfoRule.kt）
public struct BookInfoRule: Codable, Equatable {
    public var initRule: String?
    public var name: String?
    public var author: String?
    public var intro: String?
    public var kind: String?
    public var lastChapter: String?
    public var updateTime: String?
    public var coverUrl: String?
    public var tocUrl: String?
    public var wordCount: String?
    public var canReName: String?
    public var downloadUrls: String?

    public init(initRule: String? = nil, name: String? = nil, author: String? = nil,
                intro: String? = nil, kind: String? = nil, lastChapter: String? = nil,
                updateTime: String? = nil, coverUrl: String? = nil, tocUrl: String? = nil,
                wordCount: String? = nil, canReName: String? = nil, downloadUrls: String? = nil) {
        self.initRule = initRule
        self.name = name
        self.author = author
        self.intro = intro
        self.kind = kind
        self.lastChapter = lastChapter
        self.updateTime = updateTime
        self.coverUrl = coverUrl
        self.tocUrl = tocUrl
        self.wordCount = wordCount
        self.canReName = canReName
        self.downloadUrls = downloadUrls
    }

    enum CodingKeys: String, CodingKey {
        case initRule = "init"
        case name, author, intro, kind, lastChapter, updateTime, coverUrl, tocUrl, wordCount, canReName, downloadUrls
    }
}

/// 目录规则（对齐 TocRule.kt）
public struct TocRule: Codable, Equatable {
    public var preUpdateJs: String?
    public var chapterList: String?
    public var chapterName: String?
    public var chapterUrl: String?
    public var formatJs: String?
    public var isVolume: String?
    public var isVip: String?
    public var isPay: String?
    public var updateTime: String?
    public var nextTocUrl: String?

    public init(preUpdateJs: String? = nil, chapterList: String? = nil, chapterName: String? = nil,
                chapterUrl: String? = nil, formatJs: String? = nil, isVolume: String? = nil,
                isVip: String? = nil, isPay: String? = nil, updateTime: String? = nil,
                nextTocUrl: String? = nil) {
        self.preUpdateJs = preUpdateJs
        self.chapterList = chapterList
        self.chapterName = chapterName
        self.chapterUrl = chapterUrl
        self.formatJs = formatJs
        self.isVolume = isVolume
        self.isVip = isVip
        self.isPay = isPay
        self.updateTime = updateTime
        self.nextTocUrl = nextTocUrl
    }
}

/// 正文规则（对齐 ContentRule.kt）
public struct ContentRule: Codable, Equatable {
    public var content: String?
    public var subContent: String?
    public var title: String?
    public var nextContentUrl: String?
    public var webJs: String?
    public var sourceRegex: String?
    public var replaceRegex: String?
    public var imageStyle: String?
    public var imageDecode: String?
    public var payAction: String?
    public var callBackJs: String?

    public init(content: String? = nil, subContent: String? = nil, title: String? = nil,
                nextContentUrl: String? = nil, webJs: String? = nil, sourceRegex: String? = nil,
                replaceRegex: String? = nil, imageStyle: String? = nil, imageDecode: String? = nil,
                payAction: String? = nil, callBackJs: String? = nil) {
        self.content = content
        self.subContent = subContent
        self.title = title
        self.nextContentUrl = nextContentUrl
        self.webJs = webJs
        self.sourceRegex = sourceRegex
        self.replaceRegex = replaceRegex
        self.imageStyle = imageStyle
        self.imageDecode = imageDecode
        self.payAction = payAction
        self.callBackJs = callBackJs
    }
}

// MARK: - BookSource 规则解析扩展

extension BookSource {
    /// 解析 ruleSearch JSON
    public func getSearchRule() -> SearchRule? {
        decodeRule(ruleSearch)
    }

    /// 解析 ruleBookInfo JSON
    public func getBookInfoRule() -> BookInfoRule? {
        decodeRule(ruleBookInfo)
    }

    /// 解析 ruleToc JSON
    public func getTocRule() -> TocRule? {
        decodeRule(ruleToc)
    }

    /// 解析 ruleContent JSON
    public func getContentRule() -> ContentRule? {
        decodeRule(ruleContent)
    }

    /// 解析 ruleExplore JSON（无则回退搜索规则）
    public func getExploreRule() -> BookListRule? {
        decodeRule(ruleExplore)
    }

    /// 书源类型 → Book.type 位标志（文本 0 / 音频 1 / 图片 2 / 视频 3，v1 直接映射）
    public func getBookType() -> Int64 {
        bookSourceType
    }

    private func decodeRule<T: Decodable>(_ json: String?) -> T? {
        guard let json, !json.isEmpty else { return nil }
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
