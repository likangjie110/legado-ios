import Foundation
import Testing

@testable import LegadoCore

@Suite("TtsAudioInterruptionPolicy")
struct TtsAudioInterruptionPolicyTests {
    @Test func pausesAndResumesWhenInterruptedWhilePlaying() {
        var policy = TtsAudioInterruptionPolicy()
        // 播放中被打断：需要暂停，并记录恢复意愿。
        let needsPause = policy.interruptionBegan(isPlaying: true)
        #expect(needsPause)
        #expect(policy.pendingResume)
        // 中断结束，系统建议恢复且仍处于中断造成的暂停 → 恢复。
        #expect(policy.interruptionEnded(shouldResume: true, isPaused: true) == true)
        // 一次中断只恢复一次。
        #expect(policy.interruptionEnded(shouldResume: true, isPaused: true) == false)
    }

    @Test func doesNotPauseWhenInterruptedWhileIdleOrPaused() {
        var policy = TtsAudioInterruptionPolicy()
        let needsPause = policy.interruptionBegan(isPlaying: false)
        #expect(needsPause == false)
        #expect(!policy.pendingResume)
        #expect(policy.interruptionEnded(shouldResume: true, isPaused: true) == false)
    }

    @Test func respectsSystemShouldResumeFlag() {
        var policy = TtsAudioInterruptionPolicy()
        policy.interruptionBegan(isPlaying: true)
        #expect(policy.interruptionEnded(shouldResume: false, isPaused: true) == false)
    }

    @Test func doesNotResumeWhenNoLongerPaused() {
        // 用户或系统在中断期间已经恢复朗读：不再重复 resume。
        var policy = TtsAudioInterruptionPolicy()
        policy.interruptionBegan(isPlaying: true)
        #expect(policy.interruptionEnded(shouldResume: true, isPaused: false) == false)
    }

    @Test func manualPauseDuringInterruptionCancelsResume() {
        var policy = TtsAudioInterruptionPolicy()
        policy.interruptionBegan(isPlaying: true)
        policy.userCancelledResume()
        #expect(policy.interruptionEnded(shouldResume: true, isPaused: true) == false)
    }
}

@Suite("AudioCommandOwnership")
struct AudioCommandOwnershipTests {
    private let book = AudioCommandOwner.audioBook(UUID())

    @Test func laterClaimTakesOver() {
        var ownership = AudioCommandOwnership()
        #expect(ownership.active == nil)
        ownership.claim(book)
        #expect(ownership.isActive(book))
        // 朗读接管后，音频书回调不再生效。
        ownership.claim(.tts)
        #expect(ownership.isActive(.tts))
        #expect(!ownership.isActive(book))
    }

    @Test func releaseFallsBackToPreviousOwner() {
        var ownership = AudioCommandOwnership()
        ownership.claim(book)
        ownership.claim(.tts)
        let releasedTts = ownership.release(.tts)
        #expect(releasedTts)
        #expect(ownership.isActive(book))
        let releasedBook = ownership.release(book)
        #expect(releasedBook)
        #expect(ownership.active == nil)
    }

    @Test func releaseOnlyRemovesGivenOwner() {
        var ownership = AudioCommandOwnership()
        ownership.claim(.tts)
        // 未登记的控制者释放是空操作，不影响当前生效者。
        let released = ownership.release(book)
        #expect(released == false)
        #expect(ownership.isActive(.tts))
    }

    @Test func repeatedClaimKeepsSingleEntry() {
        var ownership = AudioCommandOwnership()
        ownership.claim(book)
        ownership.claim(.tts)
        ownership.claim(book)
        #expect(ownership.isActive(book))
        // 再次接管后释放一次即回落到朗读，而不是留下第二个音频书登记。
        let releasedBook = ownership.release(book)
        #expect(releasedBook)
        #expect(ownership.isActive(.tts))
        let releasedTts = ownership.release(.tts)
        #expect(releasedTts)
        #expect(ownership.active == nil)
    }
}
