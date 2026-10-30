import Foundation
import Testing
@testable import LegadoCore

/// 只替代音频输出；会话切换、自然完成与定时器仍运行真实 TtsController。
private final class ReaderStateTtsEngine: TtsEngine {
    var onFinished: (() -> Void)?
    var onWillSpeakRange: ((NSRange) -> Void)?
    private(set) var spoken: [String] = []
    var isSpeaking = false

    func speak(_ text: String, rate: Float, pitch: Float, volume: Float) {
        spoken.append(text)
        isSpeaking = true
    }
    func pause() { isSpeaking = false }
    func resume() { isSpeaking = true }
    func stop() { isSpeaking = false }
    func finish() {
        isSpeaking = false
        onFinished?()
    }
}

@Suite("Reader feed 与自动续章时序")
struct ReaderChapterStateTests {
    private let a = ReaderChapterFeed.ChapterID(index: 0, url: "https://book/a")
    private let b = ReaderChapterFeed.ChapterID(index: 1, url: "https://book/b")
    private let c = ReaderChapterFeed.ChapterID(index: 2, url: "https://book/c")

    private func feedAtA() -> ReaderChapterFeed {
        var feed = ReaderChapterFeed()
        feed.reset(to: .init(id: a, text: "正文 A"))
        return feed
    }

    private func begin(_ chapter: ReaderChapterFeed.ChapterID, in feed: inout ReaderChapterFeed) throws -> ReaderChapterFeed.Request {
        let request = feed.beginAppend(chapter)
        return try #require(request)
    }

    private func beginContinuation(_ gate: inout ReaderTTSContinuationGate, sessionID: UUID,
                                   chapter: ReaderChapterFeed.ChapterID,
                                   target: ReaderChapterFeed.ChapterID) throws -> ReaderTTSContinuationGate.Request {
        let request = gate.begin(completedSessionID: sessionID, sessionID: sessionID, chapter: chapter, target: target)
        return try #require(request)
    }

    @Test("原始时序：预取 B 后正文、进度与下一章目标仍属于 A")
    func appendDoesNotAdvanceVisibleChapter() throws {
        var feed = feedAtA()
        let request = try begin(b, in: &feed)
        let appended = feed.completeAppend(request, text: "正文 B")
        #expect(appended)

        #expect(feed.entries.map(\.text) == ["正文 A", "正文 B"])
        #expect(feed.visibleChapter?.id == a)
        #expect(feed.visibleChapter?.text == "正文 A")
        #expect(feed.visibleChapter?.id.index == 0)
        // A 自然读完应续 B；追加动作不得使目标提前变成 C。
        #expect(feed.visibleChapter.map { $0.id.index + 1 } == 1)
    }

    @Test("原始时序整链：预取 B→A 自然完章→只朗读 B，不跳 C 或重读 A")
    func prefetchedChapterIsTheNextNaturalReading() throws {
        var feed = feedAtA()
        let append = try begin(b, in: &feed)
        feed.completeAppend(append, text: "正文 B")
        let engine = ReaderStateTtsEngine()
        let controller = TtsController(engine: engine)
        var gate = ReaderTTSContinuationGate()
        let chapters = [a, b, c]
        controller.onComplete = {
            guard let chapter = feed.visibleChapter else { return }
            gate.begin(completedSessionID: controller.sessionID, sessionID: controller.sessionID, chapter: chapter.id,
                       target: chapters[chapter.id.index + 1])
        }
        controller.start(["正文 A"])
        engine.finish()
        let request = try #require(gate.request)
        #expect(request.target == b)
        let next = try #require(feed.entries.first { $0.id == request.target })
        if gate.accepts(request, sessionID: controller.sessionID, chapter: feed.visibleChapter?.id, isVisible: true) {
            controller.start([next.text])
        }
        #expect(engine.spoken == ["正文 A", "正文 B"])
    }

    @Test("原始时序：视口进入 B 后新起朗读与进度使用 B，回滚到 A 也一致")
    func visibilityChangesContentAndProgressTogether() throws {
        var feed = feedAtA()
        let request = try begin(b, in: &feed)
        feed.completeAppend(request, text: "正文 B")
        let visible = feed.selectVisible(b, generation: feed.generation)
        #expect(visible?.id.index == 1)
        #expect(visible?.text == "正文 B")
        #expect(feed.visibleChapter == visible)
        let previous = feed.selectVisible(a, generation: feed.generation)
        #expect(previous?.text == "正文 A")
    }

    @Test("feed 从尾章继续预取，不从当前可见章重复追加")
    func appendUsesTailWhileReaderStillShowsA() throws {
        var feed = feedAtA()
        let first = try begin(b, in: &feed)
        feed.completeAppend(first, text: "正文 B")
        let duplicate = feed.beginAppend(b)
        #expect(duplicate == nil)
        let second = try begin(c, in: &feed)
        #expect(second.anchor == b)
        let appended = feed.completeAppend(second, text: "正文 C")
        #expect(appended)
        #expect(feed.visibleChapter?.id == a)
    }

    @Test("A→C→A：旧 A 请求与旧视口回调均不能进入新 feed")
    func returningToSameChapterRejectsOldGeneration() throws {
        var feed = feedAtA()
        let oldGeneration = feed.generation
        let old = try begin(b, in: &feed)
        feed.reset(to: .init(id: c, text: "正文 C"))
        feed.reset(to: .init(id: a, text: "新的正文 A"))
        let current = try begin(b, in: &feed)

        let staleAppend = feed.completeAppend(old, text: "旧的正文 B")
        #expect(!staleAppend)
        #expect(feed.isLoading)
        #expect(feed.request == current)
        let staleVisibility = feed.selectVisible(a, generation: oldGeneration)
        #expect(staleVisibility == nil)
        let appended = feed.completeAppend(current, text: "新的正文 B")
        #expect(appended)
        #expect(feed.entries.map(\.text) == ["新的正文 A", "新的正文 B"])
        #expect(!feed.isLoading)
    }

    @Test("同章重载也建立独立代次，旧失败不能清掉新请求 loading")
    func oldFailureCannotFinishNewRequest() throws {
        var feed = feedAtA()
        let old = try begin(b, in: &feed)
        feed.reset(to: .init(id: a, text: "重载 A"))
        let current = try begin(b, in: &feed)
        let staleFailure = feed.completeAppend(old, text: nil)
        #expect(!staleFailure)
        #expect(feed.request == current)
        #expect(feed.isLoading)
        let failure = feed.completeAppend(current, text: nil)
        #expect(failure)
        #expect(!feed.isLoading)
        let retry = feed.beginAppend(b)
        #expect(retry != nil)
    }

    @Test("同一请求只消费一次，越章和未知可见章均拒绝")
    func invalidFeedTransitionsAreRejected() throws {
        var feed = feedAtA()
        let skipped = feed.beginAppend(c)
        #expect(skipped == nil)
        let unknown = feed.selectVisible(b, generation: feed.generation)
        #expect(unknown == nil)
        let request = try begin(b, in: &feed)
        let duplicate = feed.beginAppend(b)
        #expect(duplicate == nil)
        let appended = feed.completeAppend(request, text: "正文 B")
        #expect(appended)
        let repeated = feed.completeAppend(request, text: "重复 B")
        #expect(!repeated)
        #expect(feed.entries.count == 2)
    }

    @Test("在途追加不阻止可见章回滚，也不改变可见章")
    func visibilityDoesNotInvalidateTailPrefetch() throws {
        var feed = feedAtA()
        let first = try begin(b, in: &feed)
        feed.completeAppend(first, text: "正文 B")
        feed.selectVisible(b, generation: feed.generation)
        let request = try begin(c, in: &feed)
        feed.selectVisible(a, generation: feed.generation)
        let appended = feed.completeAppend(request, text: "正文 C")
        #expect(appended)
        #expect(feed.visibleChapter?.text == "正文 A")
    }

    @Test("视口顶端仍是 A 时，B 出现在屏内或离屏预布局均不能抢占")
    func viewportKeepsTopVisibleChapter() {
        let frames: [ReaderChapterFeed.Frame] = [
            .init(chapter: b, minY: 100, maxY: 900),
            .init(chapter: a, minY: -500, maxY: 100),
            .init(chapter: c, minY: 900, maxY: 1500)
        ]
        #expect(ReaderChapterFeed.chapterAtViewport(frames, height: 600) == a)
    }

    @Test("A 完全离开视口后才切 B，空视口/无效尺寸不报告章节")
    func viewportTracksScrollingAndIgnoresOffscreenFrames() {
        let frames: [ReaderChapterFeed.Frame] = [
            .init(chapter: a, minY: -900, maxY: 0),
            .init(chapter: b, minY: 0, maxY: 800),
            .init(chapter: c, minY: 800, maxY: 1200)
        ]
        #expect(ReaderChapterFeed.chapterAtViewport(frames, height: 600) == b)
        #expect(ReaderChapterFeed.chapterAtViewport([.init(chapter: c, minY: 800, maxY: 1200)], height: 600) == nil)
        #expect(ReaderChapterFeed.chapterAtViewport(frames, height: 0) == nil)
        #expect(ReaderChapterFeed.chapterAtViewport([], height: 600) == nil)
    }

    @Test("回弹和章间留白按首个可见章节处理，忽略非法几何值")
    func viewportHandlesBounceAndInvalidGeometry() {
        let frames: [ReaderChapterFeed.Frame] = [
            .init(chapter: c, minY: .nan, maxY: 900),
            .init(chapter: b, minY: 200, maxY: 700),
            .init(chapter: a, minY: 20, maxY: 200)
        ]
        #expect(ReaderChapterFeed.chapterAtViewport(frames, height: 600) == a)
    }

    @Test("原始时序：自然完章仍为 idle，但同一 session 可以消费下一章")
    func naturalFinishCanContinueSameSession() throws {
        var gate = ReaderTTSContinuationGate()
        let session = UUID()
        let request = try beginContinuation(&gate, sessionID: session, chapter: a, target: b)
        #expect(gate.accepts(request, sessionID: session, chapter: a, isVisible: true))
        let consumed = gate.finish(request)
        #expect(consumed)
        #expect(!gate.accepts(request, sessionID: session, chapter: a, isVisible: true))
        #expect(gate.request == nil)
    }

    @Test("原始时序：自然完成 A→stop B→迟到完成回调，不得 begin 续章")
    func delayedNaturalCompletionCannotBeginAfterStop() throws {
        let engine = ReaderStateTtsEngine()
        let controller = TtsController(engine: engine)
        var completedSession: UUID?
        controller.onComplete = { completedSession = controller.sessionID }
        controller.start(["正文 A"])
        engine.finish()
        let completed = try #require(completedSession)
        controller.stop()

        var gate = ReaderTTSContinuationGate()
        let request = gate.begin(completedSessionID: completed, sessionID: controller.sessionID,
                                 chapter: a, target: b)
        #expect(request == nil)
        #expect(gate.request == nil)
    }

    @Test("迟到旧完成回调不能取代新会话已登记的续章")
    func delayedCompletionCannotReplaceNewContinuation() throws {
        var gate = ReaderTTSContinuationGate()
        let completed = UUID()
        let currentSession = UUID()
        let current = try beginContinuation(&gate, sessionID: currentSession, chapter: b, target: c)
        let late = gate.begin(completedSessionID: completed, sessionID: currentSession, chapter: a, target: b)
        #expect(late == nil)
        #expect(gate.request == current)
    }

    @Test("停止/定时停止/新朗读/段落跳转更换 session，迟到正文不得起播", arguments: ["stop", "timer stop", "new reading", "jump"])
    func changedSessionRejectsLateContinuation(_ reason: String) throws {
        let engine = ReaderStateTtsEngine()
        let start = Date(timeIntervalSince1970: 100)
        let controller = TtsController(engine: engine, clock: { start })
        var gate = ReaderTTSContinuationGate()
        controller.onComplete = {
            gate.begin(completedSessionID: controller.sessionID, sessionID: controller.sessionID, chapter: a, target: b)
        }
        controller.start(["正文 A"])
        controller.startTimer(1)
        engine.finish()
        let request = try #require(gate.request)
        #expect(controller.state == .idle)
        #expect(gate.accepts(request, sessionID: controller.sessionID, chapter: a, isVisible: true))

        switch reason {
        case "timer stop": controller.tick(now: start.addingTimeInterval(1))
        case "new reading": controller.start(["新的朗读 C"])
        case "jump": controller.jump(to: 0)
        default: controller.stop()
        }
        let permitted = gate.accepts(request, sessionID: controller.sessionID, chapter: a, isVisible: true)
        #expect(!permitted, "\(reason)")
        // 重放「正文此时才返回」：绝不能向真实控制器提交迟到章节。
        if permitted { controller.start(["迟到的正文 B"]) }
        #expect(!engine.spoken.contains("迟到的正文 B"))
        gate.invalidate()
        #expect(gate.request == nil)
    }

    @Test("离开使续章失效，重新可见也不能复活旧请求")
    func leavingReaderRejectsLateContinuation() throws {
        var gate = ReaderTTSContinuationGate()
        let session = UUID()
        let request = try beginContinuation(&gate, sessionID: session, chapter: a, target: b)
        #expect(!gate.accepts(request, sessionID: session, chapter: a, isVisible: false))
        gate.invalidate()
        #expect(!gate.accepts(request, sessionID: session, chapter: a, isVisible: true))
    }

    @Test("手动切章和 A→C→A 均不能复活旧自动续章")
    func manualNavigationRejectsOldContinuation() throws {
        var gate = ReaderTTSContinuationGate()
        let session = UUID()
        let request = try beginContinuation(&gate, sessionID: session, chapter: a, target: b)
        #expect(!gate.accepts(request, sessionID: session, chapter: c, isVisible: true))
        gate.invalidate()
        #expect(!gate.accepts(request, sessionID: session, chapter: a, isVisible: true))
    }

    @Test("同章 URL 改变亦拒绝旧续章")
    func changedChapterIdentityRejectsContinuation() throws {
        var gate = ReaderTTSContinuationGate()
        let session = UUID()
        let request = try beginContinuation(&gate, sessionID: session, chapter: a, target: b)
        let otherChapter = ReaderChapterFeed.ChapterID(index: 0, url: "https://other/a")
        let accepted = gate.accepts(request, sessionID: session, chapter: otherChapter, isVisible: true)
        #expect(!accepted)
    }

    @Test("旧续章任务收尾不能清除新任务，重复响应只能消费一次")
    func oldContinuationCannotClearNewRequest() throws {
        var gate = ReaderTTSContinuationGate()
        let session = UUID()
        let old = try beginContinuation(&gate, sessionID: session, chapter: a, target: b)
        let current = try beginContinuation(&gate, sessionID: session, chapter: a, target: b)
        let staleFinish = gate.finish(old)
        #expect(!staleFinish)
        #expect(gate.request == current)
        #expect(gate.accepts(current, sessionID: session, chapter: a, isVisible: true))
        let consumed = gate.finish(current)
        #expect(consumed)
        let repeated = gate.finish(current)
        #expect(!repeated)
    }
}
