import Foundation
import GRDB

/// 书籍（对应 Android `Book` / `books` 表，schema v89）。
public struct Book: Codable, Equatable, Hashable, FetchableRecord, MutablePersistableRecord {
    public var bookUrl: String
    public var tocUrl: String
    public var origin: String
    public var originName: String
    public var name: String
    public var author: String
    public var kind: String?
    public var customTag: String?
    public var coverUrl: String?
    public var customCoverUrl: String?
    public var intro: String?
    public var customIntro: String?
    public var charset: String?
    /// 书籍类型位标志（文本/音频/图片/视频/本地等，见 Android BookType）
    public var type: Int64
    /// 分组位掩码（多分组）
    public var group: Int64
    public var latestChapterTitle: String?
    public var latestChapterTime: Int64
    public var lastCheckTime: Int64
    public var lastCheckCount: Int64
    public var totalChapterNum: Int64
    public var durChapterTitle: String?
    public var durChapterIndex: Int64
    public var durVolumeIndex: Int64
    public var chapterInVolumeIndex: Int64
    public var durChapterPos: Int64
    public var durChapterTime: Int64
    public var wordCount: String?
    public var canUpdate: Bool
    public var order: Int64
    public var originOrder: Int64
    /// 附加变量（JSON 字符串）
    public var variable: String?
    /// 阅读配置（JSON 字符串）
    public var readConfig: String?
    public var syncTime: Int64

    public init(
        bookUrl: String = "",
        tocUrl: String = "",
        origin: String = "loc_book",
        originName: String = "",
        name: String = "",
        author: String = "",
        kind: String? = nil,
        customTag: String? = nil,
        coverUrl: String? = nil,
        customCoverUrl: String? = nil,
        intro: String? = nil,
        customIntro: String? = nil,
        charset: String? = nil,
        type: Int64 = 0,
        group: Int64 = 0,
        latestChapterTitle: String? = nil,
        latestChapterTime: Int64 = 0,
        lastCheckTime: Int64 = 0,
        lastCheckCount: Int64 = 0,
        totalChapterNum: Int64 = 0,
        durChapterTitle: String? = nil,
        durChapterIndex: Int64 = 0,
        durVolumeIndex: Int64 = 0,
        chapterInVolumeIndex: Int64 = 0,
        durChapterPos: Int64 = 0,
        durChapterTime: Int64 = 0,
        wordCount: String? = nil,
        canUpdate: Bool = true,
        order: Int64 = 0,
        originOrder: Int64 = 0,
        variable: String? = nil,
        readConfig: String? = nil,
        syncTime: Int64 = 0
    ) {
        self.bookUrl = bookUrl
        self.tocUrl = tocUrl
        self.origin = origin
        self.originName = originName
        self.name = name
        self.author = author
        self.kind = kind
        self.customTag = customTag
        self.coverUrl = coverUrl
        self.customCoverUrl = customCoverUrl
        self.intro = intro
        self.customIntro = customIntro
        self.charset = charset
        self.type = type
        self.group = group
        self.latestChapterTitle = latestChapterTitle
        self.latestChapterTime = latestChapterTime
        self.lastCheckTime = lastCheckTime
        self.lastCheckCount = lastCheckCount
        self.totalChapterNum = totalChapterNum
        self.durChapterTitle = durChapterTitle
        self.durChapterIndex = durChapterIndex
        self.durVolumeIndex = durVolumeIndex
        self.chapterInVolumeIndex = chapterInVolumeIndex
        self.durChapterPos = durChapterPos
        self.durChapterTime = durChapterTime
        self.wordCount = wordCount
        self.canUpdate = canUpdate
        self.order = order
        self.originOrder = originOrder
        self.variable = variable
        self.readConfig = readConfig
        self.syncTime = syncTime
    }

    public static let databaseTableName = "books"
}

// MARK: - 书籍类型判定（媒体 content rule / 路由用）

/// `Book.type` 在 iOS 采用路由语义：0=文本 / 1=音频 / 2=图片 / 3=视频
/// （由 `BookSource.getBookType()` 从 Android `bookSourceType` 映射而来）。
/// 兼容 legacy：早期版本直接把 Android 原值写入 type，视频为 4。
extension Book {
    /// 是否为视频书（iOS 路由 type==3；含 legacy 原始视频值 4）。
    public var isVideo: Bool { type == 3 || type == 4 }

    /// 是否为音频书（iOS 路由 type==1）。
    public var isAudio: Bool { type == 1 }

    /// 是否为图片/漫画书（iOS 路由 type==2）。
    public var isImage: Bool { type == 2 }
}

/// 章节（对应 Android `BookChapter` / `chapters` 表，复合主键 url+bookUrl）。
/// 外键 bookUrl → books.bookUrl ON DELETE CASCADE。
public struct Chapter: Codable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var url: String
    public var title: String
    public var isVolume: Bool
    public var baseUrl: String
    public var bookUrl: String
    public var index: Int64
    public var isVip: Bool
    public var isPay: Bool
    public var resourceUrl: String?
    public var tag: String?
    public var wordCount: String?
    /// 正文在文件中的字节偏移（大文件分段读取）
    public var start: Int64?
    public var end: Int64?
    public var startFragmentId: String?
    public var endFragmentId: String?
    public var variable: String?
    public var imgUrl: String?

    public init(
        url: String = "",
        title: String = "",
        isVolume: Bool = false,
        baseUrl: String = "",
        bookUrl: String = "",
        index: Int64 = 0,
        isVip: Bool = false,
        isPay: Bool = false,
        resourceUrl: String? = nil,
        tag: String? = nil,
        wordCount: String? = nil,
        start: Int64? = nil,
        end: Int64? = nil,
        startFragmentId: String? = nil,
        endFragmentId: String? = nil,
        variable: String? = nil,
        imgUrl: String? = nil
    ) {
        self.url = url
        self.title = title
        self.isVolume = isVolume
        self.baseUrl = baseUrl
        self.bookUrl = bookUrl
        self.index = index
        self.isVip = isVip
        self.isPay = isPay
        self.resourceUrl = resourceUrl
        self.tag = tag
        self.wordCount = wordCount
        self.start = start
        self.end = end
        self.startFragmentId = startFragmentId
        self.endFragmentId = endFragmentId
        self.variable = variable
        self.imgUrl = imgUrl
    }

    public static let databaseTableName = "chapters"
}
