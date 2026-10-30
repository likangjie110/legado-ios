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

    @Test func wrongPasswordFailsWholeImport() throws {
        let zip = try makeBackupZip()
        let app = try AppDatabase.inMemory()
        // 加密文件无法解析 = 备份不完整：整体失败并保留可诊断错误，不再静默部分导入
        #expect(throws: AndroidBackupImporter.BackupError.self) {
            _ = try AndroidBackupImporter.importZip(data: zip, password: "wrong", database: app)
        }
        #expect(try BookRepository(db: app.dbQueue).allBooks().isEmpty)
        #expect(try BookSourceRepository(db: app.dbQueue).allSources().isEmpty)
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
    private(set) var stopCount = 0
    private(set) var rates: [Float] = []
    func play(url: URL) { playedURLs.append(url.absoluteString); isPlaying = true }
    func pause() { isPlaying = false }
    func resume() { isPlaying = true }
    func stop() { stopCount += 1; isPlaying = false }
    func setRate(_ rate: Float) { rates.append(rate) }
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

    // MARK: - 定时停止（B15，注入时钟）

    @Test func timerStopsAfterDeadline() {
        var now = Date(timeIntervalSince1970: 1_000_000)
        let player = FakeAudioPlayer()
        let controller = AudioPlaylistController(player: player, clock: { now })
        controller.setItems(["https://x/1.mp3", "https://x/2.mp3"])
        controller.play()
        #expect(controller.isPlaying)

        controller.startTimer(10)
        let baseline = player.stopCount
        #expect(controller.timerDeadline != nil)

        // 未到点：保持播放
        now = now.addingTimeInterval(5)
        controller.tick()
        #expect(controller.isPlaying)
        #expect(player.stopCount == baseline)
        #expect(controller.timerDeadline != nil)

        // 到点：自动停止并清除定时
        now = now.addingTimeInterval(6)
        controller.tick()
        #expect(!controller.isPlaying)
        #expect(player.stopCount == baseline + 1)
        #expect(controller.timerDeadline == nil)
    }

    @Test func cancelTimerClearsDeadline() {
        var now = Date(timeIntervalSince1970: 1_000_000)
        let player = FakeAudioPlayer()
        let controller = AudioPlaylistController(player: player, clock: { now })
        controller.setItems(["https://x/1.mp3", "https://x/2.mp3"])
        controller.play()

        controller.startTimer(60)
        controller.cancelTimer()
        #expect(controller.timerDeadline == nil)
        now = now.addingTimeInterval(120)
        controller.tick() // 无定时不应有任何副作用
        #expect(controller.isPlaying)
    }

    @Test func zeroOrNegativeTimerDisables() {
        var now = Date(timeIntervalSince1970: 1_000_000)
        let player = FakeAudioPlayer()
        let controller = AudioPlaylistController(player: player, clock: { now })
        controller.setItems(["https://x/1.mp3", "https://x/2.mp3"])
        controller.play()

        controller.startTimer(0)
        #expect(controller.timerDeadline == nil)
        controller.startTimer(-5)
        #expect(controller.timerDeadline == nil)
        now = now.addingTimeInterval(100)
        controller.tick()
        #expect(controller.isPlaying)
    }

    @Test func playPauseAndNextKeepTimer() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let player = FakeAudioPlayer()
        let controller = AudioPlaylistController(player: player, clock: { now })
        controller.setItems(["https://x/1.mp3", "https://x/2.mp3"])
        controller.play()

        controller.startTimer(60)
        let deadline = controller.timerDeadline

        controller.playPause()
        controller.next()
        #expect(controller.timerDeadline != nil)
        #expect(controller.timerDeadline == deadline)
    }

    // MARK: - 倍速（B15）

    @Test func setRateForwardsToPlayer() {
        let player = FakeAudioPlayer()
        let controller = AudioPlaylistController(player: player)
        controller.setRate(1.5)
        #expect(player.rates.last == 1.5)  // 转发到底层播放器
        #expect(controller.rate == 1.5)
    }

    @Test func setRateClampsOutOfRange() {
        let player = FakeAudioPlayer()
        let controller = AudioPlaylistController(player: player)
        controller.setRate(0.1)  // 低于下限 → 0.25
        #expect(player.rates.last == 0.25)
        #expect(controller.rate == 0.25)
        controller.setRate(3.0)  // 高于上限 → 2.0
        #expect(player.rates.last == 2.0)
        #expect(controller.rate == 2.0)
    }

    @Test func setRateUpdatesControllerState() {
        let player = FakeAudioPlayer()
        let controller = AudioPlaylistController(player: player)
        #expect(controller.rate == 1.0)  // 默认 1.0
        controller.setRate(2.0)
        #expect(controller.rate == 2.0)
        controller.setRate(1.0)
        #expect(controller.rate == 1.0)
    }

    // MARK: - 播放模式（B15：顺序 / 单曲循环 / 随机）

    @Test func singleModeAutoPlayReplaysCurrent() {
        let player = FakeAudioPlayer()
        let controller = AudioPlaylistController(player: player)
        controller.setItems(["https://x/1.mp3", "https://x/2.mp3"])
        controller.setPlayMode(.single)
        controller.play()
        #expect(player.playedURLs.last == "https://x/1.mp3")
        let count = player.playedURLs.count
        player.onFinished?() // 自动播完：应重播当前，不前进
        #expect(player.playedURLs.count == count + 1)
        #expect(player.playedURLs.last == "https://x/1.mp3")
        #expect(controller.currentIndex == 0)
    }

    @Test func singleModeManualNextStillAdvances() {
        let player = FakeAudioPlayer()
        let controller = AudioPlaylistController(player: player)
        controller.setItems(["https://x/1.mp3", "https://x/2.mp3"])
        controller.setPlayMode(.single)
        controller.play()
        controller.next() // 手动下一曲仍前进
        #expect(controller.currentIndex == 1)
        #expect(player.playedURLs.last == "https://x/2.mp3")
    }

    @Test func shufflePicksDifferentLegalIndex() {
        let player = FakeAudioPlayer()
        let controller = AudioPlaylistController(player: player)
        controller.setItems(["https://x/1.mp3", "https://x/2.mp3", "https://x/3.mp3", "https://x/4.mp3"])
        controller.setPlayMode(.shuffle)
        controller.play()
        var prev = controller.currentIndex
        for _ in 0..<30 {
            player.onFinished?()
            let idx = controller.currentIndex
            #expect(idx >= 0 && idx < controller.items.count) // 合法
            #expect(idx != prev) // 与上一首不同
            prev = idx
        }
    }

    @Test func shuffleSingleItemStaysCurrent() {
        let player = FakeAudioPlayer()
        let controller = AudioPlaylistController(player: player)
        controller.setItems(["https://x/solo.mp3"])
        controller.setPlayMode(.shuffle)
        controller.play()
        player.onFinished?()
        #expect(controller.currentIndex == 0)
        #expect(player.playedURLs.last == "https://x/solo.mp3")
    }

    @Test func orderModeAdvancesSequentially() {
        let player = FakeAudioPlayer()
        let controller = AudioPlaylistController(player: player)
        controller.setItems(["https://x/1.mp3", "https://x/2.mp3", "https://x/3.mp3"])
        #expect(controller.playMode == .order) // 默认顺序
        controller.play()
        let start = controller.currentIndex
        player.onFinished?()
        #expect(controller.currentIndex == (start + 1) % controller.items.count)
        #expect(player.playedURLs.last == "https://x/2.mp3")
    }
}

// MARK: - LegadoWebServer 集成（真实 NWListener + URLSession）

@Suite(.serialized)
struct LegadoWebServerIntegrationTests {
    @Test func servesOverHTTP() async throws {
        var api = WebServerRouter.ApiHandlers()
        api.getBookshelf = { [["name": "书A"]] }
        let server = LegadoWebServer(port: 0, router: WebServerRouter(api: api), authToken: "test-token")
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
        // 无令牌 → 401
        let (_, noTokenResp) = try await URLSession.shared.data(from: URL(string: base + "/getBookshelf")!)
        #expect((noTokenResp as? HTTPURLResponse)?.statusCode == 401)
        // 带令牌 → API 200
        let (apiData, apiResp) = try await URLSession.shared.data(from: URL(string: base + "/getBookshelf?token=test-token")!)
        #expect((apiResp as? HTTPURLResponse)?.statusCode == 200)
        #expect(String(data: apiData, encoding: .utf8)?.contains("书A") == true)
        // 静态 index.html 免令牌
        let (htmlData, htmlResp) = try await URLSession.shared.data(from: URL(string: base + "/")!)
        #expect((htmlResp as? HTTPURLResponse)?.statusCode == 200)
        #expect(!htmlData.isEmpty)
        server.stop()
    }
}
