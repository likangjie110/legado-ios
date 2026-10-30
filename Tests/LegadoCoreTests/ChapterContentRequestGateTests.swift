import Testing
@testable import LegadoCore

/// 阅读器正文请求身份门（P1）：切章/重载后，旧请求不得通过校验回写当前章。
struct ChapterContentRequestGateTests {
    @Test func acceptsOnlyCurrentRequest() {
        var gate = ChapterContentRequestGate()
        let token = gate.begin(chapterIndex: 2, chapterURL: "https://x/c2")

        #expect(gate.accepts(token, currentIndex: 2, currentURL: "https://x/c2"))
        #expect(!gate.accepts(token, currentIndex: 3, currentURL: "https://x/c3"))
        #expect(!gate.accepts(token, currentIndex: 2, currentURL: "https://x/other"))
    }

    @Test func newRequestInvalidatesOldToken() {
        var gate = ChapterContentRequestGate()
        let old = gate.begin(chapterIndex: 0, chapterURL: "https://x/c0")
        let new = gate.begin(chapterIndex: 0, chapterURL: "https://x/c0")

        #expect(!gate.accepts(old, currentIndex: 0, currentURL: "https://x/c0"),
                "同章重载（替换净化开关等）也必须以最新请求为准")
        #expect(gate.accepts(new, currentIndex: 0, currentURL: "https://x/c0"))
    }

    @Test func invalidateRejectsAnyToken() {
        var gate = ChapterContentRequestGate()
        let token = gate.begin(chapterIndex: 1, chapterURL: "https://x/c1")
        gate.invalidate()
        #expect(!gate.accepts(token, currentIndex: 1, currentURL: "https://x/c1"))
    }

    @Test func noRequestRejects() {
        let gate = ChapterContentRequestGate()
        let token = ChapterContentRequestGate.Token(chapterIndex: 0, chapterURL: "https://x/c0")
        #expect(!gate.accepts(token, currentIndex: 0, currentURL: "https://x/c0"))
    }
}
