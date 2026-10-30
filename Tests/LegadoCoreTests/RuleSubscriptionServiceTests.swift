import Foundation
import GRDB
import Testing
@testable import LegadoCore

struct RuleSubscriptionServiceTests {
    private static let fixtures: [ImportFailureFixture] = [.bookSource, .rssSource, .replaceRule, .txtTocRule]

    @Test(arguments: fixtures)
    func returnsCommittedCountForEachSubscriptionType(_ fixture: ImportFailureFixture) throws {
        let context = try ImportTestContext()
        let service = RuleSubscriptionService(importService: context.service)

        let result = service.apply(text: fixture.json, type: subscriptionType(fixture))

        #expect(result.applied == 2)
        #expect(result.error == nil)
        #expect(try context.rowCount(fixture.table) == 2)
        #expect(try context.rowCount("ruleSubs") == 0)
    }

    @Test(arguments: fixtures)
    func readOnlyDatabaseDoesNotReportAppliedRules(_ fixture: ImportFailureFixture) throws {
        let context = try ImportTestContext()
        try context.db.dbQueue.inDatabase { try $0.execute(sql: "PRAGMA query_only = ON") }

        let result = RuleSubscriptionService(importService: context.service)
            .apply(text: fixture.json, type: subscriptionType(fixture))

        #expect(result.applied == 0)
        #expect(result.error != nil)
        #expect(try context.rowCount(fixture.table) == 0)
    }

    @Test(arguments: fixtures)
    func triggerFailureRollsBackWholeSubscription(_ fixture: ImportFailureFixture) throws {
        let context = try ImportTestContext()
        try context.rejectSecondWrite(fixture)

        let result = RuleSubscriptionService(importService: context.service)
            .apply(text: fixture.json, type: subscriptionType(fixture))

        #expect(result.applied == 0)
        #expect(result.error?.contains("injected import failure") == true)
        #expect(try context.rowCount(fixture.table) == 0)
    }

    @Test(arguments: ["[]", "{}", "not json"])
    func invalidSubscriptionReturnsError(_ text: String) throws {
        let context = try ImportTestContext()
        let result = RuleSubscriptionService(importService: context.service).apply(text: text, type: 0)

        #expect(result.applied == 0)
        #expect(result.error != nil)
        #expect(try context.rowCount("book_sources") == 0)
    }

    @Test func unsupportedTypeCannotOverwriteTxtRules() throws {
        let context = try ImportTestContext()
        let result = RuleSubscriptionService(importService: context.service)
            .apply(text: ImportFailureFixture.txtTocRule.json, type: 99)

        #expect(result.applied == 0)
        #expect(result.error != nil)
        #expect(try context.rowCount("txtTocRules") == 0)
    }

    @Test func acceptsSingleObjectWithExplicitSubscriptionType() throws {
        let context = try ImportTestContext()
        let result = RuleSubscriptionService(importService: context.service)
            .apply(text: #"{"bookSourceUrl":"https://single","enabled":"1"}"#, type: 0)

        #expect(result.applied == 1)
        #expect(result.error == nil)
        #expect(try context.service.sources.getSource("https://single")?.enabled == true)
    }

    private func subscriptionType(_ fixture: ImportFailureFixture) -> Int64 {
        switch fixture {
        case .bookSource: return 0
        case .rssSource: return 1
        case .replaceRule: return 2
        case .txtTocRule: return 3
        default: preconditionFailure("Not a subscription fixture")
        }
    }
}
