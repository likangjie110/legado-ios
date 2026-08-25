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
    private var player: AVAudioPlayer?
    private var isStopped = false

    public var onFinished: (() -> Void)?
    /// HTTP TTS 无句级范围回调，保持协议兼容（朗读高亮回退为段级）。
    public var onWillSpeakRange: ((NSRange) -> Void)?

    public init(httpTts: HttpTTS, client: HttpClient = HttpClient()) {
        self.client = client
        self.template = httpTts.url
        self.headers = HttpTtsEngine.parseHeaders(httpTts.header)
        super.init()
    }

    public func speak(_ text: String, rate: Float, pitch: Float, volume: Float) {
        let url = Self.buildURL(template: template, text: text)
        isStopped = false
        Task { @MainActor in
            do {
                let data = try await fetchAudio(url: url)
                guard !isStopped else { return }
                let player = try AVAudioPlayer(data: data)
                player.delegate = self
                player.volume = volume
                player.prepareToPlay()
                self.player = player
                player.play()
            } catch {
                onFinished?()
            }
        }
    }

    public func pause() {
        player?.pause()
    }

    public func resume() {
        player?.play()
    }

    public func stop() {
        isStopped = true
        player?.stop()
        player = nil
        onFinished?()
    }

    public var isSpeaking: Bool {
        player?.isPlaying ?? false
    }

    // MARK: - AVAudioPlayerDelegate

    public func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        onFinished?()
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

    private func fetchAudio(url: String) async throws -> Data {
        let (data, _) = try await client.rawData(url: url, headers: headers)
        return data
    }
}
