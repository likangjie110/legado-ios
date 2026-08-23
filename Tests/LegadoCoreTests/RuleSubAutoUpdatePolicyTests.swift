import Foundation
import Testing
@testable import LegadoCore

@Suite("RuleSubAutoUpdatePolicy")
struct RuleSubAutoUpdatePolicyTests {
    private let now = Date(timeIntervalSince1970: 2_000_000)

    @Test("从未更新则更新")
    func neverUpdated() {
        #expect(RuleSubAutoUpdatePolicy.shouldUpdate(
            lastUpdateMs: 0, now: now, intervalHours: 24))
    }

    @Test("未到间隔不更新")
    func notDue() {
        let last = Int64(now.timeIntervalSince1970 * 1000) - (10 * 3600_000)
        #expect(!RuleSubAutoUpdatePolicy.shouldUpdate(
            lastUpdateMs: last, now: now, intervalHours: 24))
    }

    @Test("超过间隔触发")
    func due() {
        let last = Int64(now.timeIntervalSince1970 * 1000) - (25 * 3600_000)
        #expect(RuleSubAutoUpdatePolicy.shouldUpdate(
            lastUpdateMs: last, now: now, intervalHours: 24))
    }
}
