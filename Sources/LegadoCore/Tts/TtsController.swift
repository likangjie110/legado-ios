import Foundation
import AVFoundation

/// TTS 引擎抽象（可替换：AVSpeech / HTTP TTS / 测试 Fake）
public protocol TtsEngine: AnyObject {
    func speak(_ text: String, rate: Float, pitch: Float, volume: Float)
    func pause()
    func resume()
    func stop()
    var isSpeaking: Bool { get }
    /// 当前段自然结束回调；stop/取消不得被当作自然结束。
    var onFinished: (() -> Void)? { get set }
    /// 当前朗读到达某个子范围回调（AVSpeech `willSpeakRange`；单位：当前朗读段内 UTF-16）
    var onWillSpeakRange: ((NSRange) -> Void)? { get set }
}

/// AVSpeechSynthesizer 实现（系统朗读）
public final class AVSpeechTtsEngine: NSObject, TtsEngine, AVSpeechSynthesizerDelegate {
    private let synthesizer: AVSpeechSynthesizer
    private var currentUtterance: AVSpeechUtterance?
    private var currentFinished: (() -> Void)?
    private var currentRange: ((NSRange) -> Void)?
    public var onFinished: (() -> Void)?

    public override convenience init() {
        self.init(synthesizer: AVSpeechSynthesizer())
    }

    init(synthesizer: AVSpeechSynthesizer) {
        self.synthesizer = synthesizer
        super.init()
        synthesizer.delegate = self
    }

    public var onWillSpeakRange: ((NSRange) -> Void)?

    public func speak(_ text: String, rate: Float = 0.5, pitch: Float = 1.0, volume: Float = 1.0) {
        stop()
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = rate
        utterance.pitchMultiplier = pitch
        utterance.volume = volume
        currentUtterance = utterance
        currentFinished = onFinished
        currentRange = onWillSpeakRange
        synthesizer.speak(utterance)
    }

    public func pause() {
        synthesizer.pauseSpeaking(at: .word)
    }

    public func resume() {
        synthesizer.continueSpeaking()
    }

    public func stop() {
        // 先失效身份，stopSpeaking 同步或迟到的 didCancel/didFinish 都不能进入新队列。
        clearUtterance()
        synthesizer.stopSpeaking(at: .immediate)
    }

    public var isSpeaking: Bool {
        synthesizer.isSpeaking
    }

    // MARK: - AVSpeechSynthesizerDelegate

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        guard synthesizer === self.synthesizer, utterance === currentUtterance else { return }
        let finished = currentFinished
        clearUtterance()
        finished?()
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        guard synthesizer === self.synthesizer, utterance === currentUtterance else { return }
        clearUtterance()
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange, utterance: AVSpeechUtterance) {
        guard synthesizer === self.synthesizer, utterance === currentUtterance else { return }
        currentRange?(characterRange)
    }

    private func clearUtterance() {
        currentUtterance = nil
        currentFinished = nil
        currentRange = nil
    }
}

/// TTS 队列控制器：文本序列逐段朗读，自动推进。
/// 纯逻辑可测（配合 FakeTtsEngine；定时停止可注入时钟）。
public final class TtsController {
    public enum State: Equatable {
        case idle, playing, paused
    }

    public private(set) var state: State = .idle
    public private(set) var currentIndex = 0
    /// 朗读会话身份；自然结束和暂停恢复保留，start/stop/jump 使旧异步操作失效。
    public private(set) var sessionID = UUID()
    /// 状态变化回调（state, index）
    public var onStateChange: ((State, Int) -> Void)?
    /// 队列自然结束回调（读到末段之后；手动 stop/暂停不触发）。
    /// 用于阅读器自动续章——必须与「停止/取消」区分，否则用户停止朗读会误切下一章。
    public var onComplete: (() -> Void)?
    /// 当前朗读子范围回调（AVSpeech willSpeakRange；单位：当前朗读段内 UTF-16）
    public var onCurrentRange: ((NSRange) -> Void)?

    public var rate: Float = 0.5
    public var pitch: Float = 1.0
    public var volume: Float = 1.0

    private let engine: any TtsEngine
    private let clock: () -> Date
    private var texts: [String] = []
    private var utteranceID: UUID?
    private var completionPending = false
    /// 定时停止截止时刻（nil 未开启）
    public private(set) var timerDeadline: Date?

    public init(engine: any TtsEngine, clock: @escaping () -> Date = { Date() }) {
        self.engine = engine
        self.clock = clock
    }

    /// 开始朗读文本序列（index：从第几段开始）
    public func start(_ texts: [String], from index: Int = 0) {
        invalidateSpeech()
        self.texts = texts
        currentIndex = min(max(index, 0), max(texts.count - 1, 0))
        state = .playing
        let session = sessionID
        notify()
        speakCurrent(in: session)
    }

    public func pause() {
        guard state == .playing else { return }
        state = .paused
        engine.pause()
        notify()
    }

    public func resume() {
        guard state == .paused else { return }
        state = .playing
        if completionPending {
            completionPending = false
            utteranceID = nil
            speakNext()
        } else {
            engine.resume()
            notify()
        }
    }

    public func stop() {
        state = .idle
        currentIndex = 0
        invalidateSpeech()
        notify()
    }

    public var isActive: Bool { state != .idle }

    /// 朗读段数（App 层显示「第 x/y 段」）
    public var segmentCount: Int { texts.count }

    /// 跳转到指定段并创建新会话；无文本时也使等待中的续章失效。
    public func jump(to index: Int) {
        invalidateSpeech()
        guard !texts.isEmpty else { return }
        let target = min(max(index, 0), texts.count - 1)
        currentIndex = target
        state = .playing
        let session = sessionID
        notify()
        speakCurrent(in: session)
    }

    // MARK: - 定时停止（P1-4）

    /// 开启定时停止：从当前时刻起 `seconds` 秒后自动停止（≤0 视为取消）。
    public func startTimer(_ seconds: Int) {
        timerDeadline = seconds > 0 ? clock().addingTimeInterval(TimeInterval(seconds)) : nil
    }

    public func cancelTimer() {
        timerDeadline = nil
    }

    /// 检查定时（App 层每秒调用）；到点自动停止并清除定时。
    public func tick(now: Date? = nil) {
        guard let deadline = timerDeadline else { return }
        let current = now ?? clock()
        guard current >= deadline else { return }
        timerDeadline = nil
        stop()
    }

    // MARK: - 私有

    private func invalidateSpeech() {
        sessionID = UUID()
        utteranceID = nil
        completionPending = false
        engine.onFinished = nil
        engine.onWillSpeakRange = nil
        engine.stop()
    }

    private func speakCurrent(in session: UUID) {
        guard sessionID == session, state == .playing else { return }
        guard currentIndex < texts.count else {
            state = .idle
            currentIndex = 0
            notify()
            return
        }
        let utterance = UUID()
        utteranceID = utterance
        // 每段捕获会话及段身份，兼容原有无参数回调的 TtsEngine / Fake。
        engine.onFinished = { [weak self] in
            guard let self, self.sessionID == session,
                  self.utteranceID == utterance, self.state != .idle else { return }
            // 已确认属于当前段的结束可能与暂停同时到达；暂停时不推进，恢复时消费一次。
            if self.state == .paused {
                self.completionPending = true
                return
            }
            self.utteranceID = nil
            self.speakNext()
        }
        engine.onWillSpeakRange = { [weak self] range in
            guard let self, self.sessionID == session,
                  self.utteranceID == utterance, self.state == .playing else { return }
            self.onCurrentRange?(range)
        }
        engine.speak(texts[currentIndex], rate: rate, pitch: pitch, volume: volume)
    }

    private func speakNext() {
        // 仅「播放中」的段结束才算自然推进；暂停/停止/取消均不得推进
        guard state == .playing else { return }
        let session = sessionID
        currentIndex += 1
        if currentIndex < texts.count {
            state = .playing
            notify()
            speakCurrent(in: session)
        } else {
            state = .idle
            currentIndex = 0
            engine.onFinished = nil
            engine.onWillSpeakRange = nil
            notify()
            if sessionID == session { onComplete?() }
        }
    }

    private func notify() {
        onStateChange?(state, currentIndex)
    }
}
