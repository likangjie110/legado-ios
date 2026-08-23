import Testing
import Foundation
@testable import LegadoCore

/// 通用导入服务（ImportService）+ 类型识别（ImportRecognizer）
struct ImportServiceTests {
    let service: ImportService
    let db: AppDatabase

    init() throws {
        db = try AppDatabase.inMemory()
        service = ImportService(
            sources: BookSourceRepository(db: db.dbQueue),
            rss: RssRepository(db: db.dbQueue),
            search: SearchRepository(db: db.dbQueue),
            system: SystemRepository(db: db.dbQueue)
        )
    }

    // MARK: - 识别

    @Test func recognizeAllKinds() {
        #expect(ImportRecognizer.recognize(#"{"bookSourceUrl":"https://a","bookSourceName":"源"}"#) == .bookSource)
        #expect(ImportRecognizer.recognize(#"{"sourceUrl":"https://a","sourceName":"源"}"#) == .rssSource)
        #expect(ImportRecognizer.recognize(#"{"pattern":"a","replacement":"b"}"#) == .replaceRule)
        #expect(ImportRecognizer.recognize(#"{"name":"规则","rule":"第(.+?)章","replacement":"$1"}"#) == .txtTocRule)
        #expect(ImportRecognizer.recognize(#"{"name":"词典","urlRule":"https://a"}"#) == .dictRule)
        #expect(ImportRecognizer.recognize(#"{"name":"TTS","url":"https://a","contentType":"audio/mpeg"}"#) == .httpTTS)
        #expect(ImportRecognizer.recognize("随便一段文本") == .unknown)
    }

    @Test func recognizeArrayTakesFirst() {
        #expect(ImportRecognizer.recognize(#"[{"bookSourceUrl":"https://a","bookSourceName":"源"},{"sourceUrl":"https://b"}]"#) == .bookSource)
    }

    // MARK: - 导入

    @Test func importBookSource() throws {
        let json = #"[{"bookSourceUrl":"https://a.com/c.json","bookSourceName":"源A"},{"bookSourceUrl":"https://b.com/c.json","bookSourceName":"源B"}]"#
        let r = service.importText(json)
        #expect(r.kind == .bookSource)
        #expect(r.count == 2)
        #expect(r.error == nil)
        #expect(try service.sources.allSources().count == 2)
    }

    @Test func importRssSource() throws {
        let json = #"[{"sourceUrl":"https://a.com/feed","sourceName":"RSS源"}]"#
        let r = service.importText(json)
        #expect(r.kind == .rssSource)
        #expect(r.count == 1)
        #expect(try service.rss.allRssSources().count == 1)
    }

    @Test func importReplaceRule() throws {
        let json = #"[{"name":"规则","pattern":"广告","replacement":"","scopeTitle":false,"scopeContent":true,"isEnabled":true,"isRegex":false,"timeoutMillisecond":3000,"sortOrder":0}]"#
        let r = service.importText(json)
        #expect(r.kind == .replaceRule)
        #expect(r.count == 1)
        #expect(try service.search.allReplaceRules().count == 1)
        #expect(try service.search.allReplaceRules()[0].pattern == "广告")
    }

    @Test func importTxtTocRule() throws {
        let json = #"[{"id":1,"name":"目录规则","rule":"第(.+?)章","replacement":"$1","serialNumber":0,"enable":true}]"#
        let r = service.importText(json)
        #expect(r.kind == .txtTocRule)
        #expect(r.count == 1)
        #expect(try service.system.allTxtTocRules().count == 1)
    }

    @Test func importDictRule() throws {
        let json = #"[{"name":"词典","urlRule":"https://a/lookup?w={{key}}","showRule":"$","enabled":true,"sortNumber":0}]"#
        let r = service.importText(json)
        #expect(r.kind == .dictRule)
        #expect(r.count == 1)
        #expect(try service.system.allDictRules().count == 1)
    }

    @Test func importHttpTTS() throws {
        let json = #"[{"id":1,"name":"TTS","url":"https://a/tts","contentType":"audio/mpeg","lastUpdateTime":0}]"#
        let r = service.importText(json)
        #expect(r.kind == .httpTTS)
        #expect(r.count == 1)
        #expect(try service.system.allTTS().count == 1)
    }

    @Test func singleObjectWrapped() throws {
        let json = #"{"bookSourceUrl":"https://a.com/c.json","bookSourceName":"单源"}"#
        let r = service.importText(json)
        #expect(r.kind == .bookSource)
        #expect(r.count == 1)
        #expect(try service.sources.allSources().count == 1)
    }

    @Test func unknownTextReturnsError() {
        let r = service.importText("不是 JSON 内容")
        #expect(r.kind == .unknown)
        #expect(r.error != nil)
    }
}
