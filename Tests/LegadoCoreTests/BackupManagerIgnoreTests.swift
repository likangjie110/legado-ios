import Foundation
import Testing
import GRDB
@testable import LegadoCore

struct BackupManagerIgnoreTests {

    /// 用 `BackupManager.export` 构造一段含四类数据的备份 payload（全字段，可解码）。
    private func makePayload() throws -> Data {
        let source = try AppDatabase.inMemory()
        try source.dbQueue.write { db in
            try Book(bookUrl: "https://a", name: "书").grdbUpsert(db)
            try Chapter(url: "https://a/c1", title: "第1章", baseUrl: "https://a", bookUrl: "https://a", index: 0)
                .grdbInsert(db, onConflict: .replace)
            try BookSource(bookSourceUrl: "https://s", bookSourceName: "源").grdbUpsert(db)
            try BookGroup(groupId: 1, groupName: "分组").grdbUpsert(db)
        }
        return try BackupManager.export(database: source)
    }

    @Test func ignoreBookSourcesLeavesSourcesEmptyButRestImported() throws {
        let target = try AppDatabase.inMemory()
        let data = try makePayload()

        let count = try BackupManager.importBackup(data: data, database: target, ignore: [.bookSources])

        #expect(count == 1, "忽略书源时仍应返回导入的书籍数")
        #expect(try BookRepository(db: target.dbQueue).allBooks().map(\.bookUrl) == ["https://a"])
        #expect(try BookSourceRepository(db: target.dbQueue).allSources().isEmpty, "忽略 .bookSources 后书源应为空")
        #expect(try BookSourceRepository(db: target.dbQueue).allGroups().count == 1, "分组仍应导入")
        #expect(try BookRepository(db: target.dbQueue).chapters(bookUrl: "https://a").count == 1, "章节仍应导入")
    }

    @Test func emptyIgnoreImportsEverything() throws {
        let target = try AppDatabase.inMemory()
        let data = try makePayload()

        let count = try BackupManager.importBackup(data: data, database: target, ignore: [])

        #expect(count == 1)
        #expect(try BookRepository(db: target.dbQueue).allBooks().count == 1)
        #expect(try BookSourceRepository(db: target.dbQueue).allSources().count == 1)
        #expect(try BookSourceRepository(db: target.dbQueue).allGroups().count == 1)
        #expect(try BookRepository(db: target.dbQueue).chapters(bookUrl: "https://a").count == 1)
    }

    @Test func defaultIgnoreIsBackwardCompatible() throws {
        let target = try AppDatabase.inMemory()
        let data = try makePayload()

        let count = try BackupManager.importBackup(data: data, database: target)

        #expect(count == 1)
        #expect(try BookRepository(db: target.dbQueue).allBooks().count == 1)
        #expect(try BookSourceRepository(db: target.dbQueue).allSources().count == 1)
    }

    @Test func reimportSameDataIsIdempotent() throws {
        let target = try AppDatabase.inMemory()
        let data = try makePayload()

        _ = try BackupManager.importBackup(data: data, database: target)
        let count = try BackupManager.importBackup(data: data, database: target)

        #expect(count == 1, "重复导入同数据不抛错且书籍数稳定")
        #expect(try BookRepository(db: target.dbQueue).allBooks().count == 1)
        #expect(try BookSourceRepository(db: target.dbQueue).allSources().count == 1)
        #expect(try BookRepository(db: target.dbQueue).chapters(bookUrl: "https://a").count == 1)
    }
}
