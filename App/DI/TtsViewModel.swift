import Foundation
import LegadoCore
import SwiftUI

/// TTS 的 SwiftUI 桥接（TtsController 为纯逻辑类）。
@MainActor
final class TtsViewModel: ObservableObject {
    @Published private(set) var state: TtsController.State = .idle
    @Published private(set) var currentIndex = 0
    @Published var rate: Float = UserDefaults.standard.object(forKey: "tts_rate") as? Float ?? 0.5
    @Published var pitch: Float = UserDefaults.standard.object(forKey: "tts_pitch") as? Float ?? 1.0
    /// 定时停止剩余秒数（nil 未开启；P1-4）
    @Published private(set) var timerRemaining: Int?
    /// 朗读队列自然结束回调（用于阅读器自动切章）
    var onFinished: ((UUID) -> Void)?
    /// 是否为「朗读选中」短读（结束时不应自动切下一章）
    private(set) var isReadingSelection = false
    /// 当前朗读句在整章文本中的全局 UTF-16 范围（nil 未朗读；用于高亮与自动翻页；4.6）
    @Published private(set) var highlightRange: NSRange?
    /// 当前朗读段落下标（整章段落序列下标；4.6）
    @Published private(set) var highlightParagraph: Int?

    private var controller: TtsController
    private var texts: [String] = []
    /// 当前朗读整章的句子/段落映射（4.6）。朗读选中片段时为 nil。
    private var segments: ReadAloudSegments?
    private var timerTask: Task<Void, Never>?
    /// 远程命令（锁屏 / 耳机键）控制者身份：朗读激活时接管，回到 idle 立即释放。
    private let remoteOwner = AudioCommandOwner.tts
    /// 音频中断的恢复判定（Core 纯逻辑；App 只做通知接线）。
    private var interruptionPolicy = TtsAudioInterruptionPolicy()

    init(engine: (any TtsEngine)? = nil) {
        if let engine {
            controller = TtsController(engine: engine)
        } else {
            controller = TtsController(engine: AVSpeechTtsEngine())
        }
        controller.rate = UserDefaults.standard.object(forKey: "tts_rate") as? Float ?? 0.5
        controller.pitch = UserDefaults.standard.object(forKey: "tts_pitch") as? Float ?? 1.0
        wireController()
        wireInterruptions()
    }

    /// 切换 TTS 引擎（如 HTTP TTS 配置）
    func setEngine(_ engine: any TtsEngine) {
        let wasActive = controller.isActive
        controller.stop()
        controller = TtsController(engine: engine)
        controller.rate = rate
        controller.pitch = pitch
        wireController()
        if wasActive, !texts.isEmpty {
            controller.start(texts)
        }
    }

    /// 统一接线控制器回调（初始化/切换引擎共用）。
    private func wireController() {
        controller.onStateChange = { [weak self] state, index in
            guard let self else { return }
            self.state = state
            self.currentIndex = index
            self.updateRemoteCommandOwnership(state)
            if state == .idle {
                self.highlightRange = nil
                self.highlightParagraph = nil
            } else if state == .playing {
                self.updateParagraphHighlight(index)
            }
        }
        // 自动续章只响应队列自然结束；手动 stop 不再触发（停止朗读不应跳到下一章）
        let wiredController = controller
        controller.onComplete = { [weak self, weak wiredController] in
            guard let self, let wiredController, self.controller === wiredController else { return }
            self.onFinished?(wiredController.sessionID)
        }
        controller.onCurrentRange = { [weak self] range in
            self?.handleSpeakRange(range)
        }
    }

    // MARK: - 远程命令与音频中断（锁屏 / 耳机键 / 来电）

    /// 远程命令归属：朗读播放或暂停时接管锁屏与耳机键，回到 idle 立即释放给音频书。
    private func updateRemoteCommandOwnership(_ state: TtsController.State) {
        guard state != .idle else {
            AudioNowPlayingManager.shared.release(remoteOwner)
            return
        }
        AudioNowPlayingManager.shared.claim(
            remoteOwner,
            handlers: RemoteCommandHandlers(
                play: { [weak self] in self?.toggle() },
                pause: { [weak self] in self?.toggle() },
                next: { [weak self] in self?.nextSegment() },
                previous: { [weak self] in self?.previousSegment() }
            ))
    }

    /// 音频中断接线（AudioSessionManager 已在主线程回调）。
    private func wireInterruptions() {
        AudioSessionManager.onInterruptionBegan = { [weak self] in
            self?.handleInterruptionBegan()
        }
        AudioSessionManager.onInterruptionEnded = { [weak self] shouldResume in
            self?.handleInterruptionEnded(shouldResume: shouldResume)
        }
    }

    /// 中断开始：仅在朗读中时暂停（恢复意愿由 Core 策略记录）。
    private func handleInterruptionBegan() {
        let wasPlaying = controller.state == .playing
        guard interruptionPolicy.interruptionBegan(isPlaying: wasPlaying) else { return }
        controller.pause()
    }

    /// 中断结束：只有「中断开始时在朗读 + 系统建议恢复 + 仍停在中断造成的暂停」才恢复。
    private func handleInterruptionEnded(shouldResume: Bool) {
        let resume = interruptionPolicy.interruptionEnded(
            shouldResume: shouldResume,
            isPaused: controller.state == .paused
        )
        guard resume else { return }
        controller.resume()
    }

    /// 朗读文本（按段落分段；整章，启用高亮映射）
    func speak(_ text: String) {
        isReadingSelection = false
        enqueue(text, buildHighlight: true)
    }

    /// 朗读选中的一段/一词（短读；结束后不自动切章，见 advanceForTTS 的 isReadingSelection 分支）。
    /// 不进入整章高亮映射（highlightRange 置空，避免错误高亮）。
    func speakSelection(_ text: String) {
        isReadingSelection = true
        enqueue(text, buildHighlight: false)
    }

    private func enqueue(_ text: String, buildHighlight: Bool) {
        let paragraphs = text.components(separatedBy: "\n").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }
        guard !paragraphs.isEmpty else { return }
        texts = paragraphs
        if buildHighlight {
            segments = ReadAloudMapper.segments(for: text)
            highlightParagraph = nil
            highlightRange = nil
        } else {
            segments = nil
            highlightRange = nil
            highlightParagraph = nil
        }
        controller.rate = rate
        controller.pitch = pitch
        controller.start(texts)
    }

    /// 取消「朗读选中」标记（读完或手动停止后调用）。
    func clearSelectionReading() {
        isReadingSelection = false
    }

    func toggle() {
        switch controller.state {
        case .idle:
            guard !texts.isEmpty else { return }
            controller.start(texts)
        case .playing:
            // 手动暂停撤销中断自动恢复意愿（中断结束不得擅自恢复）。
            interruptionPolicy.userCancelledResume()
            controller.pause()
        case .paused:
            controller.resume()
        }
    }

    func stop() {
        // 手动停止同样撤销恢复意愿；状态回调释放远程命令控制权。
        interruptionPolicy.userCancelledResume()
        controller.stop()
    }

    /// 当前朗读段数
    var segmentCount: Int { texts.count }

    /// 当前朗读段下标（整章段落序列下标；供高亮定位）
    var currentParagraph: Int { controller.currentIndex }

    // MARK: - 朗读高亮映射（4.6）

    /// 随段切换更新「当前段落」级高亮（在 willSpeakRange 尚未给出的间隙按段渲染）。
    private func updateParagraphHighlight(_ index: Int) {
        guard let segments else { return }
        highlightParagraph = index
        highlightRange = segments.paragraphGlobalRange(index)
    }

    /// AVSpeech willSpeakRange：把段内范围映射为整章句子范围并发布。
    private func handleSpeakRange(_ range: NSRange) {
        guard !isReadingSelection, let segments else { return }
        guard let sentence = segments.sentence(forParagraph: controller.currentIndex, rangeInParagraph: range) else { return }
        highlightRange = sentence.globalRange
        highlightParagraph = sentence.paragraphIndex
    }

    /// 下一段（越界无操作）
    func nextSegment() {
        controller.jump(to: currentIndex + 1)
    }

    /// 上一段（越界无操作）
    func previousSegment() {
        controller.jump(to: currentIndex - 1)
    }

    /// 开启定时停止（分钟），超时自动停止；0 取消（P1-4）
    func startTimer(minutes: Int) {
        controller.startTimer(minutes * 60)
        updateRemaining()
        startTicking()
    }

    func cancelTimer() {
        controller.cancelTimer()
        timerRemaining = nil
        timerTask?.cancel()
        timerTask = nil
    }

    /// 每秒检查定时并刷新剩余时间
    private func startTicking() {
        timerTask?.cancel()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self else { return }
                self.controller.tick()
                self.updateRemaining()
            }
        }
    }

    private func updateRemaining() {
        guard let deadline = controller.timerDeadline else {
            timerRemaining = nil
            return
        }
        let remain = Int(deadline.timeIntervalSince(Date()))
        timerRemaining = max(remain, 0)
    }

    var isActive: Bool { controller.isActive }
    /// 自然完成保持身份；停止、重启、跳段或换引擎使等待中的自动续章失效。
    var sessionID: UUID { controller.sessionID }
}
