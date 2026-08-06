import Foundation
import GRDB

/// RSS 订阅源（对应 Android `RssSource` / `rssSources` 表）。
public struct RssSource: Codable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var sourceUrl: String
    public var sourceName: String
    public var sourceIcon: String
    public var sourceGroup: String?
    public var sourceComment: String?
    public var enabled: Bool
    public var variableComment: String?
    public var jsLib: String?
    public var enabledCookieJar: Bool?
    public var concurrentRate: String?
    public var header: String?
    public var loginUrl: String?
    public var loginUi: String?
    public var loginCheckJs: String?
    public var coverDecodeJs: String?
    public var sortUrl: String?
    public var singleUrl: Bool
    public var articleStyle: Int64
    public var ruleArticles: String?
    public var ruleNextPage: String?
    public var ruleTitle: String?
    public var rulePubDate: String?
    public var ruleDescription: String?
    public var ruleImage: String?
    public var ruleLink: String?
    public var ruleContent: String?
    public var contentWhitelist: String?
    public var contentBlacklist: String?
    public var shouldOverrideUrlLoading: String?
    public var style: String?
    public var enableJs: Bool
    public var loadWithBaseUrl: Bool
    public var injectJs: String?
    public var preloadJs: String?
    public var startHtml: String?
    public var startStyle: String?
    public var startJs: String?
    public var showWebLog: Bool
    public var lastUpdateTime: Int64
    public var customOrder: Int64
    public var type: Int64
    public var preload: Bool
    public var cacheFirst: Bool
    public var searchUrl: String?

    public init(
        sourceUrl: String = "",
        sourceName: String = "",
        sourceIcon: String = "",
        sourceGroup: String? = nil,
        sourceComment: String? = nil,
        enabled: Bool = true,
        variableComment: String? = nil,
        jsLib: String? = nil,
        enabledCookieJar: Bool? = nil,
        concurrentRate: String? = nil,
        header: String? = nil,
        loginUrl: String? = nil,
        loginUi: String? = nil,
        loginCheckJs: String? = nil,
        coverDecodeJs: String? = nil,
        sortUrl: String? = nil,
        singleUrl: Bool = false,
        articleStyle: Int64 = 0,
        ruleArticles: String? = nil,
        ruleNextPage: String? = nil,
        ruleTitle: String? = nil,
        rulePubDate: String? = nil,
        ruleDescription: String? = nil,
        ruleImage: String? = nil,
        ruleLink: String? = nil,
        ruleContent: String? = nil,
        contentWhitelist: String? = nil,
        contentBlacklist: String? = nil,
        shouldOverrideUrlLoading: String? = nil,
        style: String? = nil,
        enableJs: Bool = true,
        loadWithBaseUrl: Bool = true,
        injectJs: String? = nil,
        preloadJs: String? = nil,
        startHtml: String? = nil,
        startStyle: String? = nil,
        startJs: String? = nil,
        showWebLog: Bool = false,
        lastUpdateTime: Int64 = 0,
        customOrder: Int64 = 0,
        type: Int64 = 0,
        preload: Bool = false,
        cacheFirst: Bool = false,
        searchUrl: String? = nil
    ) {
        self.sourceUrl = sourceUrl
        self.sourceName = sourceName
        self.sourceIcon = sourceIcon
        self.sourceGroup = sourceGroup
        self.sourceComment = sourceComment
        self.enabled = enabled
        self.variableComment = variableComment
        self.jsLib = jsLib
        self.enabledCookieJar = enabledCookieJar
        self.concurrentRate = concurrentRate
        self.header = header
        self.loginUrl = loginUrl
        self.loginUi = loginUi
        self.loginCheckJs = loginCheckJs
        self.coverDecodeJs = coverDecodeJs
        self.sortUrl = sortUrl
        self.singleUrl = singleUrl
        self.articleStyle = articleStyle
        self.ruleArticles = ruleArticles
        self.ruleNextPage = ruleNextPage
        self.ruleTitle = ruleTitle
        self.rulePubDate = rulePubDate
        self.ruleDescription = ruleDescription
        self.ruleImage = ruleImage
        self.ruleLink = ruleLink
        self.ruleContent = ruleContent
        self.contentWhitelist = contentWhitelist
        self.contentBlacklist = contentBlacklist
        self.shouldOverrideUrlLoading = shouldOverrideUrlLoading
        self.style = style
        self.enableJs = enableJs
        self.loadWithBaseUrl = loadWithBaseUrl
        self.injectJs = injectJs
        self.preloadJs = preloadJs
        self.startHtml = startHtml
        self.startStyle = startStyle
        self.startJs = startJs
        self.showWebLog = showWebLog
        self.lastUpdateTime = lastUpdateTime
        self.customOrder = customOrder
        self.type = type
        self.preload = preload
        self.cacheFirst = cacheFirst
        self.searchUrl = searchUrl
    }

    public static let databaseTableName = "rssSources"
}

/// RSS 文章（对应 Android `RssArticle` / `rssArticles` 表，复合主键 origin+link+sort）。
public struct RssArticle: Codable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var origin: String
    public var sort: String
    public var title: String
    public var order: Int64
    public var link: String
    public var pubDate: String?
    public var description: String?
    public var content: String?
    public var image: String?
    public var group: String
    public var read: Bool
    public var variable: String?
    public var type: Int64
    public var durPos: Int64

    public init(
        origin: String = "",
        sort: String = "",
        title: String = "",
        order: Int64 = 0,
        link: String = "",
        pubDate: String? = nil,
        description: String? = nil,
        content: String? = nil,
        image: String? = nil,
        group: String = "默认分组",
        read: Bool = false,
        variable: String? = nil,
        type: Int64 = 0,
        durPos: Int64 = 0
    ) {
        self.origin = origin
        self.sort = sort
        self.title = title
        self.order = order
        self.link = link
        self.pubDate = pubDate
        self.description = description
        self.content = content
        self.image = image
        self.group = group
        self.read = read
        self.variable = variable
        self.type = type
        self.durPos = durPos
    }

    public static let databaseTableName = "rssArticles"
}

/// RSS 已读记录（对应 Android `RssReadRecord` / `rssReadRecords` 表，主键 record）。
public struct RssReadRecord: Codable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var record: String
    public var title: String?
    public var readTime: Int64?
    public var read: Bool
    public var origin: String
    public var sort: String
    public var image: String?
    public var type: Int64
    public var durPos: Int64
    public var pubDate: String?

    public init(
        record: String = "",
        title: String? = nil,
        readTime: Int64? = nil,
        read: Bool = false,
        origin: String = "",
        sort: String = "",
        image: String? = nil,
        type: Int64 = 0,
        durPos: Int64 = 0,
        pubDate: String? = nil
    ) {
        self.record = record
        self.title = title
        self.readTime = readTime
        self.read = read
        self.origin = origin
        self.sort = sort
        self.image = image
        self.type = type
        self.durPos = durPos
        self.pubDate = pubDate
    }

    public static let databaseTableName = "rssReadRecords"
}

/// RSS 星标文章（对应 Android `RssStar` / `rssStars` 表，复合主键 origin+link）。
public struct RssStar: Codable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var origin: String
    public var sort: String
    public var title: String
    public var starTime: Int64
    public var link: String
    public var pubDate: String?
    public var description: String?
    public var content: String?
    public var image: String?
    public var group: String
    public var variable: String?
    public var type: Int64
    public var durPos: Int64

    public init(
        origin: String = "",
        sort: String = "",
        title: String = "",
        starTime: Int64 = 0,
        link: String = "",
        pubDate: String? = nil,
        description: String? = nil,
        content: String? = nil,
        image: String? = nil,
        group: String = "默认分组",
        variable: String? = nil,
        type: Int64 = 0,
        durPos: Int64 = 0
    ) {
        self.origin = origin
        self.sort = sort
        self.title = title
        self.starTime = starTime
        self.link = link
        self.pubDate = pubDate
        self.description = description
        self.content = content
        self.image = image
        self.group = group
        self.variable = variable
        self.type = type
        self.durPos = durPos
    }

    public static let databaseTableName = "rssStars"
}
