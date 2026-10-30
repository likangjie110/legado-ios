import Foundation
import Testing
@testable import LegadoCore

@Suite("VolumePageTurner")
struct VolumePageTurnerTests {
    private func makeTurner(now: @escaping () -> Date) -> VolumePageTurner {
        let turner = VolumePageTurner(clock: now)
        turner.isEnabled = true
        return turner
    }

    @Test("音量 + 映射下一页")
    func volumeUpForward() {
        let turner = makeTurner(now: { Date() })
        #expect(turner.onVolumeChange(isUp: true) == .forward)
    }

    @Test("音量 − 映射上一页")
    func volumeDownBackward() {
        let turner = makeTurner(now: { Date() })
        #expect(turner.onVolumeChange(isUp: false) == .backward)
    }

    @Test("防抖窗口内忽略后续事件")
    func debounce() {
        var now = Date(timeIntervalSince1970: 1000)
        let turner = makeTurner(now: { now })
        #expect(turner.onVolumeChange(isUp: true) == .forward)
        now = now.addingTimeInterval(0.1)
        #expect(turner.onVolumeChange(isUp: true) == nil)
    }

    @Test("超过防抖窗口后接受下一事件")
    func afterDebounce() {
        var now = Date(timeIntervalSince1970: 1000)
        let turner = makeTurner(now: { now })
        #expect(turner.onVolumeChange(isUp: true) == .forward)
        now = now.addingTimeInterval(0.5)
        #expect(turner.onVolumeChange(isUp: false) == .backward)
    }

    @Test("方向可反装")
    func invertible() {
        let turner = makeTurner(now: { Date() })
        turner.forwardOnUp = false
        #expect(turner.onVolumeChange(isUp: true) == .backward)
    }

    @Test("未启用返回 nil")
    func disabled() {
        let turner = VolumePageTurner()
        #expect(turner.onVolumeChange(isUp: true) == nil)
    }
}
