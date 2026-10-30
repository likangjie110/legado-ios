import Foundation
import AVFoundation

/// HTTP TTS 引擎（等价 Android HttpReadAloudService）。
///
/// 规则：`HttpTTS.url` 模板（`{{speakText}}` 占位替换 + URL 编码），
/// 请求音频字节后经 AVAudioPlayer 播放。
public final class HttpTtsEngine: NSObject, TtsEngine, AVAudioPlayerDelegate {
    private let client: HttpClient
    private let template: String
    private let headers: [String: String]
    private let makePlayer: (Data) throws -> AVAudioPlayer
    private var player: AVAudioPlayer?
    private var requestTask: Task<Void, Never>?
    private var requestID = UUID()
    private var playerRequestID: UUID?
    private var playerFinished: (() -> Void)?
    private var isPaused = false

    public var onFinished: (() -> Void)?
    /// HTTP TTS 无句级范围回调，保持协议兼容（朗读高亮回退为段级）。
    public var onWillSpeakRange: ((NSRange) -> Void)?

    public convenience init(httpTts: HttpTTS, client: HttpClient = HttpClient()) {
        self.init(httpTts: httpTts, client: client, makePlayer: { try AVAudioPlayer(data: $0) })
    }

    init(httpTts: HttpTTS, client: HttpClient, makePlayer: @escaping (Data) throws -> AVAudioPlayer) {
        self.client = client
        self.template = httpTts.url
        self.headers = HttpTtsEngine.parseHeaders(httpTts.header)
        self.makePlayer = makePlayer
        super.init()
    }

    public func speak(_ text: String, rate: Float, pitch: Float, volume: Float) {
        stop()
        let url = Self.buildURL(template: template, text: text)
        let request = requestID
        let finished = onFinished
        // 请求期间不强持有引擎；销毁、stop 和下一次 speak 都能取消挂起任务。
        requestTask = Task { @MainActor [weak self, client, headers, makePlayer] in
            do {
                let (data, _) = try await client.rawData(url: url, headers: headers)
                guard !Task.isCancelled, let self, self.requestID == request else { return }
                let player = try makePlayer(data)
                player.delegate = self
                player.volume = volume
                player.prepareToPlay()
                guard !Task.isCancelled, self.requestID == request else { return }
                self.requestTask = nil
                self.player = player
                self.playerRequestID = request
                self.playerFinished = finished
                if !self.isPaused { player.play() }
            } catch {
                guard !Task.isCancelled, let self, self.requestID == request else { return }
                self.requestTask = nil
                self.requestID = UUID()
                finished?()
            }
        }
    }

    public func pause() {
        isPaused = true
        player?.pause()
    }

    public func resume() {
        isPaused = false
        player?.play()
    }

    public func stop() {
        requestID = UUID()
        requestTask?.cancel()
        requestTask = nil
        playerRequestID = nil
        playerFinished = nil
        player?.delegate = nil
        player?.stop()
        player = nil
        isPaused = false
    }

    deinit {
        requestTask?.cancel()
        player?.delegate = nil
        player?.stop()
    }

    public var isSpeaking: Bool {
        player?.isPlaying ?? false
    }

    // MARK: - AVAudioPlayerDelegate

    public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        guard self.player === player, playerRequestID == requestID else { return }
        let finished = playerFinished
        player.delegate = nil
        self.player = nil
        playerRequestID = nil
        playerFinished = nil
        requestID = UUID()
        finished?()
    }

    // MARK: - 工具

    /// 构建 TTS URL：替换 `{{speakText}}` 并 URL 编码
    public static func buildURL(template: String, text: String) -> String {
        let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text
        return template.replacingOccurrences(of: "{{speakText}}", with: encoded)
    }

    static func parseHeaders(_ header: String?) -> [String: String] {
        guard let header, !header.isEmpty,
              let data = header.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        var result: [String: String] = [:]
        for (k, v) in obj {
            result[k] = "\(v)"
        }
        return result
    }

}
