import Foundation
import Testing
@testable import LegadoCore

@Suite("ShelfAutoRefreshPolicy")
struct ShelfAutoRefreshPolicyTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    @Test("从不检查则到期")
    func neverCheckedDue() {
        #expect(ShelfAutoRefreshPolicy.shouldRefresh(
            bookLastCheckTime: 0, now: now, intervalMinutes: 30))
    }

    @Test("未到间隔不刷新")
    func notDue() {
        let last = Int64(now.timeIntervalSince1970 * 1000) - (10 * 60_000)
        #expect(!ShelfAutoRefreshPolicy.shouldRefresh(
            bookLastCheckTime: last, now: now, intervalMinutes: 30))
    }

    @Test("超过间隔触发")
    func due() {
        let last = Int64(now.timeIntervalSince1970 * 1000) - (31 * 60_000)
        #expect(ShelfAutoRefreshPolicy.shouldRefresh(
            bookLastCheckTime: last, now: now, intervalMinutes: 30))
    }

    @Test("间隔夹紧到最小值")
    func clampMin() {
        #expect(ShelfAutoRefreshPolicy.clampInterval(1) == ShelfAutoRefreshPolicy.minIntervalMinutes)
    }
}
