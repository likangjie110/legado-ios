import CoreGraphics
import Foundation
import Testing
@testable import LegadoCore

@Suite("ReaderTapActions")
struct ReaderTapActionsTests {

    @Test func defaultConfigKeepsLegacyColumnsBehavior() {
        let config = ReaderTapActions.default
        #expect(config.action(row: 0, column: 0) == .prevPage)
        #expect(config.action(row: 1, column: 1) == .toggleMenu)
        #expect(config.action(row: 2, column: 2) == .nextPage)
        #expect(config.slots.count == 9)
    }

    @Test func shortSlotListPadsWithNoneAndLongListTruncates() {
        let padded = ReaderTapActions(slots: [.openTOC])
        #expect(padded.slots.count == 9)
        #expect(padded.slots[0] == .openTOC)
        #expect(padded.slots[8] == .none)

        let truncated = ReaderTapActions(slots: Array(repeating: .nextPage, count: 12))
        #expect(truncated.slots.count == 9)
    }

    @Test func encodeDecodeRoundTrip() {
        let config = ReaderTapActions.default
            .replacing(row: 0, column: 0, with: .openTOC)
            .replacing(row: 2, column: 1, with: .toggleTTS)
        let decoded = ReaderTapActions.decode(config.encoded())
        #expect(decoded == config)
        #expect(decoded.action(row: 0, column: 0) == .openTOC)
        #expect(decoded.action(row: 2, column: 1) == .toggleTTS)
    }

    @Test func decodeFallsBackOnInvalidOrUnknownValues() {
        #expect(ReaderTapActions.decode("") == .default)
        #expect(ReaderTapActions.decode("{not json") == .default)
        // 未知动作不允许静默降级为 none：整组回退默认
        #expect(ReaderTapActions.decode("[\"openTOC\",\"unknownAction\"]") == .default)
        // 数量不足仍是合法 JSON：补 none
        let partial = ReaderTapActions.decode("[\"openTOC\"]")
        #expect(partial.slots[0] == .openTOC)
        #expect(partial.slots[8] == .none)
    }

    @Test func pointResolutionUsesConfiguredGrid() {
        let config = ReaderTapActions.default
            .replacing(row: 0, column: 0, with: .openTOC)
            .replacing(row: 1, column: 1, with: .toggleBookmark)
            .replacing(row: 2, column: 2, with: .toggleTTS)
        let size = CGSize(width: 300, height: 300)
        #expect(ReaderTapZone.action(point: CGPoint(x: 10, y: 10), in: size, actions: config) == .openTOC)
        #expect(ReaderTapZone.action(point: CGPoint(x: 150, y: 150), in: size, actions: config) == .toggleBookmark)
        #expect(ReaderTapZone.action(point: CGPoint(x: 290, y: 290), in: size, actions: config) == .toggleTTS)
        // 零尺寸安全
        #expect(ReaderTapZone.action(point: .zero, in: .zero, actions: config) == .none)
    }

    @Test func replacingOutOfRangeIsIgnored() {
        let config = ReaderTapActions.default
        #expect(config.replacing(row: 3, column: 0, with: .openTOC) == config)
        #expect(config.replacing(row: 0, column: -1, with: .openTOC) == config)
    }
}

@Suite("ReaderProgressUndo")
struct ReaderProgressUndoTests {

    @Test func recordTakeConsumeOnce() {
        var undo = ReaderProgressUndo()
        #expect(!undo.canUndo)
        #expect(undo.take() == nil)

        let snapshot = ReaderProgressSnapshot(mode: .page, globalPage: 42, chapterIndex: 3)
        undo.record(snapshot)
        #expect(undo.canUndo)
        #expect(undo.take() == snapshot)
        #expect(!undo.canUndo)
        #expect(undo.take() == nil)
    }

    @Test func recordOverwritesPreviousSnapshot() {
        var undo = ReaderProgressUndo()
        undo.record(ReaderProgressSnapshot(mode: .page, globalPage: 1, chapterIndex: 0))
        let latest = ReaderProgressSnapshot(mode: .chapter, globalPage: 9, chapterIndex: 4)
        undo.record(latest)
        #expect(undo.take() == latest)
    }

    @Test func clearDropsPendingUndo() {
        var undo = ReaderProgressUndo()
        undo.record(ReaderProgressSnapshot(mode: .chapter, globalPage: 0, chapterIndex: 2))
        undo.clear()
        #expect(!undo.canUndo)
        #expect(undo.take() == nil)
    }
}
