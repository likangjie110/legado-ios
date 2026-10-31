import Foundation

/// 远程播放命令（锁屏 / 耳机键）的控制者标识：同一时刻只允许一个控制者生效。
public enum AudioCommandOwner: Hashable, Sendable {
    /// 朗读（TTS）
    case tts
    /// 音频书（每次打开音频书页面一个实例，旧页面不会抢走控制权）
    case audioBook(UUID)
}

/// 远程命令控制权栈（纯逻辑，无 MediaPlayer 依赖）：后控制者接管，
/// 释放后回退到上一个仍登记的控制者，保证音频书与朗读不会同时占用远程命令。
public struct AudioCommandOwnership: Equatable, Sendable {
    private var stack: [AudioCommandOwner] = []

    public init() {}

    /// 当前生效的控制者（nil 表示无人接管）。
    public var active: AudioCommandOwner? { stack.last }

    /// 登记并接管远程命令；重复登记只更新位置，不产生重复项。
    public mutating func claim(_ owner: AudioCommandOwner) {
        stack.removeAll { $0 == owner }
        stack.append(owner)
    }

    /// 释放控制权；只移除该控制者自身的登记，返回是否真的移除。
    @discardableResult
    public mutating func release(_ owner: AudioCommandOwner) -> Bool {
        let before = stack.count
        stack.removeAll { $0 == owner }
        return stack.count != before
    }

    /// 该控制者当前是否生效。
    public func isActive(_ owner: AudioCommandOwner) -> Bool {
        active == owner
    }
}
