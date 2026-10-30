import AVFoundation
import Foundation
import Testing
@testable import LegadoCore

/// 只替换网络边界：真实 HttpClient / URLSession / HttpTtsEngine 的异步路径照常执行。
private final class DeferredTtsURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var requests: [String: DeferredTtsURLProtocol] = [:]
    private var stopped = false
    private var resolved = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.requests[request.url!.lastPathComponent] = self
        Self.lock.unlock()
    }

    override func stopLoading() {
        Self.lock.lock()
        stopped = true
        Self.lock.unlock()
    }

    static func request(named name: String) -> DeferredTtsURLProtocol? {
        lock.lock()
        defer { lock.unlock() }
        return requests[name]
    }

    static func reset() {
        lock.lock()
        requests.removeAll()
        lock.unlock()
    }

    var wasCancelled: Bool {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        return stopped
    }

    func fail() {
        Self.lock.lock()
        // URLSession 已取消的 protocol 不再接收回调；迟到的取消错误由 session 交回引擎。
        guard !stopped, !resolved else { Self.lock.unlock(); return }
        resolved = true
        Self.lock.unlock()
        client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
    }

    func succeed(_ data: Data) {
        Self.lock.lock()
        guard !stopped, !resolved else { Self.lock.unlock(); return }
        resolved = true
        Self.lock.unlock()
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "audio/wav"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// 保留 AVAudioPlayer 的真实解码，只替换声音输出，使测试不依赖音频设备。
private final class SilentTtsAudioPlayer: AVAudioPlayer {
    private(set) var playCount = 0
    private var playbackActive = false
    override var isPlaying: Bool { playbackActive }
    override func prepareToPlay() -> Bool { true }
    override func play() -> Bool { playCount += 1; playbackActive = true; return true }
    override func pause() { playbackActive = false }
    override func stop() { playbackActive = false }
}

private func silentWave() -> Data {
    var data = Data()
    func append<T: FixedWidthInteger>(_ value: T) {
        var littleEndian = value.littleEndian
        withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
    }
    data.append(contentsOf: "RIFF".utf8)
    append(UInt32(1636))
    data.append(contentsOf: "WAVEfmt ".utf8)
    append(UInt32(16))
    append(UInt16(1))
    append(UInt16(1))
    append(UInt32(8000))
    append(UInt32(16000))
    append(UInt16(2))
    append(UInt16(16))
    data.append(contentsOf: "data".utf8)
    append(UInt32(1600))
    data.append(Data(repeating: 0, count: 1600))
    return data
}

@Suite(.serialized)
@MainActor
struct HttpTtsSessionTests {
    private func makeSession() -> URLSession {
        DeferredTtsURLProtocol.reset()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [DeferredTtsURLProtocol.self]
        return URLSession(configuration: config)
    }

    private func waitForRequest(_ name: String) async throws -> DeferredTtsURLProtocol {
        for _ in 0..<500 {
            if let request = DeferredTtsURLProtocol.request(named: name) { return request }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        throw URLError(.timedOut)
    }

    @Test func oldHttpFailureCannotAdvanceRestartedQueue() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let engine = HttpTtsEngine(
            httpTts: HttpTTS(id: 1, name: "deferred", url: "https://tts.example/{{speakText}}"),
            client: HttpClient(session: session))
        let controller = TtsController(engine: engine)
        defer { controller.stop() }
        var completions = 0
        controller.onComplete = { completions += 1 }
        controller.start(["old"])
        let old = try await waitForRequest("old")

        controller.stop()
        controller.start(["new", "next"])
        _ = try await waitForRequest("new")
        old.fail()
        try await Task.sleep(nanoseconds: 50_000_000)

        #expect(controller.currentIndex == 0)
        #expect(controller.state == .playing)
        #expect(DeferredTtsURLProtocol.request(named: "next") == nil)
        #expect(completions == 0)
    }

    @Test func stopCancelsTheSuspendedHttpRequest() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let engine = HttpTtsEngine(
            httpTts: HttpTTS(id: 1, name: "deferred", url: "https://tts.example/{{speakText}}"),
            client: HttpClient(session: session))
        engine.speak("old", rate: 0.5, pitch: 1, volume: 1)
        let old = try await waitForRequest("old")

        engine.stop()
        for _ in 0..<500 {
            if old.wasCancelled { break }
            try await Task.sleep(nanoseconds: 2_000_000)
        }

        #expect(old.wasCancelled)
        #expect(!engine.isSpeaking)
    }

    @Test func oldHttpSuccessCannotPlayOverRestartedQueue() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        var decodedPlayers: [SilentTtsAudioPlayer] = []
        let engine = HttpTtsEngine(
            httpTts: HttpTTS(url: "https://tts.example/{{speakText}}"),
            client: HttpClient(session: session), makePlayer: { data in
                let player = try SilentTtsAudioPlayer(data: data)
                decodedPlayers.append(player)
                return player
            })
        let controller = TtsController(engine: engine)
        defer { controller.stop() }
        controller.start(["old"])
        let old = try await waitForRequest("old")

        controller.stop()
        controller.start(["new", "next"])
        let current = try await waitForRequest("new")
        old.succeed(silentWave())
        try await Task.sleep(nanoseconds: 50_000_000)

        #expect(decodedPlayers.isEmpty, "旧 HTTP 成功响应不得解码或起播")
        #expect(!engine.isSpeaking)
        #expect(controller.currentIndex == 0)
        current.succeed(silentWave())
        for _ in 0..<500 {
            if engine.isSpeaking { break }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        #expect(decodedPlayers.count == 1)
        #expect(decodedPlayers.last?.playCount == 1)
        #expect(engine.isSpeaking)
    }

    @Test func oldAudioPlayerDelegateCannotAdvanceNewHttpRequest() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        var decodedPlayers: [SilentTtsAudioPlayer] = []
        let engine = HttpTtsEngine(
            httpTts: HttpTTS(url: "https://tts.example/{{speakText}}"),
            client: HttpClient(session: session), makePlayer: { data in
                let player = try SilentTtsAudioPlayer(data: data)
                decodedPlayers.append(player)
                return player
            })
        let controller = TtsController(engine: engine)
        defer { controller.stop() }
        controller.start(["old"])
        try await waitForRequest("old").succeed(silentWave())
        for _ in 0..<500 {
            if !decodedPlayers.isEmpty { break }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        let oldPlayer = try #require(decodedPlayers.first)
        controller.stop()
        controller.start(["new", "next"])
        _ = try await waitForRequest("new")

        engine.audioPlayerDidFinishPlaying(oldPlayer, successfully: true)

        #expect(controller.currentIndex == 0)
        #expect(controller.state == .playing)
        #expect(DeferredTtsURLProtocol.request(named: "next") == nil)
    }

    @Test func pauseDuringDownloadWaitsForResumeBeforePlaying() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        var decodedPlayers: [SilentTtsAudioPlayer] = []
        let engine = HttpTtsEngine(
            httpTts: HttpTTS(url: "https://tts.example/{{speakText}}"),
            client: HttpClient(session: session), makePlayer: { data in
                let player = try SilentTtsAudioPlayer(data: data)
                decodedPlayers.append(player)
                return player
            })
        let controller = TtsController(engine: engine)
        defer { controller.stop() }
        controller.start(["current"])
        let request = try await waitForRequest("current")
        controller.pause()
        request.succeed(silentWave())
        for _ in 0..<500 {
            if !decodedPlayers.isEmpty { break }
            try await Task.sleep(nanoseconds: 2_000_000)
        }

        #expect(decodedPlayers.first?.playCount == 0)
        #expect(!engine.isSpeaking)
        #expect(controller.state == .paused)
        controller.resume()
        #expect(decodedPlayers.first?.playCount == 1)
        #expect(engine.isSpeaking)
    }

    @Test func failedDownloadWhilePausedAdvancesOnlyAfterResume() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let engine = HttpTtsEngine(httpTts: HttpTTS(url: "https://tts.example/{{speakText}}"),
            client: HttpClient(session: session))
        let controller = TtsController(engine: engine)
        defer { controller.stop() }
        controller.start(["paused-failure", "after-resume"])
        let request = try await waitForRequest("paused-failure")
        controller.pause()
        request.fail()
        try await Task.sleep(nanoseconds: 50_000_000)
        #expect(controller.state == .paused)
        #expect(controller.currentIndex == 0)
        #expect(DeferredTtsURLProtocol.request(named: "after-resume") == nil)
        controller.resume()
        _ = try await waitForRequest("after-resume")
        #expect(controller.currentIndex == 1)
        #expect(controller.state == .playing)
    }

    @Test func naturalPlaybackEndDeliveredWhilePausedWaitsForResume() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        var decodedPlayers: [SilentTtsAudioPlayer] = []
        let engine = HttpTtsEngine(httpTts: HttpTTS(url: "https://tts.example/{{speakText}}"),
            client: HttpClient(session: session), makePlayer: { data in
                let player = try SilentTtsAudioPlayer(data: data)
                decodedPlayers.append(player)
                return player
            })
        let controller = TtsController(engine: engine)
        defer { controller.stop() }
        controller.start(["paused-end", "after-end"])
        try await waitForRequest("paused-end").succeed(silentWave())
        for _ in 0..<500 where decodedPlayers.isEmpty { try await Task.sleep(nanoseconds: 2_000_000) }
        let player = try #require(decodedPlayers.first)
        controller.pause()
        engine.audioPlayerDidFinishPlaying(player, successfully: true)
        #expect(controller.state == .paused)
        #expect(DeferredTtsURLProtocol.request(named: "after-end") == nil)
        controller.resume()
        _ = try await waitForRequest("after-end")
        #expect(controller.currentIndex == 1)
        #expect(player.playCount == 1)
    }

    @Test func currentHttpFailureStillAdvancesAndCompletesQueue() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let engine = HttpTtsEngine(httpTts: HttpTTS(url: "https://tts.example/{{speakText}}"),
                                   client: HttpClient(session: session))
        let controller = TtsController(engine: engine)
        defer { controller.stop() }
        var completions = 0
        controller.onComplete = { completions += 1 }
        controller.start(["first", "second"])
        let sessionID = controller.sessionID
        try await waitForRequest("first").fail()
        let second = try await waitForRequest("second")
        #expect(controller.currentIndex == 1)
        #expect(completions == 0)
        second.fail()
        for _ in 0..<500 {
            if controller.state == .idle { break }
            try await Task.sleep(nanoseconds: 2_000_000)
        }

        #expect(controller.state == .idle)
        #expect(completions == 1)
        #expect(controller.sessionID == sessionID)
    }

    @Test func currentHttpPlayerFinishesOnlyOnce() async throws {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        var decodedPlayers: [SilentTtsAudioPlayer] = []
        let engine = HttpTtsEngine(
            httpTts: HttpTTS(url: "https://tts.example/{{speakText}}"),
            client: HttpClient(session: session), makePlayer: { data in
                let player = try SilentTtsAudioPlayer(data: data)
                decodedPlayers.append(player)
                return player
            })
        let controller = TtsController(engine: engine)
        defer { controller.stop() }
        controller.start(["first", "second", "third"])
        try await waitForRequest("first").succeed(silentWave())
        for _ in 0..<500 {
            if engine.isSpeaking { break }
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        let player = try #require(decodedPlayers.first)

        engine.audioPlayerDidFinishPlaying(player, successfully: true)
        engine.audioPlayerDidFinishPlaying(player, successfully: true)
        _ = try await waitForRequest("second")

        #expect(controller.currentIndex == 1)
        #expect(DeferredTtsURLProtocol.request(named: "third") == nil)
    }
}
