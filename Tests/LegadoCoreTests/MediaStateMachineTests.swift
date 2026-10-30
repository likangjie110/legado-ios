import Testing
import Foundation
import AVFoundation
@testable import LegadoCore

/// 媒体状态机（P1）：区分未装载/播放/暂停/停止，以及自然结束与取消。
private final class StateAudioPlayer: AudioPlayer {
    var onFinished: (() -> Void)?
    var events: [String] = []
    var isPlaying = false
    func play(url: URL) { events.append("play:\(url.lastPathComponent)"); isPlaying = true }
    func pause() { events.append("pause"); isPlaying = false }
    func resume() { events.append("resume"); isPlaying = true }
    func stop() { events.append("stop"); isPlaying = false }
    func setRate(_ rate: Float) {}
}

/// 模拟 HTTP TTS：stop() 会同步触发 onFinished（当前实现的缺陷来源）。
private final class StopCallbackTtsEngine: TtsEngine {
    var onFinished: (() -> Void)?
    var onWillSpeakRange: ((NSRange) -> Void)?
    var spoken: [String] = []
    var stopped = false
    var isSpeaking: Bool { !spoken.isEmpty && !stopped }
    func speak(_ text: String, rate: Float, pitch: Float, volume: Float) { spoken.append(text) }
    func pause() {}
    func resume() {}
    func stop() {
        stopped = true
        onFinished?()
    }
}

private final class DeferredSpeechSynthesizer: AVSpeechSynthesizer {
    private(set) var utterances: [AVSpeechUtterance] = []
    override func speak(_ utterance: AVSpeechUtterance) { utterances.append(utterance) }
    override func stopSpeaking(at boundary: AVSpeechBoundary) -> Bool { true }
}

struct MediaStateMachineTests {

    // MARK: - AudioPlaylistController

    @Test func firstPlayPauseLoadsAudioInsteadOfResume() {
        let player = StateAudioPlayer()
        let controller = AudioPlaylistController(player: player)
        controller.setItems(["a.mp3"])
        player.events.removeAll()

        controller.playPause()

        #expect(player.events == ["play:a.mp3"], "未装载时首次播放必须 play(url)，不能只 resume")
        #expect(controller.isPlaying)
        #expect(controller.isLoaded)
    }

    @Test func playPauseWhilePlayingPausesThenResumes() {
        let player = StateAudioPlayer()
        let controller = AudioPlaylistController(player: player)
        controller.setItems(["a.mp3"])
        controller.play()
        player.events.removeAll()

        controller.playPause()
        #expect(player.events == ["pause"])
        #expect(!controller.isPlaying)

        controller.playPause()
        #expect(player.events == ["pause", "resume"])
        #expect(controller.isPlaying)
    }

    @Test func playPauseAfterStopReloadsAudio() {
        let player = StateAudioPlayer()
        let controller = AudioPlaylistController(player: player)
        controller.setItems(["a.mp3"])
        controller.play()
        controller.stop()
        #expect(!controller.isLoaded)
        player.events.removeAll()

        controller.playPause()
        #expect(player.events == ["play:a.mp3"])
        #expect(controller.isPlaying)
        #expect(controller.isLoaded)
    }

    @Test func playPauseWithNoItemsIsNoOp() {
        let player = StateAudioPlayer()
        let controller = AudioPlaylistController(player: player)
        controller.playPause()
        #expect(player.events.isEmpty)
        #expect(!controller.isPlaying)
    }

    @Test(arguments: [false, true]) func lateAudioFinishDoesNotRestartAfterPauseOrStop(paused: Bool) {
        let player = StateAudioPlayer()
        let controller = AudioPlaylistController(player: player)
        controller.setItems(["a.mp3", "b.mp3"])
        controller.play()
        let lateFinish = player.onFinished
        if paused { controller.playPause() } else { controller.stop() }
        player.events.removeAll()

        lateFinish?()

        #expect(player.events.isEmpty)
        #expect(controller.currentIndex == 0)
        #expect(!controller.isPlaying)
        #expect(controller.isLoaded == paused)
    }

    @Test func previousAudioItemCannotAdvanceNewPlaylist() {
        let player = StateAudioPlayer()
        let controller = AudioPlaylistController(player: player)
        controller.setItems(["old.mp3"])
        controller.play()
        let lateFinish = player.onFinished
        controller.setItems(["new.mp3", "next.mp3"])
        controller.play()
        player.events.removeAll()

        lateFinish?()

        #expect(player.events.isEmpty)
        #expect(controller.currentIndex == 0)
        #expect(controller.isPlaying)
    }

    @Test @MainActor func nativeAudioPlayerIgnoresExternalItemEndNotification() {
        let player = AVFoundationAudioPlayer()
        var completed = 0
        player.onFinished = { completed += 1 }
        player.play(url: URL(fileURLWithPath: "/nonexistent/legado-audio-current.mp3"))
        defer { player.stop() }
        let external = AVPlayerItem(url: URL(fileURLWithPath: "/nonexistent/legado-audio-other.mp3"))

        NotificationCenter.default.post(name: .AVPlayerItemDidPlayToEndTime, object: external)

        #expect(completed == 0)
    }

    @Test @MainActor func nativeAudioPlayerOnlyFinishesItsCurrentItemOnce() throws {
        let native = AVPlayer()
        let player = AVFoundationAudioPlayer(player: native)
        var completed = 0
        player.onFinished = { completed += 1 }
        player.play(url: URL(fileURLWithPath: "/nonexistent/legado-audio-old.mp3"))
        let old = try #require(native.currentItem)
        player.play(url: URL(fileURLWithPath: "/nonexistent/legado-audio-new.mp3"))
        let current = try #require(native.currentItem)
        defer { player.stop() }

        NotificationCenter.default.post(name: .AVPlayerItemDidPlayToEndTime, object: old)
        #expect(completed == 0)
        NotificationCenter.default.post(name: .AVPlayerItemDidPlayToEndTime, object: current)
        NotificationCenter.default.post(name: .AVPlayerItemDidPlayToEndTime, object: current)
        #expect(completed == 1)
    }

    @Test(arguments: [false, true]) @MainActor
    func nativeAudioPlayerIgnoresCurrentItemEndAfterPauseOrStop(paused: Bool) throws {
        let native = AVPlayer()
        let player = AVFoundationAudioPlayer(player: native)
        var completed = 0
        player.onFinished = { completed += 1 }
        player.play(url: URL(fileURLWithPath: "/nonexistent/legado-audio-current.mp3"))
        let current = try #require(native.currentItem)
        if paused { player.pause() } else { player.stop() }
        defer { player.stop() }

        NotificationCenter.default.post(name: .AVPlayerItemDidPlayToEndTime, object: current)

        #expect(completed == 0)
    }

    // MARK: - TtsController

    @Test func stopDoesNotStartNextSegmentWhenEngineCallbackFires() {
        let engine = StopCallbackTtsEngine()
        let controller = TtsController(engine: engine)
        controller.start(["第一段", "第二段"])

        controller.stop()

        #expect(engine.spoken == ["第一段"], "停止回调不得启动下一段")
        #expect(controller.state == .idle)
    }

    @Test func stopDoesNotFireCompletion() {
        let engine = StopCallbackTtsEngine()
        let controller = TtsController(engine: engine)
        var completed = 0
        controller.onComplete = { completed += 1 }
        controller.start(["第一段", "第二段"])

        controller.stop()

        #expect(completed == 0, "手动停止不是自然结束，不应触发自动续章")
    }

    @Test func naturalEndFiresCompletionOnce() {
        let engine = StopCallbackTtsEngine()
        let controller = TtsController(engine: engine)
        var completed = 0
        controller.onComplete = { completed += 1 }
        controller.start(["唯一段"])

        engine.onFinished?()

        #expect(completed == 1)
        #expect(controller.state == .idle)
    }

    @Test func completionWhilePausedIsConsumedOnceOnResume() {
        let engine = StopCallbackTtsEngine()
        let controller = TtsController(engine: engine)
        controller.start(["一", "二"])
        let finish = engine.onFinished
        controller.pause()
        finish?()
        finish?()
        #expect(engine.spoken == ["一"])
        #expect(controller.state == .paused)
        controller.resume()
        #expect(controller.currentIndex == 1)
        #expect(engine.spoken == ["一", "二"])
        finish?()
        #expect(controller.currentIndex == 1)
    }

    @Test func engineFinishWhilePausedDoesNotAdvance() {
        let engine = StopCallbackTtsEngine()
        let controller = TtsController(engine: engine)
        controller.start(["一", "二"])
        controller.pause()

        engine.onFinished?()

        #expect(engine.spoken == ["一"])
        #expect(controller.currentIndex == 0)
        #expect(controller.state == .paused)
    }

    @Test func jumpSuppressesStopCallbackAndReadsTarget() {
        let engine = StopCallbackTtsEngine()
        let controller = TtsController(engine: engine)
        controller.start(["一", "二", "三"])

        controller.jump(to: 2)

        #expect(engine.spoken == ["一", "三"])
        #expect(controller.currentIndex == 2)
        #expect(controller.state == .playing)
    }

    @Test(arguments: [false, true]) func previousTtsSessionCannotAdvanceAfterStartOrJump(jump: Bool) {
        let engine = StopCallbackTtsEngine()
        let controller = TtsController(engine: engine)
        var completed = 0
        var ranges: [NSRange] = []
        controller.onComplete = { completed += 1 }
        controller.onCurrentRange = { ranges.append($0) }
        controller.start(["old", "target", "next"])
        let lateFinish = engine.onFinished
        let lateRange = engine.onWillSpeakRange
        if jump { controller.jump(to: 1) } else { controller.start(["new", "next"]) }
        let expectedIndex = jump ? 1 : 0
        let expectedSpoken = jump ? ["old", "target"] : ["old", "new"]

        lateRange?(NSRange(location: 0, length: 1))
        lateFinish?()

        #expect(engine.spoken == expectedSpoken)
        #expect(controller.currentIndex == expectedIndex)
        #expect(controller.state == .playing)
        #expect(completed == 0)
        #expect(ranges.isEmpty)
    }

    @Test func previousTtsSegmentCannotFinishTwice() {
        let engine = StopCallbackTtsEngine()
        let controller = TtsController(engine: engine)
        controller.start(["first", "second", "third"])
        let firstFinish = engine.onFinished
        firstFinish?()
        firstFinish?()

        #expect(engine.spoken == ["first", "second"])
        #expect(controller.currentIndex == 1)
    }

    @Test func ttsSessionIDSurvivesPauseResumeAndNaturalCompletion() {
        let engine = StopCallbackTtsEngine()
        let controller = TtsController(engine: engine)
        controller.start(["first", "second"])
        let session = controller.sessionID
        var completedSession: UUID?
        controller.onComplete = { completedSession = controller.sessionID }

        controller.pause()
        #expect(controller.sessionID == session)
        controller.resume()
        #expect(controller.sessionID == session)
        engine.onFinished?()
        #expect(controller.sessionID == session)
        engine.onFinished?()

        #expect(controller.state == .idle)
        #expect(completedSession == session)
        #expect(controller.sessionID == session)
    }

    @Test func everyTtsStartStopAndJumpInvalidatesSession() {
        let controller = TtsController(engine: StopCallbackTtsEngine())
        var sessions = [controller.sessionID]
        controller.stop() // idle 时停止仍使等待中的续章失效。
        sessions.append(controller.sessionID)
        controller.stop()
        sessions.append(controller.sessionID)
        controller.jump(to: 0) // 无文本的跳转同样取消旧续章等待。
        sessions.append(controller.sessionID)
        controller.start(["first", "second"])
        sessions.append(controller.sessionID)
        controller.jump(to: 1)
        sessions.append(controller.sessionID)
        controller.start(["new"])
        sessions.append(controller.sessionID)
        controller.stop()
        sessions.append(controller.sessionID)

        #expect(Set(sessions).count == sessions.count)
    }

    @Test func timerStopInvalidatesNaturallyCompletedTtsSession() {
        let now = Date(timeIntervalSince1970: 100)
        let engine = StopCallbackTtsEngine()
        let controller = TtsController(engine: engine, clock: { now })
        controller.start(["only"])
        controller.startTimer(1)
        let session = controller.sessionID
        engine.onFinished?()
        #expect(controller.sessionID == session)

        controller.tick(now: now.addingTimeInterval(1))

        #expect(controller.state == .idle)
        #expect(controller.sessionID != session)
        #expect(controller.timerDeadline == nil)
    }

    @Test(arguments: [false, true]) @MainActor
    func oldSystemSpeechCallbacksCannotEnterNewSession(jump: Bool) throws {
        let synthesizer = DeferredSpeechSynthesizer()
        let engine = AVSpeechTtsEngine(synthesizer: synthesizer)
        let controller = TtsController(engine: engine)
        var ranges: [NSRange] = []
        var completed = 0
        controller.onCurrentRange = { ranges.append($0) }
        controller.onComplete = { completed += 1 }
        controller.start(["old", "target", "next"])
        let old = try #require(synthesizer.utterances.first)
        if jump { controller.jump(to: 1) } else { controller.stop(); controller.start(["new", "next"]) }
        let current = try #require(synthesizer.utterances.last)
        let expectedIndex = jump ? 1 : 0

        engine.speechSynthesizer(synthesizer, didCancel: old)
        engine.speechSynthesizer(synthesizer, didFinish: old)
        engine.speechSynthesizer(synthesizer,
                                 willSpeakRangeOfSpeechString: NSRange(location: 0, length: 1), utterance: old)

        #expect(controller.currentIndex == expectedIndex)
        #expect(synthesizer.utterances.count == 2)
        #expect(completed == 0)
        #expect(ranges.isEmpty)
        engine.speechSynthesizer(synthesizer, didFinish: current)
        #expect(controller.currentIndex == expectedIndex + 1)
        #expect(synthesizer.utterances.count == 3)
    }
}
