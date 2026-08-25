import Testing
import Foundation
import ZIPFoundation
@testable import LegadoCore

// MARK: - ChapterContentStore

struct ChapterContentStoreTests {
    @Test func saveLoadRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("store-\(UUID().uuidString)")
        let store = ChapterContentStore(baseURL: dir)
        try store.save(bookUrl: "https://a/book", chapterUrl: "https://a/c1", content: "第一章正文")
        #expect(store.load(bookUrl: "https://a/book", chapterUrl: "https://a/c1") == "第一章正文")
        #expect(store.exists(bookUrl: "https://a/book", chapterUrl: "https://a/c1"))
        #expect(store.load(bookUrl: "https://a/book", chapterUrl: "https://a/c2") == nil)
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func booksIsolated() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("store-\(UUID().uuidString)")
        let store = ChapterContentStore(baseURL: dir)
        try store.save(bookUrl: "bookA", chapterUrl: "c1", content: "A")
        try store.save(bookUrl: "bookB", chapterUrl: "c1", content: "B")
        #expect(store.load(bookUrl: "bookA", chapterUrl: "c1") == "A")
        #expect(store.load(bookUrl: "bookB", chapterUrl: "c1") == "B")
        try? FileManager.default.removeItem(at: dir)
    }

    /// 删除书籍级联：按书清理内容缓存，其他书不受影响
    @Test func deleteBookRemovesOnlyThatBook() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("store-\(UUID().uuidString)")
        let store = ChapterContentStore(baseURL: dir)
        try store.save(bookUrl: "bookA", chapterUrl: "c1", content: "A")
        try store.save(bookUrl: "bookB", chapterUrl: "c1", content: "B")
        try store.deleteBook(bookUrl: "bookA")
        #expect(store.load(bookUrl: "bookA", chapterUrl: "c1") == nil, "A 书缓存应被清空")
        #expect(store.load(bookUrl: "bookB", chapterUrl: "c1") == "B", "B 书缓存不受影响")
        // 删除不存在的书不应抛错
        #expect(throws: Never.self) { try store.deleteBook(bookUrl: "不存在") }
        try? FileManager.default.removeItem(at: dir)
    }
}

// MARK: - BookmarkRepository

struct BookmarkRepositoryTests {
    @Test func deleteBookmarksByBookUrl() throws {
        let app = try AppDatabase.inMemory()
        let repo = BookmarkRepository(db: app.dbQueue)

        func makeBookmark(_ time: Int64, bookUrl: String, name: String) -> Bookmark {
            var b = Bookmark()
            b.time = time
            b.bookUrl = bookUrl
            b.bookName = name
            b.chapterName = "第一章"
            return b
        }
        try repo.saveBookmark(makeBookmark(1, bookUrl: "bookA", name: "书A"))
        try repo.saveBookmark(makeBookmark(2, bookUrl: "bookA", name: "书A"))
        try repo.saveBookmark(makeBookmark(3, bookUrl: "bookB", name: "书B"))

        try repo.deleteBookmarks(bookUrl: "bookA")

        let all = try app.dbQueue.read { db in try Bookmark.fetchAll(db) }
        #expect(all.count == 1, "只应删除 bookA 的书签")
        #expect(all.first?.bookName == "书B")
    }
}

// MARK: - LocalBookImporter

struct LocalBookImporterTests {
    private func makeTxtData() -> Data {
        let longBody = String(repeating: "这是正文内容，讲述故事的发展。", count: 90) // >1000 字
        return Data("""
        第一章 开局
        \(longBody)

        第二章 发展
        \(longBody)

        第三章 高潮
        \(longBody)
        """.utf8)
    }

    @Test func importTxt() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("测试书.txt")
        try makeTxtData().write(to: url)
        let rule = TxtTocRule(id: 1, name: "章节", rule: "^(第[一二三四五六七八九十百千0-9]+章)",
                              replacement: "", example: nil, serialNumber: 0, enable: true)
        let imported = try LocalBookImporter.importFile(url: url, tocRules: [rule])
        #expect(imported.book.name == "测试书")
        #expect(imported.book.origin == "loc_book")
        #expect(imported.chapters.count == 3)
        #expect(imported.chapters[0].title == "第一章")
        #expect(imported.contents.count == 3)
        #expect(imported.contents[0].contains("这是正文内容"))
        #expect(imported.contents[1].contains("这是正文内容"))
        try? FileManager.default.removeItem(at: url)
    }

    @Test func importEpub() throws {
        let epubData = try makeSampleEpub()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("测试.epub")
        try epubData.write(to: url)
        let imported = try LocalBookImporter.importFile(url: url)
        #expect(imported.book.name == "测试书")
        #expect(imported.book.author == "作者甲")
        #expect(imported.book.origin == "loc_epub")
        #expect(imported.chapters.count == 2)
        #expect(imported.chapters[0].title == "第一章 测试")
        #expect(imported.contents[0].contains("正文一"))
        try? FileManager.default.removeItem(at: url)
    }

    @Test func unsupportedFormat() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("x.pdf")
        try Data("pdf".utf8).write(to: url)
        #expect(throws: (any Error).self) {
            try LocalBookImporter.importFile(url: url)
        }
        try? FileManager.default.removeItem(at: url)
    }

    private func makeSampleEpub() throws -> Data {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("t-\(UUID().uuidString).epub")
        let archive = try Archive(url: temp, accessMode: .create)
        func add(_ path: String, _ content: String) throws {
            let data = Data(content.utf8)
            try archive.addEntry(with: path, type: .file, uncompressedSize: UInt32(data.count)) { pos, size in
                let s = Int(pos)
                return data.subdata(in: s..<(s + size))
            }
        }
        try add("mimetype", "application/epub+zip")
        try add("META-INF/container.xml", """
        <?xml version="1.0"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
        </container>
        """)
        try add("OEBPS/content.opf", """
        <?xml version="1.0"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:title>测试书</dc:title><dc:creator>作者甲</dc:creator>
          </metadata>
          <manifest>
            <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
            <item id="c1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
            <item id="c2" href="ch2.xhtml" media-type="application/xhtml+xml"/>
          </manifest>
          <spine><itemref idref="c1"/><itemref idref="c2"/></spine>
        </package>
        """)
        try add("OEBPS/nav.xhtml", """
        <?xml version="1.0"?>
        <html xmlns="http://www.w3.org/1999/xhtml"><body><nav><ol>
          <li><a href="ch1.xhtml">第一章 测试</a></li>
          <li><a href="ch2.xhtml">第二章 测试</a></li>
        </ol></nav></body></html>
        """)
        try add("OEBPS/ch1.xhtml", """
        <html xmlns="http://www.w3.org/1999/xhtml"><body><h1>第一章 测试</h1><p>正文一。</p></body></html>
        """)
        try add("OEBPS/ch2.xhtml", """
        <html xmlns="http://www.w3.org/1999/xhtml"><body><h1>第二章 测试</h1><p>正文二。</p></body></html>
        """)
        let data = try Data(contentsOf: temp)
        try? FileManager.default.removeItem(at: temp)
        return data
    }
}

// MARK: - TTS

/// 测试用假引擎：记录调用
final class FakeTtsEngine: TtsEngine {
    var onFinished: (() -> Void)?
    var onWillSpeakRange: ((NSRange) -> Void)?
    var spoken: [String] = []
    var paused = false
    var stopped = false
    var isSpeaking: Bool { !spoken.isEmpty && !stopped }

    func speak(_ text: String, rate: Float, pitch: Float, volume: Float) {
        spoken.append(text)
    }
    func pause() { paused = true }
    func resume() { paused = false }
    func stop() { stopped = true }
}

struct TtsControllerTests {
    @Test func sequentialSpeak() {
        let engine = FakeTtsEngine()
        let controller = TtsController(engine: engine)
        controller.start(["第一段", "第二段", "第三段"])
        #expect(engine.spoken == ["第一段"])
        #expect(controller.currentIndex == 0)
        #expect(controller.state == .playing)

        engine.onFinished?()
        #expect(engine.spoken == ["第一段", "第二段"])
        #expect(controller.currentIndex == 1)

        engine.onFinished?()
        engine.onFinished?()
        #expect(engine.spoken == ["第一段", "第二段", "第三段"])
        #expect(controller.state == .idle)
        #expect(controller.currentIndex == 0)
    }

    @Test func startFromIndex() {
        let engine = FakeTtsEngine()
        let controller = TtsController(engine: engine)
        controller.start(["a", "b", "c"], from: 1)
        #expect(engine.spoken == ["b"])
        #expect(controller.currentIndex == 1)
    }

    @Test func jumpToSegment() {
        let engine = FakeTtsEngine()
        let controller = TtsController(engine: engine)
        controller.start(["a", "b", "c"])
        #expect(controller.segmentCount == 3)
        controller.jump(to: 2)
        #expect(controller.currentIndex == 2)
        #expect(controller.state == .playing)
        #expect(engine.spoken == ["a", "c"])
    }

    @Test func engineRangePropagatesToController() {
        let engine = FakeTtsEngine()
        let controller = TtsController(engine: engine)
        var received: [NSRange] = []
        controller.onCurrentRange = { received.append($0) }
        controller.start(["甲句。乙句。"])
        // AVSpeech willSpeakRange 引擎回调 → 控制器转发
        engine.onWillSpeakRange?(NSRange(location: 0, length: 3))
        #expect(received == [NSRange(location: 0, length: 3)])
        engine.onWillSpeakRange?(NSRange(location: 4, length: 3))
        #expect(received.count == 2)
    }

    @Test func jumpClampsIndex() {
        let engine = FakeTtsEngine()
        let controller = TtsController(engine: engine)
        controller.start(["a", "b"])
        controller.jump(to: 99)
        #expect(controller.currentIndex == 1)
        controller.jump(to: -3)
        #expect(controller.currentIndex == 0)
    }

    @Test func pauseResumeStop() {
        let engine = FakeTtsEngine()
        let controller = TtsController(engine: engine)
        controller.start(["a", "b"])
        controller.pause()
        #expect(controller.state == .paused)
        #expect(engine.paused)
        controller.resume()
        #expect(controller.state == .playing)
        controller.stop()
        #expect(controller.state == .idle)
        #expect(engine.stopped)
    }

    @Test func stateCallbacks() {
        let engine = FakeTtsEngine()
        let controller = TtsController(engine: engine)
        var states: [TtsController.State] = []
        controller.onStateChange = { state, _ in states.append(state) }
        controller.start(["a"])
        engine.onFinished?()
        #expect(states == [.playing, .idle])
    }

    // MARK: - 定时停止（P1-4，注入时钟）

    @Test func timerStopsAfterDeadline() {
        var now = Date(timeIntervalSince1970: 1_000_000)
        let engine = FakeTtsEngine()
        let controller = TtsController(engine: engine, clock: { now })
        controller.start(["一段", "二段"])
        controller.startTimer(60)
        #expect(controller.timerDeadline != nil)

        // 未到点：保持播放
        now = now.addingTimeInterval(59)
        controller.tick()
        #expect(controller.state == .playing)

        // 到点：自动停止并清除定时
        now = now.addingTimeInterval(2)
        controller.tick()
        #expect(controller.state == .idle)
        #expect(engine.stopped)
        #expect(controller.timerDeadline == nil)
    }

    @Test func cancelTimerClearsDeadline() {
        let controller = TtsController(engine: FakeTtsEngine(), clock: { Date() })
        controller.start(["一段"])
        controller.startTimer(60)
        controller.cancelTimer()
        #expect(controller.timerDeadline == nil)
        controller.tick() // 无定时不应有任何副作用
        #expect(controller.state == .playing)
    }

    @Test func zeroOrNegativeTimerDisables() {
        let controller = TtsController(engine: FakeTtsEngine(), clock: { Date() })
        controller.startTimer(0)
        #expect(controller.timerDeadline == nil)
        controller.startTimer(-5)
        #expect(controller.timerDeadline == nil)
    }
}
