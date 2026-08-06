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
}

/// AVSpeechSynthesizer 实现（系统朗读）
public final class AVSpeechTtsEngine: NSObject, TtsEngine, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    public var onFinished: (() -> Void)?

    public override init() {
        super.init()
        synthesizer.delegate = self
    }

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
}

/// TTS 队列控制器：文本序列逐段朗读，自动推进。
/// 纯逻辑可测（配合 FakeTtsEngine）。
public final class TtsController {
    public enum State: Equatable {
        case idle, playing, paused
    }

    public private(set) var state: State = .idle
    public private(set) var currentIndex = 0
    /// 状态变化回调（state, index）
    public var onStateChange: ((State, Int) -> Void)?

    public var rate: Float = 0.5
    public var pitch: Float = 1.0
    public var volume: Float = 1.0

    private let engine: any TtsEngine
    private var texts: [String] = []

    public init(engine: any TtsEngine) {
        self.engine = engine
        engine.onFinished = { [weak self] in
            self?.speakNext()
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
