import Testing
import Foundation
import ZIPFoundation
@testable import LegadoCore

// MARK: - AndroidBackupAES

struct AndroidBackupAESTests {
    @Test func keyDerivation() {
        // MD5("") = d41d8cd98f00b204e9800998ecf8427e → 前 16 字符 ASCII
        let key = AndroidBackupAES.key(password: "")
        #expect(String(data: key, encoding: .utf8) == "d41d8cd98f00b204")
        #expect(key.count == 16)
    }

    @Test func encryptDecryptRoundTrip() {
        let key = AndroidBackupAES.key(password: "123456")
        let data = Data(#"{"bookSourceUrl":"https://x.com"}"#.utf8)
        guard let encrypted = AndroidBackupAES.encrypt(data, key: key) else {
            #expect(false, "加密失败")
            return
        }
        #expect(encrypted != data)
        let decrypted = AndroidBackupAES.decrypt(encrypted, key: key)
        #expect(decrypted == data)
    }

    @Test func wrongKeyFails() {
        let data = Data("hello".utf8)
        let enc = AndroidBackupAES.encrypt(data, key: AndroidBackupAES.key(password: "a"))
        let dec = AndroidBackupAES.decrypt(enc ?? Data(), key: AndroidBackupAES.key(password: "b"))
        #expect(dec != data)
    }
}

// MARK: - AndroidBackupImporter

struct AndroidBackupImporterTests {
    private func makeBackupZip() throws -> Data {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("bk-\(UUID().uuidString).zip")
        let archive = try Archive(url: temp, accessMode: .create)
        func add(_ path: String, _ data: Data) throws {
            try archive.addEntry(with: path, type: .file, uncompressedSize: UInt32(data.count)) { pos, size in
                let s = Int(pos)
                return data.subdata(in: s..<(s + size))
            }
        }
        // 明文 bookshelf.json（真实 Android 备份含全部非空字段）
        let books = #"[{"bookUrl":"https://x/book/1","name":"书A","author":"作者","origin":"https://src.com","originName":"源","tocUrl":"https://x/book/1","type":0,"group":0,"latestChapterTime":0,"lastCheckTime":0,"lastCheckCount":0,"totalChapterNum":0,"durChapterIndex":0,"durVolumeIndex":0,"chapterInVolumeIndex":0,"durChapterPos":0,"durChapterTime":0,"canUpdate":true,"order":0,"originOrder":0,"syncTime":0}]"#
        try add("backup/20240101-00/bookshelf.json", Data(books.utf8))
        // AES 加密 bookSource.json
        let sourceJSON = #"[{"bookSourceUrl":"https://src.com","bookSourceName":"源","enabled":true,"ruleSearch":{"bookList":"$.list"}}]"#
        let encrypted = AndroidBackupAES.encrypt(Data(sourceJSON.utf8), key: AndroidBackupAES.key(password: "pwd"))
            ?? Data(sourceJSON.utf8)
        try add("backup/20240101-00/bookSource.json", encrypted)
        let data = try Data(contentsOf: temp)
        try? FileManager.default.removeItem(at: temp)
        return data
    }

    @Test func importAndroidBackup() throws {
        let zip = try makeBackupZip()
        let app = try AppDatabase.inMemory()
        let result = try AndroidBackupImporter.importZip(data: zip, password: "pwd", database: app)

        #expect(result.books == 1)
        #expect(result.bookSources == 1)

        let books = BookRepository(db: app.dbQueue)
        #expect(try books.getBook("https://x/book/1")?.name == "书A")
        let sources = BookSourceRepository(db: app.dbQueue)
        #expect(try sources.getSource("https://src.com")?.bookSourceName == "源")
    }

    @Test func wrongPasswordSkipsEncrypted() throws {
        let zip = try makeBackupZip()
        let app = try AppDatabase.inMemory()
        let result = try AndroidBackupImporter.importZip(data: zip, password: "wrong", database: app)
        #expect(result.books == 1)
        #expect(result.bookSources == 0)
    }
}

// MARK: - WebSocketFrame

struct WebSocketFrameTests {
    @Test func encodeTextFrame() {
        let frame = WebSocketFrame(opcode: 1, payload: Data("你好".utf8))
        let data = frame.encode()
        #expect(data[data.startIndex] == 0x81) // FIN + text
        #expect(Int(data[data.startIndex + 1]) == "你好".utf8.count)
        #expect(data.suffix(from: data.index(data.startIndex, offsetBy: 2)) == Data("你好".utf8))
    }

    @Test func parseMaskedFrame() {
        let payload = Data("hello".utf8)
        let mask: [UInt8] = [0x12, 0x34, 0x56, 0x78]
        var masked = payload
        for i in masked.indices {
            masked[i] ^= mask[i % 4]
        }
        var frame = Data()
        frame.append(0x81)
        frame.append(UInt8(0x80 | payload.count))
        frame.append(contentsOf: mask)
        frame.append(masked)
        guard let (parsed, consumed) = WebSocketFrame.parse(frame) else {
            #expect(false, "解析失败")
            return
        }
        #expect(parsed.opcode == 1)
        #expect(parsed.payload == payload)
        #expect(consumed == frame.count)
    }

    @Test func acceptKeyKnownValue() {
        // RFC6455 示例
        #expect(WebSocketFrame.acceptKey(for: "dGhlIHNhbXBsZSBub25jZQ==") == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=")
    }
}

// MARK: - WebServerRouter

struct WebServerRouterTests {
    @Test func servesIndexHtml() {
        var api = WebServerRouter.ApiHandlers()
        api.getBookshelf = { [] }
        let router = WebServerRouter(api: api)
        let resp = router.handle(WebRequest(method: "GET", path: "/"))
        #expect(resp.status == 200)
        #expect(String(data: resp.body, encoding: .utf8)?.contains("<div") == true ||
                String(data: resp.body, encoding: .utf8)?.contains("<!DOCTYPE") == true ||
                String(data: resp.body, encoding: .utf8)?.contains("<html") == true)
    }

    @Test func apiGetBookshelf() {
        var api = WebServerRouter.ApiHandlers()
        api.getBookshelf = { [["name": "书A"]] }
        let router = WebServerRouter(api: api)
        let resp = router.handle(WebRequest(method: "GET", path: "/getBookshelf"))
        #expect(resp.status == 200)
        #expect(String(data: resp.body, encoding: .utf8)?.contains("书A") == true)
    }

    @Test func notFound() {
        let router = WebServerRouter(api: WebServerRouter.ApiHandlers())
        let resp = router.handle(WebRequest(method: "GET", path: "/nope"))
        #expect(resp.status == 404)
    }
}

// MARK: - AudioPlaylistController

final class FakeAudioPlayer: AudioPlayer {
    var onFinished: (() -> Void)?
    var playedURLs: [String] = []
    var isPlaying = false
    func play(url: URL) { playedURLs.append(url.absoluteString); isPlaying = true }
    func pause() { isPlaying = false }
    func resume() { isPlaying = true }
    func stop() { isPlaying = false }
}

struct AudioPlaylistControllerTests {
    @Test func sequentialPlayback() {
        let player = FakeAudioPlayer()
        let controller = AudioPlaylistController(player: player)
        controller.setItems(["https://x/1.mp3", "https://x/2.mp3"])
        controller.play()
        #expect(player.playedURLs == ["https://x/1.mp3"])
        player.onFinished?() // 播完自动下一首
        #expect(player.playedURLs.last == "https://x/2.mp3")
        player.onFinished?() // 循环回第一首
        #expect(player.playedURLs.last == "https://x/1.mp3")
    }

    @Test func nextPrevious() {
        let player = FakeAudioPlayer()
        let controller = AudioPlaylistController(player: player)
        controller.setItems(["a", "b", "c"])
        controller.next()
        #expect(controller.currentIndex == 1)
        controller.previous()
        #expect(controller.currentIndex == 0)
        controller.previous() // 循环
        #expect(controller.currentIndex == 2)
    }
}

// MARK: - LegadoWebServer 集成（真实 NWListener + URLSession）

@Suite(.serialized)
struct LegadoWebServerIntegrationTests {
    @Test func servesOverHTTP() async throws {
        var api = WebServerRouter.ApiHandlers()
        api.getBookshelf = { [["name": "书A"]] }
        let server = LegadoWebServer(port: 0, router: WebServerRouter(api: api))
        try server.start()
        // 等待 ready
        var waited = 0
        while server.boundPort == 0 && waited < 100 {
            try await Task.sleep(nanoseconds: 50_000_000)
            waited += 1
        }
        guard server.boundPort != 0 else {
            #expect(server.boundPort != 0, "服务器未就绪")
            return
        }
        let base = "http://127.0.0.1:\(server.boundPort)"
        // API
        let (apiData, apiResp) = try await URLSession.shared.data(from: URL(string: base + "/getBookshelf")!)
        #expect((apiResp as? HTTPURLResponse)?.statusCode == 200)
        #expect(String(data: apiData, encoding: .utf8)?.contains("书A") == true)
        // 静态 index.html
        let (htmlData, htmlResp) = try await URLSession.shared.data(from: URL(string: base + "/")!)
        #expect((htmlResp as? HTTPURLResponse)?.statusCode == 200)
        #expect(!htmlData.isEmpty)
        server.stop()
    }
}
