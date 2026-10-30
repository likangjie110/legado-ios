import Testing
import Foundation
@testable import LegadoCore

/// WebDAV 自动备份调度（WebDavBackupScheduler）：间隔判断 + 保留策略 + 时间记录
@MainActor
struct WebDavBackupSchedulerTests {
    // 测试专用 UserDefaults（避免污染标准库；spm 测试进程独立）
    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "uitest.webdav.scheduler.\(UUID().uuidString)")!
    }

    @Test func disabledNeverRuns() {
        let defaults = makeDefaults()
        let scheduler = WebDavBackupScheduler(defaults: defaults, clock: { Date() })
        scheduler.config = WebDavBackupConfig(enabled: false, intervalHours: 24, keepLatest: 5)
        #expect(scheduler.shouldRun() == false)
    }

    @Test func enabledFirstRunRunsImmediately() {
        let defaults = makeDefaults()
        let scheduler = WebDavBackupScheduler(defaults: defaults, clock: { Date() })
        scheduler.config = WebDavBackupConfig(enabled: true, intervalHours: 24, keepLatest: 5)
        // 从未备份 → 立即
        #expect(scheduler.shouldRun() == true)
    }

    @Test func intervalRespected() {
        let defaults = makeDefaults()
        var now = Date(timeIntervalSince1970: 1_000_000)
        let scheduler = WebDavBackupScheduler(defaults: defaults, clock: { now })
        scheduler.config = WebDavBackupConfig(enabled: true, intervalHours: 24, keepLatest: 5)

        scheduler.markRun(now: now) // 记录上次备份
        #expect(scheduler.shouldRun() == false) // 未到 24h

        now = now.addingTimeInterval(23 * 3600)
        #expect(scheduler.shouldRun() == false) // 差 1h

        now = now.addingTimeInterval(2 * 3600)
        #expect(scheduler.shouldRun() == true) // 已超 24h
    }

    @Test func markRunUpdatesTimestamp() {
        let defaults = makeDefaults()
        var now = Date(timeIntervalSince1970: 2_000_000)
        let scheduler = WebDavBackupScheduler(defaults: defaults, clock: { now })
        scheduler.config = WebDavBackupConfig(enabled: true, intervalHours: 1, keepLatest: 5)

        scheduler.markRun(now: now)
        #expect(scheduler.shouldRun() == false)
        now = now.addingTimeInterval(3601)
        #expect(scheduler.shouldRun() == true)
        scheduler.markRun(now: now)
        #expect(scheduler.shouldRun() == false)
    }

    @Test func zeroIntervalCoercedToDefault() {
        // UI Stepper 最小 1；0 属非法值，getter 归一为默认 24
        let defaults = makeDefaults()
        let scheduler = WebDavBackupScheduler(defaults: defaults, clock: { Date() })
        scheduler.config = WebDavBackupConfig(enabled: true, intervalHours: 0, keepLatest: 5)
        #expect(scheduler.config.intervalHours == 24)
    }

    // MARK: - 保留策略

    @Test func pruneKeepsLatest() {
        let names = [
            "legado-1000000000000.json", // 最旧
            "legado-1000000003000.json",
            "legado-1000000002000.json",
            "legado-1000000004000.json", // 最新
        ]
        let toDelete = WebDavBackupScheduler.pruneFiles(names, keepLatest: 2)
        #expect(toDelete.count == 2)
        // 保留最新的 2 份（4000、3000），删除 2000、1000
        #expect(!toDelete.contains("legado-1000000004000.json"))
        #expect(!toDelete.contains("legado-1000000003000.json"))
        #expect(toDelete.contains("legado-1000000002000.json"))
        #expect(toDelete.contains("legado-1000000001000.json") == false) // 文件名是 1000000000000
    }

    @Test func pruneNoneWhenUnderLimit() {
        let names = ["legado-1.json", "legado-2.json", "legado-3.json"]
        #expect(WebDavBackupScheduler.pruneFiles(names, keepLatest: 5).isEmpty)
    }

    @Test func prunePreservesProgressAndUnrelatedFiles() {
        let names = ["legado-3000.json", "weird-name.txt", "legado-2000.json", "legado-progress.json",
                     "legado-1000.json", "other-9000.json", "legado-abc42.json", "legado-5.json.bak"]
        #expect(WebDavBackupScheduler.pruneFiles(names, keepLatest: 2) == ["legado-1000.json"])
    }

    @Test func timestampExtraction() {
        #expect(WebDavBackupScheduler.timestamp("legado-1690000000000.json") == 1_690_000_000_000)
        #expect(WebDavBackupScheduler.timestamp("no-digits") == 0)
    }
}
