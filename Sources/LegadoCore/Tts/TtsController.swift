import Foundation
import AVFoundation

/// TTS 引擎抽象（可替换：AVSpeech / HTTP TTS / 测试 Fake）
public protocol TtsEngine: AnyObject {
    func speak(_ text: String, rate: Float, pitch: Float, volume: Float)
    func pause()
    func resume()
    func stop()
    var isSpeaking: Bool { get }
    /// 一段读完回调（取消也算读完）
    var onFinished: (() -> Void)? { get set }
    /// 当前朗读到达某个子范围回调（AVSpeech `willSpeakRange`；单位：当前朗读段内 UTF-16）
    var onWillSpeakRange: ((NSRange) -> Void)? { get set }
}

/// AVSpeechSynthesizer 实现（系统朗读）
public final class AVSpeechTtsEngine: NSObject, TtsEngine, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    public var onFinished: (() -> Void)?

    public override init() {
        super.init()
        synthesizer.delegate = self
    }

    public var onWillSpeakRange: ((NSRange) -> Void)?

    public func speak(_ text: String, rate: Float = 0.5, pitch: Float = 1.0, volume: Float = 1.0) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = rate
        utterance.pitchMultiplier = pitch
        utterance.volume = volume
        synthesizer.speak(utterance)
    }

    public func pause() {
        synthesizer.pauseSpeaking(at: .word)
    }

    public func resume() {
        synthesizer.continueSpeaking()
    }

    public func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    public var isSpeaking: Bool {
        synthesizer.isSpeaking
    }

    // MARK: - AVSpeechSynthesizerDelegate

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onFinished?()
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        onFinished?()
    }

    public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange, utterance: AVSpeechUtterance) {
        onWillSpeakRange?(characterRange)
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
    /// 状态变化回调（state, index）
    public var onStateChange: ((State, Int) -> Void)?
    /// 当前朗读子范围回调（AVSpeech willSpeakRange；单位：当前朗读段内 UTF-16）
    public var onCurrentRange: ((NSRange) -> Void)?

    public var rate: Float = 0.5
    public var pitch: Float = 1.0
    public var volume: Float = 1.0

    private let engine: any TtsEngine
    private let clock: () -> Date
    private var texts: [String] = []
    /// 定时停止截止时刻（nil 未开启）
    public private(set) var timerDeadline: Date?

    public init(engine: any TtsEngine, clock: @escaping () -> Date = { Date() }) {
        self.engine = engine
        self.clock = clock
        engine.onFinished = { [weak self] in
            self?.speakNext()
        }
        engine.onWillSpeakRange = { [weak self] range in
            self?.onCurrentRange?(range)
        }
    }

    /// 开始朗读文本序列（index：从第几段开始）
    public func start(_ texts: [String], from index: Int = 0) {
        self.texts = texts
        currentIndex = min(max(index, 0), max(texts.count - 1, 0))
        state = .playing
        notify()
        speakCurrent()
    }

    public func pause() {
        guard state == .playing else { return }
        engine.pause()
        state = .paused
        notify()
    }

    public func resume() {
        guard state == .paused else { return }
        engine.resume()
        state = .playing
        notify()
    }

    public func stop() {
        engine.stop()
        state = .idle
        currentIndex = 0
        notify()
    }

    public var isActive: Bool { state != .idle }

    /// 朗读段数（App 层显示「第 x/y 段」）
    public var segmentCount: Int { texts.count }

    /// 跳转到指定段并朗读（上一段/下一段；抑制 stop 触发 speakNext）
    public func jump(to index: Int) {
        guard !texts.isEmpty else { return }
        let target = min(max(index, 0), texts.count - 1)
        currentIndex = target
        let finished = engine.onFinished
        engine.onFinished = nil
        engine.stop()
        engine.onFinished = finished
        state = .playing
        notify()
        speakCurrent()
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

    private func speakCurrent() {
        guard currentIndex < texts.count else {
            state = .idle
            currentIndex = 0
            notify()
            return
        }
        engine.speak(texts[currentIndex], rate: rate, pitch: pitch, volume: volume)
    }

    private func speakNext() {
        guard state != .idle else { return }
        currentIndex += 1
        if currentIndex < texts.count {
            state = .playing
            notify()
            speakCurrent()
        } else {
            state = .idle
            currentIndex = 0
            notify()
        }
    }

    private func notify() {
        onStateChange?(state, currentIndex)
    }
}
