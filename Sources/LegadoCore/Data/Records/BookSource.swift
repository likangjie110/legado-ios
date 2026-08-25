import Foundation
import GRDB

/// 书源（对应 Android `BookSource` / `book_sources` 表）。
public struct BookSource: Codable, Equatable, Hashable, FetchableRecord, MutablePersistableRecord {
    public var bookSourceUrl: String
    public var bookSourceName: String
    public var bookSourceGroup: String?
    public var bookSourceType: Int64
    public var bookUrlPattern: String?
    public var customOrder: Int64
    public var enabled: Bool
    public var enabledExplore: Bool
    /// 共用 JS 库（远程 URL 或本地脚本）
    public var jsLib: String?
    public var enabledCookieJar: Bool?
    public var concurrentRate: String?
    /// 请求头（JSON 字符串）
    public var header: String?
    public var loginUrl: String?
    public var loginUi: String?
    public var loginCheckJs: String?
    public var coverDecodeJs: String?
    public var bookSourceComment: String?
    public var variableComment: String?
    public var lastUpdateTime: Int64
    public var respondTime: Int64
    public var weight: Int64
    public var exploreUrl: String?
    public var exploreScreen: String?
    /// 发现规则（JSON）
    public var ruleExplore: String?
    /// 搜索 URL 规则
    public var searchUrl: String?
    /// 搜索规则（JSON）
    public var ruleSearch: String?
    /// 书籍信息规则（JSON）
    public var ruleBookInfo: String?
    /// 封面规则（v2）：封面 URL 提取规则，优先于标准 coverUrl 规则（同源提取）
    public var coverRule: String?
    /// 目录规则（JSON）
    public var ruleToc: String?
    /// 正文规则（JSON）
    public var ruleContent: String?
    /// 评论规则（JSON）
    public var ruleReview: String?
    public var eventListener: Bool
    public var customButton: Bool

    public init(
        bookSourceUrl: String = "",
        bookSourceName: String = "",
        bookSourceGroup: String? = nil,
        bookSourceType: Int64 = 0,
        bookUrlPattern: String? = nil,
        customOrder: Int64 = 0,
        enabled: Bool = true,
        enabledExplore: Bool = true,
        jsLib: String? = nil,
        enabledCookieJar: Bool? = nil,
        concurrentRate: String? = nil,
        header: String? = nil,
        loginUrl: String? = nil,
        loginUi: String? = nil,
        loginCheckJs: String? = nil,
        coverDecodeJs: String? = nil,
        bookSourceComment: String? = nil,
        variableComment: String? = nil,
        lastUpdateTime: Int64 = 0,
        respondTime: Int64 = 0,
        weight: Int64 = 0,
        exploreUrl: String? = nil,
        exploreScreen: String? = nil,
        ruleExplore: String? = nil,
        searchUrl: String? = nil,
        ruleSearch: String? = nil,
        ruleBookInfo: String? = nil,
        coverRule: String? = nil,
        ruleToc: String? = nil,
        ruleContent: String? = nil,
        ruleReview: String? = nil,
        eventListener: Bool = false,
        customButton: Bool = false
    ) {
        self.bookSourceUrl = bookSourceUrl
        self.bookSourceName = bookSourceName
        self.bookSourceGroup = bookSourceGroup
        self.bookSourceType = bookSourceType
        self.bookUrlPattern = bookUrlPattern
        self.customOrder = customOrder
        self.enabled = enabled
        self.enabledExplore = enabledExplore
        self.jsLib = jsLib
        self.enabledCookieJar = enabledCookieJar
        self.concurrentRate = concurrentRate
        self.header = header
        self.loginUrl = loginUrl
        self.loginUi = loginUi
        self.loginCheckJs = loginCheckJs
        self.coverDecodeJs = coverDecodeJs
        self.bookSourceComment = bookSourceComment
        self.variableComment = variableComment
        self.lastUpdateTime = lastUpdateTime
        self.respondTime = respondTime
        self.weight = weight
        self.exploreUrl = exploreUrl
        self.exploreScreen = exploreScreen
        self.ruleExplore = ruleExplore
        self.searchUrl = searchUrl
        self.ruleSearch = ruleSearch
        self.ruleBookInfo = ruleBookInfo
        self.coverRule = coverRule
        self.ruleToc = ruleToc
        self.ruleContent = ruleContent
        self.ruleReview = ruleReview
        self.eventListener = eventListener
        self.customButton = customButton
    }

    public static let databaseTableName = "book_sources"
}

/// 书源列表投影视图（对应 Android `BookSourcePart` @DatabaseView，`book_sources_part` 视图）。
/// 避免列表页加载大字段（规则 JSON）。
public struct BookSourcePart: Codable, Equatable, FetchableRecord, TableRecord {
    public var bookSourceUrl: String
    public var bookSourceName: String
    public var bookSourceGroup: String?
    public var customOrder: Int64
    public var enabled: Bool
    public var enabledExplore: Bool
    public var hasLoginUrl: Bool
    public var lastUpdateTime: Int64
    public var respondTime: Int64
    public var weight: Int64
    public var hasExploreUrl: Bool
    public var eventListener: Bool
    public var bookSourceType: Int64

    public static let databaseTableName = "book_sources_part"
}

/// 书籍分组（对应 Android `BookGroup` / `book_groups` 表）。
/// `groupId` 是 Long 位标志；内置分组为负值（IdRoot=-100 … IdError=-11）。
public struct BookGroup: Codable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var groupId: Int64
    public var groupName: String
    public var cover: String?
    public var order: Int64
    public var enableRefresh: Bool
    public var show: Bool
    public var bookSort: Int64
    public var onlyUpdateRead: Bool

    public init(
        groupId: Int64 = 0,
        groupName: String = "",
        cover: String? = nil,
        order: Int64 = 0,
        enableRefresh: Bool = true,
        show: Bool = true,
        bookSort: Int64 = -1,
        onlyUpdateRead: Bool = false
    ) {
        self.groupId = groupId
        self.groupName = groupName
        self.cover = cover
        self.order = order
        self.enableRefresh = enableRefresh
        self.show = show
        self.bookSort = bookSort
        self.onlyUpdateRead = onlyUpdateRead
    }

    public static let databaseTableName = "book_groups"
}
