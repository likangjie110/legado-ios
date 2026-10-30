import Testing
import Foundation
@testable import LegadoCore

// MARK: - 独立 Mock（避免与其他套件并行冲突；本套件内部共享状态，单一 .serialized 套件）

final class MediaTypeMockProtocol: URLProtocol {
    static var handler: ((URLRequest) -> (Int, Data)?)?
    static var lastRequest: URLRequest?
    /// 请求计数（用于断言「不发起网络请求」）
    static var requestCount = 0

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lastRequest = request
        Self.requestCount += 1
        guard let (code, data) = Self.handler?(request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://mock")!,
            statusCode: code, httpVersion: nil,
            headerFields: ["Content-Type": "application/json; charset=utf-8"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

// MARK: - 1.0 类型映射 + 1.1 content rule 媒体化

@Suite(.serialized)
struct MediaTypeAndContentRuleTests {

    private func context() -> WebBook.Context {
        WebBook.Context(client: HttpClient(session: makeMockSession(protocolClass: MediaTypeMockProtocol.self)))
    }

    // MARK: 1.0 类型映射

    @Test func androidVideoMapsToRouteThree() {
        var s = BookSource()
        s.bookSourceType = 4
        #expect(s.getBookType() == 3)
        #expect(Book(type: s.getBookType()).isVideo)
    }

    @Test func androidAudioImageTextMapDirectly() {
        var s = BookSource()
        s.bookSourceType = 1
        #expect(s.getBookType() == 1)
        s.bookSourceType = 2
        #expect(s.getBookType() == 2)
        s.bookSourceType = 0
        #expect(s.getBookType() == 0)
    }

    @Test func androidDownloadStationDefaultsToText() {
        // 下载站（Android 3）在 iOS 无对应 → 默认文本（避免落进视频路由）
        var s = BookSource()
        s.bookSourceType = 3
        #expect(s.getBookType() == 0)
        let book = Book(type: s.getBookType())
        #expect(!book.isVideo && !book.isAudio && !book.isImage)
    }

    @Test func defensiveFallbackForOutOfRangeValues() {
        // bookSourceType 为离散值（BookSourceType.kt：0-4），5/6/7 为离散集之外的异常值。
        // getBookType 的 default 分支对这类异常值做防御性回退（位标志式优先识别媒体类型），并非 Android 位标志语义。
        var s = BookSource()
        s.bookSourceType = 5 // 离散集外
        #expect(s.getBookType() == 3)
        s.bookSourceType = 6 // 离散集外
        #expect(s.getBookType() == 3)
        s.bookSourceType = 7 // 离散集外
        #expect(s.getBookType() == 3)
        s.bookSourceType = 3 // 离散 3 = 下载站 → 文本（case 分支优先）
        #expect(s.getBookType() == 0)
    }

    @Test func bookSourceTypeRoundtripUnchangedForExport() {
        // 导出 roundtrip：bookSourceType 原值不变，映射只在读取/路由侧
        var s = BookSource()
        s.bookSourceUrl = "https://roundtrip.example.com"
        s.bookSourceName = "roundtrip源"
        s.bookSourceType = 4
        let exported = BookSourceImporter.export([s])
        #expect(BookSourceImporter.parse(exported).first?.bookSourceType == 4)
    }

    @Test func legacyStoredVideoBookStillDetected() {
        // legacy 书已存 type=4（未走映射）仍应识别为视频；1/2 分别为音频/图片
        #expect(Book(type: 4).isVideo)
        #expect(Book(type: 1).isAudio)
        #expect(Book(type: 2).isImage)
    }

    // MARK: 1.1 content rule 媒体化

    private func makeSource(bookSourceType: Int64, ruleContent: String) -> BookSource {
        var s = BookSource()
        s.bookSourceUrl = "https://src.example.com"
        s.bookSourceName = "媒体源"
        s.bookSourceType = bookSourceType
        s.searchUrl = "https://api.example.com/search"
        s.ruleContent = ruleContent
        return s
    }

    private func makeBook(type: Int64) -> Book {
        var book = Book(bookUrl: "https://api.example.com/book/1", name: "媒体书")
        book.type = type
        book.tocUrl = "https://api.example.com/toc"
        return book
    }

    private func makeChapter() -> Chapter {
        Chapter(
            url: "https://api.example.com/content?cid=1",
            title: "第一章", baseUrl: "https://api.example.com/content",
            bookUrl: "https://api.example.com/book/1", index: 0
        )
    }

    @Test func nonMediaBookKeepsSubContentAppended() async throws {
        // 普通书源：subContent 保持原行为拼接进正文
        let source = makeSource(bookSourceType: 0, ruleContent: #"{"content":"$.content","subContent":"$.note"}"#)
        MediaTypeMockProtocol.handler = { _ in (200, Data(#"{"content":"正文","note":"补充"}"#.utf8)) }
        let content = try await WebBook.getContentAwait(
            bookSource: source, book: makeBook(type: 0), chapter: makeChapter(), context: context()
        )
        #expect(content == "正文\n补充")
    }

    @Test func videoBookSubContentBecomesDanmakuNotAppended() async throws {
        // 视频书：subContent 作为弹幕数据返回，不拼入正文
        let source = makeSource(bookSourceType: 4, ruleContent: #"{"content":"$.playUrl","subContent":"$.danmaku"}"#)
        MediaTypeMockProtocol.handler = { _ in
            (200, Data(#"{"playUrl":"https://cdn.example.com/video/1.mp4","danmaku":"<d p=\"1\">前方高能</d>"}"#.utf8))
        }
        let mc = try await WebBook.getMediaContentAwait(
            bookSource: source, book: makeBook(type: 3), chapter: makeChapter(), context: context()
        )
        #expect(mc.playUrl == "https://cdn.example.com/video/1.mp4")
        #expect(mc.danmaku == "<d p=\"1\">前方高能</d>")
        #expect(mc.lyric == nil)
    }

    @Test func videoBookJsonArrayContentTakesFirst() async throws {
        // content 为 JSON 数组字符串 → 取首项作为播放地址
        let source = makeSource(bookSourceType: 4, ruleContent: #"{"content":"$.urls"}"#)
        MediaTypeMockProtocol.handler = { _ in
            (200, Data(#"{"urls":"[\"https://cdn.example.com/video/a.mp4\",\"https://cdn.example.com/video/b.mp4\"]"}"#.utf8))
        }
        let mc = try await WebBook.getMediaContentAwait(
            bookSource: source, book: makeBook(type: 3), chapter: makeChapter(), context: context()
        )
        #expect(mc.playUrl == "https://cdn.example.com/video/a.mp4")
    }

    @Test func videoBookMultiLineContentTakesFirstLine() async throws {
        // content 为多行 URL（getString 对数组的默认行为）→ 取首行
        let source = makeSource(bookSourceType: 4, ruleContent: #"{"content":"$.urls"}"#)
        MediaTypeMockProtocol.handler = { _ in
            (200, Data(#"{"urls":["https://cdn.example.com/video/a.mp4","https://cdn.example.com/video/b.mp4"]}"#.utf8))
        }
        let mc = try await WebBook.getMediaContentAwait(
            bookSource: source, book: makeBook(type: 3), chapter: makeChapter(), context: context()
        )
        #expect(mc.playUrl == "https://cdn.example.com/video/a.mp4")
    }

    @Test func audioBookSubContentBecomesLyric() async throws {
        // 音频书：subContent 作为歌词返回，不拼入正文
        let source = makeSource(bookSourceType: 1, ruleContent: #"{"content":"$.playUrl","subContent":"$.lyric"}"#)
        MediaTypeMockProtocol.handler = { _ in
            (200, Data(#"{"playUrl":"https://cdn.example.com/audio/1.mp3","lyric":"[00:00] 缓缓飘落的枫叶"}"#.utf8))
        }
        let mc = try await WebBook.getMediaContentAwait(
            bookSource: source, book: makeBook(type: 1), chapter: makeChapter(), context: context()
        )
        #expect(mc.playUrl == "https://cdn.example.com/audio/1.mp3")
        #expect(mc.lyric == "[00:00] 缓缓飘落的枫叶")
        #expect(mc.danmaku == nil)
    }

    @Test func subContentHttpUrlIsFetched() async throws {
        // subContent 以 http 开头 → 先 AnalyzeUrl 拉取再作为弹幕/歌词
        let source = makeSource(bookSourceType: 4, ruleContent: #"{"content":"$.playUrl","subContent":"$.danmakuUrl"}"#)
        MediaTypeMockProtocol.handler = { req in
            let path = req.url?.path ?? ""
            if path == "/content" {
                return (200, Data(#"{"playUrl":"https://cdn.example.com/video/2.mp4","danmakuUrl":"https://dan.example.com/d.xml"}"#.utf8))
            }
            return (200, Data("<d p=\"2.5\">真实弹幕</d>".utf8))
        }
        let mc = try await WebBook.getMediaContentAwait(
            bookSource: source, book: makeBook(type: 3), chapter: makeChapter(), context: context()
        )
        #expect(mc.playUrl == "https://cdn.example.com/video/2.mp4")
        #expect(mc.danmaku == "<d p=\"2.5\">真实弹幕</d>")
        #expect(MediaTypeMockProtocol.lastRequest?.url?.absoluteString == "https://dan.example.com/d.xml")
    }

    @Test func emptyContentFallsBackToChapterUrl() async throws {
        // content 解析为空 → 回退 chapter.url
        let source = makeSource(bookSourceType: 4, ruleContent: #"{"content":"$.missing"}"#)
        MediaTypeMockProtocol.handler = { _ in (200, Data(#"{"other":"value"}"#.utf8)) }
        let chapter = makeChapter()
        let mc = try await WebBook.getMediaContentAwait(
            bookSource: source, book: makeBook(type: 3), chapter: chapter, context: context()
        )
        #expect(mc.playUrl == chapter.url)
    }

    @Test func noContentRuleReturnsChapterUrlWithoutFetch() async throws {
        // 无正文规则（toc 直出媒体地址）：不发起请求，直接返回 chapter.url
        var s = BookSource()
        s.bookSourceUrl = "https://src.example.com"
        s.bookSourceName = "直出源"
        s.bookSourceType = 1
        s.searchUrl = "https://api.example.com/search"
        let chapter = makeChapter()
        MediaTypeMockProtocol.handler = { _ in
            Issue.record("不应发起网络请求")
            return (200, Data("unexpected".utf8))
        }
        let mc = try await WebBook.getMediaContentAwait(
            bookSource: s, book: makeBook(type: 1), chapter: chapter, context: context()
        )
        #expect(mc.playUrl == chapter.url)
    }

    @Test func directMediaExtensionSkipsNetwork() async throws {
        // chapter.url 为直链媒体（.mp3）且 content rule 无有效播放地址选择器 → 直接返回 chapter.url，不发起 GET。
        var s = BookSource()
        s.bookSourceUrl = "https://src.example.com"
        s.bookSourceName = "直链源"
        s.bookSourceType = 1
        // content 为空、subContent 非空：命中「直链媒体 + 无有效 content」短路（区别于「双空」短路）
        s.ruleContent = #"{"subContent":"$.note"}"#
        let chapter = Chapter(
            url: "https://cdn.example.com/audio/1.mp3",
            title: "第一章", baseUrl: "https://cdn.example.com",
            bookUrl: "https://api.example.com/book/1", index: 0
        )
        MediaTypeMockProtocol.requestCount = 0
        MediaTypeMockProtocol.handler = { _ in
            Issue.record("不应发起网络请求")
            return (200, Data("unexpected".utf8))
        }
        let mc = try await WebBook.getMediaContentAwait(
            bookSource: s, book: makeBook(type: 1), chapter: chapter, context: context()
        )
        #expect(mc.playUrl == chapter.url)
        #expect(MediaTypeMockProtocol.requestCount == 0)
    }

    @Test func directMediaExtensionCaseInsensitive() async throws {
        // 扩展名大小写不敏感：.MP4 也应命中直链短路
        var s = BookSource()
        s.bookSourceUrl = "https://src.example.com"
        s.bookSourceName = "直链源"
        s.bookSourceType = 4
        s.ruleContent = #"{"subContent":"$.note"}"#
        let chapter = Chapter(
            url: "https://cdn.example.com/video/1.MP4",
            title: "第一章", baseUrl: "https://cdn.example.com",
            bookUrl: "https://api.example.com/book/1", index: 0
        )
        MediaTypeMockProtocol.requestCount = 0
        MediaTypeMockProtocol.handler = { _ in
            Issue.record("不应发起网络请求")
            return (200, Data("unexpected".utf8))
        }
        let mc = try await WebBook.getMediaContentAwait(
            bookSource: s, book: makeBook(type: 3), chapter: chapter, context: context()
        )
        #expect(mc.playUrl == chapter.url)
        #expect(MediaTypeMockProtocol.requestCount == 0)
    }

    @Test func subContentHttpFetchFailureYieldsNil() async throws {
        // subContent 为 http 且拉取失败（handler 返回 nil）→ danmaku 置 nil（而非空串，与文档「nil 表示无」一致）
        let source = makeSource(bookSourceType: 4, ruleContent: #"{"content":"$.playUrl","subContent":"$.danmakuUrl"}"#)
        MediaTypeMockProtocol.handler = { req in
            let path = req.url?.path ?? ""
            if path == "/content" {
                return (200, Data(#"{"playUrl":"https://cdn.example.com/video/3.mp4","danmakuUrl":"https://dan.example.com/err.xml"}"#.utf8))
            }
            return nil // subContent 拉取失败
        }
        let mc = try await WebBook.getMediaContentAwait(
            bookSource: source, book: makeBook(type: 3), chapter: makeChapter(), context: context()
        )
        #expect(mc.playUrl == "https://cdn.example.com/video/3.mp4")
        #expect(mc.danmaku == nil)
        #expect(mc.lyric == nil)
    }
}
