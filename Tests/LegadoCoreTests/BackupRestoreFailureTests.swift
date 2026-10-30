import Testing
import Foundation
import GRDB
@testable import LegadoCore

/// 恢复失败路径：解析失败必须在写事务之前失败，不得留下部分导入的数据。
struct BackupRestoreFailureTests {

    private func seededDatabase() throws -> (AppDatabase, BookRepository) {
        let app = try AppDatabase.inMemory()
        let books = BookRepository(db: app.dbQueue)
        try books.saveBook(Book(bookUrl: "https://x/keep", name: "保留"))
        return (app, books)
    }

    @Test func corruptJSONFailsWithoutWriting() throws {
        let (app, books) = try seededDatabase()
        #expect(throws: (any Error).self) {
            try BackupManager.importBackup(data: Data("{not-json".utf8), database: app)
        }
        #expect(try books.getBook("https://x/keep")?.name == "保留")
        #expect(try books.allBooks().count == 1)
    }

    @Test func missingRequiredFieldFailsClosed() throws {
        let (app, books) = try seededDatabase()
        // 缺 bookSources / bookGroups 字段
        #expect(throws: (any Error).self) {
            try BackupManager.importBackup(
                data: Data(#"{"books":[],"chapters":[]}"#.utf8), database: app)
        }
        #expect(try books.allBooks().count == 1)
    }

    @Test func emptyPayloadIsValidAndKeepsExistingData() throws {
        let (app, books) = try seededDatabase()
        let payload = Data(#"{"books":[],"chapters":[],"bookSources":[],"bookGroups":[]}"#.utf8)
        let count = try BackupManager.importBackup(data: payload, database: app)
        #expect(count == 0)
        #expect(try books.allBooks().count == 1)
    }
}
