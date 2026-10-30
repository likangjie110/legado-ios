import Foundation
import GRDB
import Testing
@testable import LegadoCore

/// 六条保存分支都必须传播 SQLite 错误，并回滚同批已经写入的行。
struct ImportServiceFailureTests {
    @Test(arguments: ImportFailureFixture.allCases)
    func readOnlyDatabaseReportsZeroCommitted(_ fixture: ImportFailureFixture) throws {
        let context = try ImportTestContext()
        try context.db.dbQueue.inDatabase { try $0.execute(sql: "PRAGMA query_only = ON") }

        let result = context.service.importText(fixture.json)

        #expect(result.kind == fixture.kind)
        #expect(result.count == 0)
        #expect(result.error != nil)
        #expect(try context.rowCount(fixture.table) == 0)
    }

    @Test(arguments: ImportFailureFixture.allCases)
    func secondWriteFailureRollsBackWholeBatch(_ fixture: ImportFailureFixture) throws {
        let context = try ImportTestContext()
        try context.rejectSecondWrite(fixture)

        let result = context.service.importText(fixture.json)

        #expect(result.count == 0)
        #expect(result.error?.contains("injected import failure") == true)
        #expect(try context.rowCount(fixture.table) == 0)
    }

    @Test func failedBatchPreservesPreviouslyStoredSource() throws {
        let context = try ImportTestContext()
        try context.service.sources.saveSource(BookSource(bookSourceUrl: "https://a", bookSourceName: "原值"))
        try context.rejectSecondWrite(.bookSource)

        let result = context.service.importText(ImportFailureFixture.bookSource.json)

        #expect(result.count == 0)
        #expect(result.error != nil)
        #expect(try context.service.sources.getSource("https://a")?.bookSourceName == "原值")
        #expect(try context.rowCount("book_sources") == 1)
    }

    @Test func ordinaryImportKeepsTolerantBookAndRssParsing() throws {
        let context = try ImportTestContext()
        let books = context.service.importText(#"[{"bookSourceUrl":"https://a","bookSourceName":"A","enabled":"1","ruleSearch":{"bookList":".book"}},{"bookSourceName":"缺 URL"},7]"#)
        let rss = context.service.importText(#"[{"sourceUrl":"https://rss","sourceName":"RSS"},{"sourceName":"缺 URL"},null]"#)

        #expect(books.error == nil)
        #expect(books.count == 1)
        #expect(rss.error == nil)
        #expect(rss.count == 1)
        #expect(try context.service.sources.getSource("https://a")?.ruleSearch == #"{"bookList":".book"}"#)
    }
}

enum ImportFailureFixture: String, CaseIterable {
    case bookSource, rssSource, replaceRule, txtTocRule, dictRule, httpTTS

    var kind: ImportKind { ImportKind(rawValue: rawValue)! }

    var table: String {
        switch self {
        case .bookSource: return "book_sources"
        case .rssSource: return "rssSources"
        case .replaceRule: return "replace_rules"
        case .txtTocRule: return "txtTocRules"
        case .dictRule: return "dictRules"
        case .httpTTS: return "httpTTS"
        }
    }

    var nameColumn: String {
        switch self {
        case .bookSource: return "bookSourceName"
        case .rssSource: return "sourceName"
        default: return "name"
        }
    }

    var json: String {
        switch self {
        case .bookSource:
            return #"[{"bookSourceUrl":"https://a","bookSourceName":"A"},{"bookSourceUrl":"https://b","bookSourceName":"B"}]"#
        case .rssSource:
            return #"[{"sourceUrl":"https://a","sourceName":"A"},{"sourceUrl":"https://b","sourceName":"B"}]"#
        case .replaceRule:
            return #"[{"name":"A","pattern":"a","replacement":"","scopeTitle":false,"scopeContent":true,"isEnabled":true,"isRegex":false,"timeoutMillisecond":3000,"sortOrder":0},{"name":"B","pattern":"b","replacement":"","scopeTitle":false,"scopeContent":true,"isEnabled":true,"isRegex":false,"timeoutMillisecond":3000,"sortOrder":1}]"#
        case .txtTocRule:
            return #"[{"id":1,"name":"A","rule":"a","replacement":"$1","serialNumber":0,"enable":true},{"id":2,"name":"B","rule":"b","replacement":"$1","serialNumber":1,"enable":true}]"#
        case .dictRule:
            return #"[{"name":"A","urlRule":"https://a","showRule":"$","enabled":true,"sortNumber":0},{"name":"B","urlRule":"https://b","showRule":"$","enabled":true,"sortNumber":1}]"#
        case .httpTTS:
            return #"[{"id":1,"name":"A","url":"https://a","contentType":"audio/mpeg","lastUpdateTime":0},{"id":2,"name":"B","url":"https://b","contentType":"audio/mpeg","lastUpdateTime":0}]"#
        }
    }
}

struct ImportTestContext {
    let db: AppDatabase
    let service: ImportService

    init(database: AppDatabase? = nil) throws {
        db = try database ?? AppDatabase.inMemory()
        service = ImportService(
            sources: BookSourceRepository(db: db.dbQueue), rss: RssRepository(db: db.dbQueue),
            search: SearchRepository(db: db.dbQueue), system: SystemRepository(db: db.dbQueue))
    }

    func rowCount(_ table: String) throws -> Int {
        try db.dbQueue.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM \(table)")! }
    }

    func rejectSecondWrite(_ fixture: ImportFailureFixture) throws {
        try db.dbQueue.write {
            try $0.execute(sql: """
                CREATE TRIGGER reject_second_import BEFORE INSERT ON \(fixture.table)
                WHEN NEW.\(fixture.nameColumn) = 'B'
                BEGIN SELECT RAISE(ABORT, 'injected import failure'); END
                """)
        }
    }
}
