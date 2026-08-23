import SwiftUI

/// 弹幕条目（B15-a）：按时间戳在视频上方滚动显示。
struct DanmakuItem: Identifiable {
    let id: Int
    /// 触发时间（秒，相对视频开头）
    let time: Double
    /// 弹幕文本
    let text: String
    /// 颜色（nil 表示默认白色）
    let color: Color?

    /// 本地 mock 弹幕数据：真实源（房间 / 弹幕 API）后续可替换。
    static func mockDanmaku() -> [DanmakuItem] {
        let texts = [
            String(localized: "前方高能！"), String(localized: "哈哈哈哈"), String(localized: "这也太好看了吧"), String(localized: "打卡打卡"),
            String(localized: "经典重读"), String(localized: "BGM 好评"), String(localized: "泪目了"), String(localized: "这就没了？"),
            String(localized: "up 主加油"), String(localized: "三连支持"), String(localized: "刷到停不下来"), String(localized: "好活当赏"),
        ]
        // 0..60s 均匀散布，保证演示时很快能看到弹幕出现。
        let times: [Double] = [1, 4, 7, 11, 16, 22, 28, 35, 43, 50, 56, 60]
        let palette: [Color?] = [nil, .yellow, .cyan, .green, .orange, .purple, .pink, .white]
        let count = min(texts.count, times.count)
        return (0..<count).map { i in
            DanmakuItem(
                id: i,
                time: times[i],
                text: texts[i],
                color: palette[i % palette.count]
            )
        }
    }
}

/// 视频弹幕层（B15-a）：自右向左横向滚动。按 `item.time` 触发，`isPlaying == false` 时冻结（暂停）。
///
/// 实现：`TimelineView(.animation)` 提供逐帧刷新；内部用「锚点」把播放时间映射到墙钟，
/// 在两次周期时间观察之间做平滑位移，暂停时回退到锚点时间实现冻结。
struct DanmakuView: View {
    let items: [DanmakuItem]
    /// 是否正在播放：false 时弹幕冻结。
    let isPlaying: Bool
    /// 视频当前播放时间（秒）。
    let currentTime: Double

    /// 单条弹幕越过屏幕的时间（秒）。
    private let travelDuration: Double = 8
    /// 竖向轨道数（避免多条弹幕重叠）。
    private let laneCount = 4
    private let laneHeight: CGFloat = 30

    /// 锚点：`anchorWall` 时刻对应的播放时间为 `anchorTime`。
    @State private var anchorTime: Double
    @State private var anchorWall = Date()

    /// 用当前播放时间初始化锚点，避免暂停在非零时刻时冻结在 0。
    init(items: [DanmakuItem], isPlaying: Bool, currentTime: Double) {
        self.items = items
        self.isPlaying = isPlaying
        self.currentTime = currentTime
        _anchorTime = State(initialValue: currentTime)
    }

    var body: some View {
        TimelineView(.animation) { context in
            let effective = effectiveTime(now: context.date)
            GeometryReader { geo in
                let width = geo.size.width
                ZStack(alignment: .topLeading) {
                    ForEach(activeItems(effective: effective)) { item in
                        Text(item.text)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(item.color ?? .white)
                            .shadow(color: .black.opacity(0.8), radius: 1, x: 0, y: 1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.black.opacity(0.25), in: Capsule())
                            .position(
                                x: xPosition(progress: progress(for: item, effective: effective), width: width),
                                y: yPosition(item: item)
                            )
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
            }
        }
        // 周期时间观察更新时重锚：用真实播放时间校正（0.1s 一跳），滑动本身由墙钟插值保持平滑。
        .onChange(of: currentTime) { newTime in
            anchorTime = newTime
            anchorWall = Date()
        }
        // 播放/暂停切换重锚：暂停时冻结在锚点；恢复时用当前播放时间作为新锚点。
        .onChange(of: isPlaying) { _ in
            anchorTime = currentTime
            anchorWall = Date()
        }
        // 首次出现/重新打开弹幕：用当前播放时间重锚（覆盖暂停在非零时刻的情况）。
        .onAppear {
            anchorTime = currentTime
            anchorWall = Date()
        }
    }

    /// 归一化播放时间：播放时按墙钟外推，暂停时冻结在锚点。
    private func effectiveTime(now: Date) -> Double {
        isPlaying ? anchorTime + now.timeIntervalSince(anchorWall) : anchorTime
    }

    /// 当前正在屏幕上的弹幕（已触发且未滚出）。
    private func activeItems(effective: Double) -> [DanmakuItem] {
        items.filter { item in
            let e = effective - item.time
            return e >= 0 && e <= travelDuration
        }
    }

    /// 单条弹幕滚动进度 0..1。
    private func progress(for item: DanmakuItem, effective: Double) -> Double {
        let e = effective - item.time
        return min(max(e / travelDuration, 0), 1)
    }

    /// 横向位移：progress 0 在右缘外，1 在左缘外。
    private func xPosition(progress: Double, width: CGFloat) -> CGFloat {
        let overhang: CGFloat = 180 // 预留文本宽度，保证完全移入/移出
        let startX = width + overhang
        let endX = -overhang
        return startX - CGFloat(progress) * (startX - endX)
    }

    /// 竖向轨道：按条目 id 归入固定轨道，避免多条重叠。
    private func yPosition(item: DanmakuItem) -> CGFloat {
        let topMargin: CGFloat = 44 // 让开顶部章节标题
        return topMargin + CGFloat(abs(item.id) % laneCount) * laneHeight
    }
}
