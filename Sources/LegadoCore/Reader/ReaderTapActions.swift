import Foundation

/// 九宫格点击动作配置（3×3，行优先）。
///
/// 与 `ReaderTapZone` 的分工：`ReaderTapZone` 只负责「坐标 → 格子」，本类型负责
/// 「格子 → 动作」。配置以 JSON 字符串持久化到 UserDefaults，解码失败或数量不符时
/// 回退到默认配置，保证旧安装升级后行为不变。
public struct ReaderTapActions: Equatable, Sendable {
    /// 固定 9 格（3×3，行优先：左上、中上、右上、左中、中中、右中、左下、中下、右下）。
    public static let slotCount = 9

    public private(set) var slots: [ReaderTapAction]

    /// 用动作列表构造；数量不足补 `.none`，超出截断，避免持久化数据损坏导致越界。
    public init(slots: [ReaderTapAction]) {
        var fixed = Array(slots.prefix(Self.slotCount))
        if fixed.count < Self.slotCount {
            fixed.append(contentsOf: Array(repeating: .none, count: Self.slotCount - fixed.count))
        }
        self.slots = fixed
    }

    /// 默认九宫：左列上一页、中列菜单、右列下一页（与新增九宫格之前的既有行为一致）。
    public static let `default` = ReaderTapActions(
        slots: [
            .prevPage, .toggleMenu, .nextPage,
            .prevPage, .toggleMenu, .nextPage,
            .prevPage, .toggleMenu, .nextPage,
        ])

    /// 按行列取动作（行列越界返回 `.none`）。
    public func action(row: Int, column: Int) -> ReaderTapAction {
        guard (0..<3).contains(row), (0..<3).contains(column) else { return .none }
        return slots[row * 3 + column]
    }

    /// 替换某一格动作，返回新配置（保持值语义，便于 SwiftUI 绑定）。
    public func replacing(row: Int, column: Int, with action: ReaderTapAction) -> ReaderTapActions {
        guard (0..<3).contains(row), (0..<3).contains(column) else { return self }
        var next = slots
        next[row * 3 + column] = action
        return ReaderTapActions(slots: next)
    }

    /// 解码持久化 JSON；空串、非法 JSON、数组元素未知时整组回退默认。
    /// 未知动作不允许静默降级为 `.none`，否则用户会看到"配了却不响"。
    public static func decode(_ raw: String) -> ReaderTapActions {
        guard !raw.isEmpty, let data = raw.data(using: .utf8) else { return .default }
        guard let values = try? JSONDecoder().decode([String].self, from: data) else { return .default }
        let actions = values.compactMap(ReaderTapAction.init(rawValue:))
        guard actions.count == values.count else { return .default }
        return ReaderTapActions(slots: actions)
    }

    /// 编码为持久化 JSON；编码失败回退空串（解码时空串即默认配置）。
    public func encoded() -> String {
        let values = slots.map(\.rawValue)
        guard let data = try? JSONEncoder().encode(values) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}
