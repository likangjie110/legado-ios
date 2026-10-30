import Foundation
import Testing
@testable import LegadoCore

@Suite("ReaderAutoPager")
struct ReaderAutoPagerTests {

    @Test("interval 夹紧")
    func clamp() {
        #expect(ReaderAutoPager.clampInterval(1) == 3)
        #expect(ReaderAutoPager.clampInterval(8) == 8)
        #expect(ReaderAutoPager.clampInterval(100) == 60)
    }

    @Test("未运行/暂停不翻页")
    func notRunning() {
        let now = Date(timeIntervalSince1970: 1000)
        #expect(!ReaderAutoPager.shouldTurn(
            now: now, lastFire: nil, intervalSeconds: 5,
            isRunning: false, isPaused: false))
        #expect(!ReaderAutoPager.shouldTurn(
            now: now, lastFire: nil, intervalSeconds: 5,
            isRunning: true, isPaused: true))
    }

    @Test("首次与到点翻页")
    func fireTiming() {
        let t0 = Date(timeIntervalSince1970: 1000)
        #expect(ReaderAutoPager.shouldTurn(
            now: t0, lastFire: nil, intervalSeconds: 5,
            isRunning: true, isPaused: false))
        #expect(!ReaderAutoPager.shouldTurn(
            now: t0.addingTimeInterval(4), lastFire: t0, intervalSeconds: 5,
            isRunning: true, isPaused: false))
        #expect(ReaderAutoPager.shouldTurn(
            now: t0.addingTimeInterval(5), lastFire: t0, intervalSeconds: 5,
            isRunning: true, isPaused: false))
    }

    @Test("nextFireDate")
    func nextFire() {
        let t0 = Date(timeIntervalSince1970: 100)
        let next = ReaderAutoPager.nextFireDate(lastFire: t0, intervalSeconds: 8)
        #expect(next.timeIntervalSince1970 == 108)
    }
}
