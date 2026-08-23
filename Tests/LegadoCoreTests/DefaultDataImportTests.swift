import Testing
import GRDB
@testable import LegadoCore

@Suite("DefaultDataImport")
struct DefaultDataImportTests {
    let app: AppDatabase
    let repo: SystemRepository

    init() throws {
        app = try AppDatabase.inMemory()
        repo = SystemRepository(db: app.dbQueue)
    }

    @Test("空表导入全部默认规则")
    func importAllWhenEmpty() throws {
        let n = try DefaultData.importTxtTocDefaultRules(into: repo)
        #expect(n == DefaultData.defaultTxtTocRules.count)
        #expect(try repo.allTxtTocRules().count == DefaultData.defaultTxtTocRules.count)
    }

    @Test("再次导入幂等（不重复）")
    func idempotent() throws {
        _ = try DefaultData.importTxtTocDefaultRules(into: repo)
        let second = try DefaultData.importTxtTocDefaultRules(into: repo)
        #expect(second == 0)
        #expect(try repo.allTxtTocRules().count == DefaultData.defaultTxtTocRules.count)
    }

    @Test("同名校规则跳过但补缺")
    func skipsExistingByName() throws {
        // 预置一条与默认重名的规则
        var custom = TxtTocRule()
        custom.name = DefaultData.defaultTxtTocRules[0].name
        custom.rule = "自定义"
        custom.enable = true
        try repo.saveTxtTocRule(custom)
        let n = try DefaultData.importTxtTocDefaultRules(into: repo)
        #expect(n == DefaultData.defaultTxtTocRules.count - 1)
        let names = Set(try repo.allTxtTocRules().map { $0.name })
        #expect(names.contains(DefaultData.defaultTxtTocRules[0].name))
        #expect(names.contains(DefaultData.defaultTxtTocRules[1].name))
    }

    @Test("空表导入全部默认词典规则")
    func importAllDictRulesWhenEmpty() throws {
        let n = try DefaultData.importDefaultDictRules(into: repo)
        #expect(n == DefaultData.defaultDictRules.count)
        #expect(try repo.allDictRules().count == DefaultData.defaultDictRules.count)
    }

    @Test("再次导入默认词典幂等（不重复）")
    func importDictRulesIdempotent() throws {
        _ = try DefaultData.importDefaultDictRules(into: repo)
        let second = try DefaultData.importDefaultDictRules(into: repo)
        #expect(second == 0)
        #expect(try repo.allDictRules().count == DefaultData.defaultDictRules.count)
    }
}
