import Foundation
import GRDB
import Testing
@testable import LegadoCore

struct ShareInboxConsumerTests {
    @Test func successfulTaskIsCommittedThenDeleted() throws {
        let context = try ImportTestContext()
        let container = try makeContainer()
        defer { try? FileManager.default.removeItem(at: container) }
        let url = try ShareImportInbox.enqueue(text: ImportFailureFixture.bookSource.json, in: container)

        let result = ShareInboxConsumer(importService: context.service).consume(in: container)

        #expect(result.imported == 2)
        #expect(result.processed == 1)
        #expect(result.failures.isEmpty)
        #expect(try context.rowCount("book_sources") == 2)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func databaseFailureKeepsTaskAndRetryCommitsOnce() throws {
        let context = try ImportTestContext()
        let container = try makeContainer()
        defer { try? FileManager.default.removeItem(at: container) }
        let url = try ShareImportInbox.enqueue(text: ImportFailureFixture.replaceRule.json, in: container)
        try context.db.dbQueue.inDatabase { try $0.execute(sql: "PRAGMA query_only = ON") }

        let failed = ShareInboxConsumer(importService: context.service).consume(in: container)

        #expect(failed.imported == 0)
        #expect(failed.processed == 0)
        #expect(failed.failures.count == 1)
        #expect(try context.rowCount("replace_rules") == 0)
        #expect(FileManager.default.fileExists(atPath: url.path))
        try context.db.dbQueue.inDatabase { try $0.execute(sql: "PRAGMA query_only = OFF") }

        let retried = ShareInboxConsumer(importService: context.service).consume(in: container)

        #expect(retried.imported == 2)
        #expect(retried.processed == 1)
        #expect(retried.failures.isEmpty)
        #expect(try context.rowCount("replace_rules") == 2)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func cacheDeletionDoesNotDuplicateIdlessRulesAfterReopeningDatabase() throws {
        let container = try makeContainer()
        defer { try? FileManager.default.removeItem(at: container) }
        let path = container.appendingPathComponent("test.sqlite").path
        let context = try ImportTestContext(database: AppDatabase.open(at: path))
        let url = try ShareImportInbox.enqueue(text: ImportFailureFixture.replaceRule.json, in: container)
        let failingCleanup = ShareInboxConsumer(importService: context.service, removeItem: { _ in
            throw CocoaError(.fileWriteNoPermission)
        })

        let first = failingCleanup.consume(in: container)

        #expect(first.imported == 2)
        #expect(first.processed == 0)
        #expect(first.failures.count == 1)
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(try context.rowCount("replace_rules") == 2)
        #expect(try context.rowCount("share_import_receipts") == 1)
        _ = try CacheRepository(db: context.db.dbQueue).cleanupExpired()
        try context.db.dbQueue.write { try $0.execute(sql: "DELETE FROM caches") }

        let reopened = try ImportTestContext(database: AppDatabase.open(at: path))
        let retried = ShareInboxConsumer(importService: reopened.service).consume(in: container)

        #expect(retried.imported == 0)
        #expect(retried.processed == 1)
        #expect(retried.failures.isEmpty)
        #expect(try reopened.rowCount("replace_rules") == 2)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(try reopened.rowCount("share_import_receipts") == 0)
    }

    @Test func receiptWriteFailureRollsBackRulesAndKeepsTask() throws {
        let context = try ImportTestContext()
        let container = try makeContainer()
        defer { try? FileManager.default.removeItem(at: container) }
        let url = try ShareImportInbox.enqueue(text: ImportFailureFixture.replaceRule.json, in: container)
        try context.db.dbQueue.write {
            try $0.execute(sql: """
                CREATE TRIGGER reject_receipt BEFORE INSERT ON share_import_receipts
                BEGIN SELECT RAISE(ABORT, 'injected receipt failure'); END
                """)
        }

        let failed = ShareInboxConsumer(importService: context.service).consume(in: container)

        #expect(failed.imported == 0)
        #expect(failed.failures.first?.message.contains("injected receipt failure") == true)
        #expect(try context.rowCount("replace_rules") == 0)
        #expect(FileManager.default.fileExists(atPath: url.path))

        try context.db.dbQueue.write { try $0.execute(sql: "DROP TRIGGER reject_receipt") }
        let retried = ShareInboxConsumer(importService: context.service).consume(in: container)
        #expect(retried.imported == 2)
        #expect(retried.failures.isEmpty)
        #expect(try context.rowCount("replace_rules") == 2)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func receiptDeleteFailureLeavesNoPendingTaskOrDuplicateRules() throws {
        let context = try ImportTestContext()
        let container = try makeContainer()
        defer { try? FileManager.default.removeItem(at: container) }
        let url = try ShareImportInbox.enqueue(text: ImportFailureFixture.replaceRule.json, in: container)
        try context.db.dbQueue.write {
            try $0.execute(sql: """
                CREATE TRIGGER reject_receipt_delete BEFORE DELETE ON share_import_receipts
                BEGIN SELECT RAISE(ABORT, 'injected receipt cleanup failure'); END
                """)
        }
        let consumer = ShareInboxConsumer(importService: context.service)

        let first = consumer.consume(in: container)

        #expect(first.imported == 2)
        #expect(first.processed == 1)
        #expect(first.failures.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(try context.rowCount("share_import_receipts") == 1)
        #expect(consumer.consume(in: container).isEmpty)
        #expect(try context.rowCount("replace_rules") == 2)
    }

    @Test func staleSnapshotCannotReapplyAfterTaskAndReceiptCleanup() throws {
        let context = try ImportTestContext()
        let container = try makeContainer()
        defer { try? FileManager.default.removeItem(at: container) }
        let url = try ShareImportInbox.enqueue(text: ImportFailureFixture.replaceRule.json, in: container)
        // 模拟另一消费者已读取文件，但直到首个消费者完成文件/收据清理后才获得数据库写锁。
        let snapshot = try #require(ShareImportInbox.pendingItems(in: container).first)
        let first = ShareInboxConsumer(importService: context.service).consume(in: container)
        #expect(first.imported == 2)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(try context.rowCount("share_import_receipts") == 0)

        let stale = context.service.importShareItem(snapshot)

        #expect(stale.count == 0)
        #expect(stale.error == nil)
        #expect(try context.rowCount("replace_rules") == 2)
        #expect(try context.rowCount("share_import_receipts") == 0)
    }

    @Test func twoConsumersCannotApplySameIdlessRulesConcurrently() async throws {
        let context = try ImportTestContext()
        let container = try makeContainer()
        defer { try? FileManager.default.removeItem(at: container) }
        _ = try ShareImportInbox.enqueue(text: ImportFailureFixture.replaceRule.json, in: container)
        let enteredCleanup = DispatchSemaphore(value: 0)
        let releaseCleanup = DispatchSemaphore(value: 0)
        let firstConsumer = ShareInboxConsumer(importService: context.service, removeItem: { item in
            enteredCleanup.signal()
            guard releaseCleanup.wait(timeout: .now() + 5) == .success else {
                throw CocoaError(.userCancelled)
            }
            try ShareImportInbox.remove(item)
        })
        let firstTask = Task.detached { firstConsumer.consume(in: container) }
        defer { releaseCleanup.signal() }
        #expect(enteredCleanup.wait(timeout: .now() + 5) == .success)

        let overlapping = await Task.detached {
            ShareInboxConsumer(importService: context.service).consume(in: container)
        }.value
        releaseCleanup.signal()
        let first = await firstTask.value

        #expect(overlapping.isBusy)
        #expect(overlapping.imported == 0)
        #expect(overlapping.processed == 0)
        #expect(first.imported == 2)
        #expect(first.failures.isEmpty)
        #expect(try context.rowCount("replace_rules") == 2)
        #expect(ShareImportInbox.pendingItems(in: container).isEmpty)
    }

    @Test func legacyFileIsConsumedAndChangedLegacyContentIsANewTask() throws {
        let context = try ImportTestContext()
        let container = try makeContainer()
        defer { try? FileManager.default.removeItem(at: container) }
        let legacy = container.appendingPathComponent(ShareImportInbox.legacyFileName)
        try Data(ImportFailureFixture.bookSource.json.utf8).write(to: legacy)
        let consumer = ShareInboxConsumer(importService: context.service)

        let first = consumer.consume(in: container)

        #expect(first.imported == 2)
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
        try Data(#"{"bookSourceUrl":"https://new","bookSourceName":"new"}"#.utf8).write(to: legacy)
        let next = consumer.consume(in: container)
        #expect(next.imported == 1)
        #expect(next.failures.isEmpty)
        #expect(try context.rowCount("book_sources") == 3)
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
    }

    @Test func identicalLegacyDeliveryAfterCompletionCanBeImportedAgain() throws {
        let context = try ImportTestContext()
        let container = try makeContainer()
        defer { try? FileManager.default.removeItem(at: container) }
        let legacy = container.appendingPathComponent(ShareImportInbox.legacyFileName)
        let text = ImportFailureFixture.replaceRule.json
        try Data(text.utf8).write(to: legacy)
        let consumer = ShareInboxConsumer(importService: context.service)
        #expect(consumer.consume(in: container).imported == 2)

        try Data(text.utf8).write(to: legacy)
        let next = consumer.consume(in: container)

        #expect(next.imported == 2)
        #expect(next.failures.isEmpty)
        #expect(try context.rowCount("replace_rules") == 4)
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
    }

    @Test func failedLegacyTaskRemainsRetryable() throws {
        let context = try ImportTestContext()
        let container = try makeContainer()
        defer { try? FileManager.default.removeItem(at: container) }
        let legacy = container.appendingPathComponent(ShareImportInbox.legacyFileName)
        try Data(ImportFailureFixture.bookSource.json.utf8).write(to: legacy)
        try context.rejectSecondWrite(.bookSource)

        let failed = ShareInboxConsumer(importService: context.service).consume(in: container)

        #expect(failed.imported == 0)
        #expect(failed.failures.count == 1)
        #expect(ShareImportInbox.pendingItems(in: container).map(\.text) == [ImportFailureFixture.bookSource.json])
        #expect(try context.rowCount("book_sources") == 0)
        try context.db.dbQueue.write { try $0.execute(sql: "DROP TRIGGER reject_second_import") }
        let retried = ShareInboxConsumer(importService: context.service).consume(in: container)
        #expect(retried.imported == 2)
        #expect(retried.failures.isEmpty)
        #expect(ShareImportInbox.pendingItems(in: container).isEmpty)
    }

    @Test func malformedTaskStaysWhileOtherTasksSucceed() throws {
        let context = try ImportTestContext()
        let container = try makeContainer()
        defer { try? FileManager.default.removeItem(at: container) }
        let bad = try ShareImportInbox.enqueue(text: "malformed", in: container)
        let good = try ShareImportInbox.enqueue(text: ImportFailureFixture.bookSource.json, in: container)

        let result = ShareInboxConsumer(importService: context.service).consume(in: container)

        #expect(result.imported == 2)
        #expect(result.processed == 1)
        #expect(result.failures.map(\.url) == [bad])
        #expect(FileManager.default.fileExists(atPath: bad.path))
        #expect(!FileManager.default.fileExists(atPath: good.path))
    }

    @Test func unreadableTaskIsReportedAndRetained() throws {
        let context = try ImportTestContext()
        let container = try makeContainer()
        defer { try? FileManager.default.removeItem(at: container) }
        let bad = try ShareImportInbox.enqueue(text: "placeholder", in: container)
        try Data([0xFF, 0xFE, 0xFF]).write(to: bad)

        let result = ShareInboxConsumer(importService: context.service).consume(in: container)

        #expect(result.imported == 0)
        #expect(result.failures.map(\.url) == [bad])
        #expect(FileManager.default.fileExists(atPath: bad.path))
    }

    private func makeContainer() throws -> URL {
        let container = FileManager.default.temporaryDirectory.appendingPathComponent("consumer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
        return container
    }
}
