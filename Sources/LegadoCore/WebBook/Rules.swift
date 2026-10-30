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

    /// 书源类型 → Book.type（iOS 路由类型）。
    ///
    /// 对齐 Android `BookSourceType.kt`（离散 IntDef，非位标志）：
    /// 0=文本 / 1=音频 / 2=图片 / 3=下载站 / 4=视频。
    /// 位标志（`BookType.kt`）只用于 `Book.type`：4=视频 / 8=文本 / 32=音频 / 64=图片 / 128=下载站；
    /// iOS 内部路由 type 采用自有映射（`ReaderDestinationView`）：0=文本 / 1=音频 / 2=图片 / 3=视频，
    /// 由书源离散值 4（视频）→ 3（iOS 视频路由）在本方法完成转换。
    ///
    /// 说明：此处仅在读取/路由侧做 Android→iOS 语义映射，`BookSource.bookSourceType` 原值不变，
    /// **书源导出 roundtrip 不受影响**。
    /// 映射规则：
    /// - 4（视频）→ 3（iOS 视频路由）
    /// - 3（下载站）→ 0（iOS 无下载站对应，默认文本）
    /// - 0/1/2 直接映射；default 为防御性回退：对离散集（0-4）之外的异常值按位标志式优先识别媒体类型。
    public func getBookType() -> Int64 {
        switch bookSourceType {
        case 0:
            return 0 // 文本
        case 1:
            return 1 // 音频
        case 2:
            return 2 // 图片/漫画
        case 3:
            return 0 // 下载站 → iOS 无对应，默认文本
        case 4:
            return 3 // 视频 → iOS 视频路由
        default:
            // 防御性回退：离散集之外的异常值按位标志式优先识别媒体类型（视频>图片>音频），未知回落文本
            if bookSourceType & 4 != 0 { return 3 }
            if bookSourceType & 2 != 0 { return 2 }
            if bookSourceType & 1 != 0 { return 1 }
            return 0
        }
    }

    private func decodeRule<T: Decodable>(_ json: String?) -> T? {
        guard let json, !json.isEmpty else { return nil }
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
