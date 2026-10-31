import Foundation
import Testing

@testable import LegadoCore

@Suite("DanmakuLaneAllocator")
struct DanmakuLaneAllocatorTests {
    /// 构造弹幕条目：mode 用 Bilibili 原始值（1 滚动右→左 / 4 底部 / 5 顶部 / 6 滚动左→右）。
    private func entry(_ id: Int, _ time: Double, _ mode: Int) -> DanmakuEntry {
        DanmakuEntry(id: id, time: time, text: "弹幕\(id)", mode: mode)
    }

    /// 断言同一区域内每条轨道上的展示窗口互不重叠（按时间排序后逐个比较）。
    private func expectNoOverlap(
        _ entries: [DanmakuEntry],
        _ lanes: [Int: Int],
        duration: Double,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let windows = entries.compactMap { entry -> (lane: Int, start: Double, end: Double)? in
            guard let lane = lanes[entry.id] else { return nil }
            return (lane, entry.time, entry.time + duration)
        }
        for i in windows.indices {
            for j in windows.indices where j > i && windows[i].lane == windows[j].lane {
                let first = windows[i]
                let second = windows[j]
                let overlaps = first.start < second.end && second.start < first.end
                #expect(overlaps == false, "同轨窗口重叠：\(first) / \(second)", sourceLocation: sourceLocation)
            }
        }
    }

    @Test func emptyInputYieldsEmptyMapping() {
        let lanes = DanmakuLaneAllocator.allocate([], scrollLaneCount: 4, fixedLaneCount: 2)
        #expect(lanes.scroll.isEmpty)
        #expect(lanes.top.isEmpty)
        #expect(lanes.bottom.isEmpty)
    }

    @Test func zeroLaneCountAllocatesNothing() {
        let entries = [entry(0, 0, 1), entry(1, 0, 5)]
        let lanes = DanmakuLaneAllocator.allocate(entries, scrollLaneCount: 0, fixedLaneCount: 0)
        #expect(lanes.scroll.isEmpty)
        #expect(lanes.top.isEmpty)
        #expect(lanes.bottom.isEmpty)
    }

    @Test func simultaneousScrollDanmakuUseDistinctLanes() {
        let entries = (0..<4).map { entry($0, 10, 1) }
        let lanes = DanmakuLaneAllocator.allocate(entries, scrollLaneCount: 4, fixedLaneCount: 2)
        #expect(Set(lanes.scroll.values) == Set([0, 1, 2, 3]))
        expectNoOverlap(entries, lanes.scroll, duration: 8)
    }

    @Test func scrollAndFixedUseSeparateRegions() {
        // 同一时刻的滚动 / 顶部 / 底部弹幕各占自己的区域，轨号从 0 开始且互不干扰。
        let scroll = [entry(0, 20, 1), entry(1, 20, 6)]
        let top = [entry(2, 20, 5), entry(3, 20, 5)]
        let bottom = [entry(4, 20, 4)]
        let lanes = DanmakuLaneAllocator.allocate(
            scroll + top + bottom, scrollLaneCount: 2, fixedLaneCount: 2
        )
        #expect(Set(lanes.scroll.keys) == [0, 1])
        #expect(Set(lanes.top.keys) == [2, 3])
        #expect(Set(lanes.bottom.keys) == [4])
        // 顶部两条同刻弹幕不能挤在同一轨；底部区域独立从 0 轨开始。
        #expect(Set(lanes.top.values) == [0, 1])
        #expect(lanes.bottom[4] == 0)
        #expect(Set(lanes.scroll.values) == [0, 1])
    }

    @Test func laneReusesOnlyAfterWindowEnds() {
        // 两条滚动弹幕窗口为 8s：间隔 8s 可复用同一轨，间隔 7s 不行。
        let stable = DanmakuLaneAllocator.allocate(
            [entry(0, 0, 1), entry(1, 8, 1)], scrollLaneCount: 1, fixedLaneCount: 0
        )
        #expect(stable.scroll[0] == 0)
        #expect(stable.scroll[1] == 0)

        let tooClose = DanmakuLaneAllocator.allocate(
            [entry(0, 0, 1), entry(1, 7, 1)], scrollLaneCount: 2, fixedLaneCount: 0
        )
        #expect(tooClose.scroll[0] != tooClose.scroll[1])
    }

    @Test func overflowReusesEarliestReleasedLane() {
        // 只有 2 条轨道、3 条时间窗重叠的弹幕：第 3 条复用最早释放的 0 轨（窗口 0…8 < 1…9），
        // 保证不丢弹幕。
        let entries = [entry(0, 0, 1), entry(1, 1, 1), entry(2, 2, 1)]
        let lanes = DanmakuLaneAllocator.allocate(entries, scrollLaneCount: 2, fixedLaneCount: 0)
        #expect(lanes.scroll[0] == 0)
        #expect(lanes.scroll[1] == 1)
        #expect(lanes.scroll[2] == 0)
    }

    @Test func fixedWindowsFollowFixedDuration() {
        // 固定弹幕停留 4s：t=4 可复用 0 轨；滚动弹幕同一时间仍在窗口内，不当作空闲。
        let fixed = DanmakuLaneAllocator.allocate(
            [entry(0, 0, 5), entry(1, 4, 5)], scrollLaneCount: 0, fixedLaneCount: 1
        )
        #expect(fixed.top[0] == 0)
        #expect(fixed.top[1] == 0)

        let scroll = DanmakuLaneAllocator.allocate(
            [entry(0, 0, 6), entry(1, 4, 6)], scrollLaneCount: 1, fixedLaneCount: 0
        )
        // 只有 1 条滚动轨道时仍复用，但时间窗（0…8 与 4…12）确实重叠。
        #expect(scroll.scroll[0] == 0)
        #expect(scroll.scroll[1] == 0)
    }

    @Test func unknownModeFallsBackToScrollRegion() {
        let lanes = DanmakuLaneAllocator.allocate(
            [entry(0, 1, 99)], scrollLaneCount: 3, fixedLaneCount: 1
        )
        #expect(lanes.scroll[0] == 0)
        #expect(lanes.top.isEmpty)
        #expect(lanes.bottom.isEmpty)
    }

    @Test func allocationIsOrderIndependent() {
        let entries = [entry(0, 5, 1), entry(1, 0, 1), entry(2, 10, 1)]
        let forward = DanmakuLaneAllocator.allocate(entries, scrollLaneCount: 2, fixedLaneCount: 0)
        let reversed = DanmakuLaneAllocator.allocate(Array(entries.reversed()), scrollLaneCount: 2, fixedLaneCount: 0)
        #expect(forward == reversed)
        expectNoOverlap(entries, forward.scroll, duration: 8)
    }
}
