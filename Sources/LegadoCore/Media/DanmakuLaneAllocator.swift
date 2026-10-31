import Foundation

/// 弹幕轨道分配（纯逻辑，无 UI 依赖；供 `DanmakuView` 的竖向布局使用）。
///
/// 轨道分三个互不干扰的区域，避免滚动弹幕与顶部/底部固定弹幕压在同一行：
/// - 顶部固定弹幕：屏幕顶部边缘轨区；
/// - 滚动弹幕：屏幕中段轨区；
/// - 底部固定弹幕：屏幕底部边缘轨区。
///
/// 同一区域同一条轨道上，两条弹幕的展示窗口（`[time, time + duration]`）不得重叠；
/// 轨区数量不足时退回「最早释放」的轨道复用，宁可复用也不丢弹幕。
public enum DanmakuLaneAllocator {
    /// 展示窗口时长（与视图的滚动划过时间、固定停留时间保持一致）。
    public struct Timing: Equatable, Sendable {
        /// 滚动弹幕从入画到出画的时长（秒）
        public let scroll: Double
        /// 顶部/底部固定弹幕的停留时长（秒）
        public let fixed: Double

        public init(scroll: Double = 8, fixed: Double = 4) {
            self.scroll = scroll
            self.fixed = fixed
        }
    }

    /// 分配结果：每个区域的 `弹幕 id → 该区域轨号（从 0 开始）`。
    /// 三个区域各自从 0 编号，视图按弹幕模式取对应区域的轨号再换算纵向坐标。
    public struct Lanes: Equatable, Sendable {
        public let scroll: [Int: Int]
        public let top: [Int: Int]
        public let bottom: [Int: Int]

        public init(scroll: [Int: Int] = [:], top: [Int: Int] = [:], bottom: [Int: Int] = [:]) {
            self.scroll = scroll
            self.top = top
            self.bottom = bottom
        }
    }

    /// 按时间窗为每条弹幕分配轨道。
    /// - Parameters:
    ///   - entries: 弹幕条目（顺序不限，内部按触发时间排序）
    ///   - scrollLaneCount: 滚动弹幕可用轨道数（<=0 时滚动弹幕不分配轨道）
    ///   - fixedLaneCount: 顶部 / 底部固定弹幕各自的轨道数（<=0 时不分配轨道）
    ///   - timing: 展示窗口时长
    public static func allocate(
        _ entries: [DanmakuEntry],
        scrollLaneCount: Int,
        fixedLaneCount: Int,
        timing: Timing = Timing()
    ) -> Lanes {
        var scroll: [(id: Int, start: Double, end: Double)] = []
        var top: [(id: Int, start: Double, end: Double)] = []
        var bottom: [(id: Int, start: Double, end: Double)] = []
        for entry in entries {
            // 未知模式按右→左滚动处理，与视图的降级行为一致。
            switch DanmakuMode(rawValue: entry.mode) ?? .scrollRL {
            case .scrollRL, .scrollLR:
                scroll.append((entry.id, entry.time, entry.time + timing.scroll))
            case .top:
                top.append((entry.id, entry.time, entry.time + timing.fixed))
            case .bottom:
                bottom.append((entry.id, entry.time, entry.time + timing.fixed))
            }
        }
        return Lanes(
            scroll: assign(scroll, laneCount: scrollLaneCount),
            top: assign(top, laneCount: fixedLaneCount),
            bottom: assign(bottom, laneCount: fixedLaneCount)
        )
    }

    /// 贪心分配：优先落到仍空闲（上一窗口已结束）的最小轨号，保证画面靠上紧凑；
    /// 没有空闲轨道时复用最早释放的轨道，平局取最小轨号。
    private static func assign(
        _ windows: [(id: Int, start: Double, end: Double)],
        laneCount: Int
    ) -> [Int: Int] {
        guard laneCount > 0, !windows.isEmpty else { return [:] }
        let ordered = windows.sorted { first, second in
            first.start == second.start ? first.id < second.id : first.start < second.start
        }
        // laneEnds[i] 为第 i 条轨道上最后一条弹幕的展示结束时间。
        var laneEnds = [Double](repeating: -.infinity, count: laneCount)
        var result: [Int: Int] = [:]
        for window in ordered {
            var lane = laneEnds.firstIndex { $0 <= window.start }
            if lane == nil {
                lane = laneEnds.indices.min { laneEnds[$0] < laneEnds[$1] }
            }
            guard let lane else { continue }
            laneEnds[lane] = window.end
            result[window.id] = lane
        }
        return result
    }
}
