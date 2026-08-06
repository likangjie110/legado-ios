import Foundation
import GRDB

/// 本地 TXT 目录解析规则（对应 Android `TxtTocRule` / `txtTocRules` 表）。
public struct TxtTocRule: Codable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var id: Int64
    public var name: String
    public var rule: String
    public var replacement: String
    public var example: String?
    public var serialNumber: Int64
    public var enable: Bool

    public init(
        id: Int64 = 0,
        name: String = "",
        rule: String = "",
        replacement: String = "",
        example: String? = nil,
        serialNumber: Int64 = 0,
        enable: Bool = false
    ) {
        self.id = id
        self.name = name
        self.rule = rule
        self.replacement = replacement
        self.example = example
        self.serialNumber = serialNumber
        self.enable = enable
    }

    public static let databaseTableName = "txtTocRules"
}

/// 阅读记录（对应 Android `ReadRecord` / `readRecord` 表，复合主键 deviceId+bookName）。
public struct ReadRecord: Codable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var deviceId: String
    public var bookName: String
    public var readTime: Int64
    public var lastRead: Int64

    public init(deviceId: String = "", bookName: String = "", readTime: Int64 = 0, lastRead: Int64 = 0) {
        self.deviceId = deviceId
        self.bookName = bookName
        self.readTime = readTime
        self.lastRead = lastRead
    }

    public static let databaseTableName = "readRecord"
}

/// HTTP TTS 引擎配置（对应 Android `HttpTTS` / `httpTTS` 表）。
public struct HttpTTS: Codable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var id: Int64
    public var name: String
    public var url: String
    public var contentType: String?
    public var concurrentRate: String?
    public var loginUrl: String?
    public var loginUi: String?
    public var header: String?
    public var jsLib: String?
    public var enabledCookieJar: Bool?
    public var loginCheckJs: String?
    public var lastUpdateTime: Int64

    public init(
        id: Int64 = 0,
        name: String = "",
        url: String = "",
        contentType: String? = nil,
        concurrentRate: String? = nil,
        loginUrl: String? = nil,
        loginUi: String? = nil,
        header: String? = nil,
        jsLib: String? = nil,
        enabledCookieJar: Bool? = nil,
        loginCheckJs: String? = nil,
        lastUpdateTime: Int64 = 0
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.contentType = contentType
        self.concurrentRate = concurrentRate
        self.loginUrl = loginUrl
        self.loginUi = loginUi
        self.header = header
        self.jsLib = jsLib
        self.enabledCookieJar = enabledCookieJar
        self.loginCheckJs = loginCheckJs
        self.lastUpdateTime = lastUpdateTime
    }

    public static let databaseTableName = "httpTTS"
}

/// 通用 KV 缓存（对应 Android `Cache` / `caches` 表，主键 key）。
public struct Cache: Codable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var key: String
    public var value: String?
    public var deadline: Int64

    public init(key: String = "", value: String? = nil, deadline: Int64 = 0) {
        self.key = key
        self.value = value
        self.deadline = deadline
    }

    public static let databaseTableName = "caches"
}

/// Cookie（对应 Android `Cookie` / `cookies` 表，主键 url）。
public struct Cookie: Codable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var url: String
    public var cookie: String

    public init(url: String = "", cookie: String = "") {
        self.url = url
        self.cookie = cookie
    }

    public static let databaseTableName = "cookies"
}

/// 规则订阅（对应 Android `RuleSub` / `ruleSubs` 表）。
public struct RuleSub: Codable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var id: Int64?
    public var name: String
    public var url: String
    public var type: Int64
    public var customOrder: Int64
    public var autoUpdate: Bool
    public var update: Bool
    public var updateInterval: Int64
    public var silentUpdate: Bool
    public var js: String?
    public var showRule: String?
    public var sourceUrl: String?

    public init(
        id: Int64? = nil,
        name: String = "",
        url: String = "",
        type: Int64 = 0,
        customOrder: Int64 = 0,
        autoUpdate: Bool = false,
        update: Bool = false,
        updateInterval: Int64 = 0,
        silentUpdate: Bool = false,
        js: String? = nil,
        showRule: String? = nil,
        sourceUrl: String? = nil
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.type = type
        self.customOrder = customOrder
        self.autoUpdate = autoUpdate
        self.update = update
        self.updateInterval = updateInterval
        self.silentUpdate = silentUpdate
        self.js = js
        self.showRule = showRule
        self.sourceUrl = sourceUrl
    }

    public static let databaseTableName = "ruleSubs"

    /// AUTOINCREMENT 主键回填
    public mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

/// 词典规则（对应 Android `DictRule` / `dictRules` 表，主键 name）。
public struct DictRule: Codable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var name: String
    public var urlRule: String
    public var showRule: String
    public var enabled: Bool
    public var sortNumber: Int64

    public init(name: String = "", urlRule: String = "", showRule: String = "", enabled: Bool = true, sortNumber: Int64 = 0) {
        self.name = name
        self.urlRule = urlRule
        self.showRule = showRule
        self.enabled = enabled
        self.sortNumber = sortNumber
    }

    public static let databaseTableName = "dictRules"
}

/// 键盘快捷辅助（对应 Android `KeyboardAssist` / `keyboardAssists` 表，复合主键 type+key）。
public struct KeyboardAssist: Codable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var type: Int64
    public var key: String
    public var value: String
    public var serialNo: Int64

    public init(type: Int64 = 0, key: String = "", value: String = "", serialNo: Int64 = 0) {
        self.type = type
        self.key = key
        self.value = value
        self.serialNo = serialNo
    }

    public static let databaseTableName = "keyboardAssists"
}

/// Web 服务器配置（对应 Android `Server` / `servers` 表，主键 id）。
public struct Server: Codable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var id: Int64
    public var name: String
    public var type: String
    public var config: String?
    public var sortNumber: Int64

    public init(id: Int64 = 0, name: String = "", type: String = "", config: String? = nil, sortNumber: Int64 = 0) {
        self.id = id
        self.name = name
        self.type = type
        self.config = config
        self.sortNumber = sortNumber
    }

    public static let databaseTableName = "servers"
}
