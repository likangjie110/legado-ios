import Testing
import Foundation
@testable import LegadoCore

/// 阅读时长统计（ReadRecordTracker）
@MainActor
struct ReadRecordTrackerTests {
    let app: AppDatabase
    let repo: SystemRepository

    init() throws {
        app = try AppDatabase.inMemory()
        repo = SystemRepository(db: app.dbQueue)
    }

    @Test func accumulatesAcrossFlushes() throws {
        var current = Date(timeIntervalSince1970: 1_000_000)
        let tracker = ReadRecordTracker(repo: repo, now: { current })

        tracker.start(bookName: "测试书")
        current = current.addingTimeInterval(65)
        tracker.flush()
        current = current.addingTimeInterval(35)
        tracker.flush()

        let record = try repo.readRecord(deviceId: tracker.deviceId, bookName: "测试书")
        #expect(record?.readTime == 100)
        #expect(record?.lastRead == Int64(current.timeIntervalSince1970 * 1000))
    }

    @Test func continuesAfterReopen() throws {
        var current = Date(timeIntervalSince1970: 2_000_000)
        let tracker = ReadRecordTracker(repo: repo, now: { current })
        tracker.start(bookName: "书")
        current = current.addingTimeInterval(30)
        tracker.stop()

        let tracker2 = ReadRecordTracker(repo: repo, now: { current })
        tracker2.start(bookName: "书")
        current = current.addingTimeInterval(20)
        tracker2.stop()

        let record = try repo.readRecord(deviceId: tracker2.deviceId, bookName: "书")
        #expect(record?.readTime == 50)
    }

    @Test func subSecondNotWritten() throws {
        var current = Date(timeIntervalSince1970: 3_000_000)
        let tracker = ReadRecordTracker(repo: repo, now: { current })
        tracker.start(bookName: "书")
        current = current.addingTimeInterval(0.5)
        tracker.flush()
        #expect(try repo.readRecord(deviceId: tracker.deviceId, bookName: "书") == nil)
    }

    @Test func stopWritesElapsed() throws {
        var current = Date(timeIntervalSince1970: 4_000_000)
        let tracker = ReadRecordTracker(repo: repo, now: { current })
        tracker.start(bookName: "书")
        current = current.addingTimeInterval(10)
        tracker.stop()
        #expect(try repo.readRecord(deviceId: tracker.deviceId, bookName: "书")?.readTime == 10)
    }
}
