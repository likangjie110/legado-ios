import Testing
import Foundation
import GRDB
@testable import LegadoCore

struct CacheRepositoryTests {
    let app: AppDatabase
    let repo: CacheRepository

    init() throws {
        app = try AppDatabase.inMemory()
        repo = CacheRepository(db: app.dbQueue)
    }

    @Test func putGetRoundTrip() throws {
        try repo.put("k1", value: "v1", deadline: 0) // 0 = 永不过期
        #expect(try repo.get("k1") == "v1")
        try repo.remove("k1")
        #expect(try repo.get("k1") == nil)
    }

    @Test func expiredEntryReturnsNil() throws {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        try repo.put("expired", value: "x", deadline: now - 1000)
        #expect(try repo.get("expired") == nil, "过期条目应视为不存在")
    }

    @Test func cleanupExpired() throws {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        try repo.put("expired1", value: "x", deadline: now - 1000)
        try repo.put("expired2", value: "x", deadline: now - 500)
        try repo.put("valid", value: "x", deadline: now + 60_000)
        try repo.put("forever", value: "x", deadline: 0)

        let removed = try repo.cleanupExpired()
        #expect(removed == 2, "应只清理 2 条过期条目")
        #expect(try repo.get("expired1") == nil)
        #expect(try repo.get("valid") == "x")
        #expect(try repo.get("forever") == "x")
    }

    @Test func cookieCRUD() throws {
        try repo.saveCookie(url: "https://site.com", cookie: "session=abc")
        #expect(try repo.getCookie(url: "https://site.com") == "session=abc")
        try repo.deleteCookie(url: "https://site.com")
        #expect(try repo.getCookie(url: "https://site.com") == nil)
    }
}
