import Testing
import GRDB
@testable import LegadoCore

struct BookSourceGroupTests {
    let app: AppDatabase
    let repo: BookSourceRepository

    init() throws {
        app = try AppDatabase.inMemory()
        repo = BookSourceRepository(db: app.dbQueue)
    }

    private func makeSource(_ url: String, name: String, group: String?) -> BookSource {
        BookSource(bookSourceUrl: url, bookSourceName: name, bookSourceGroup: group)
    }

    @Test func distinctGroups() throws {
        try repo.saveSource(makeSource("https://a", name: "A", group: "小说"))
        try repo.saveSource(makeSource("https://b", name: "B", group: "小说"))
        try repo.saveSource(makeSource("https://c", name: "C", group: "漫画"))
        try repo.saveSource(makeSource("https://d", name: "D", group: nil))
        #expect(try repo.allSourceGroups() == ["小说", "漫画"])
    }

    @Test func renameGroup() throws {
        try repo.saveSource(makeSource("https://a", name: "A", group: "小说"))
        try repo.saveSource(makeSource("https://b", name: "B", group: "小说"))
        try repo.renameSourceGroup(from: "小说", to: "文学")
        #expect(try repo.getSource("https://a")?.bookSourceGroup == "文学")
        #expect(try repo.allSourceGroups() == ["文学"])
    }

    @Test func renameToEmptyClears() throws {
        try repo.saveSource(makeSource("https://a", name: "A", group: "小说"))
        try repo.renameSourceGroup(from: "小说", to: "")
        #expect(try repo.getSource("https://a")?.bookSourceGroup == nil)
    }

    @Test func removeGroupClears() throws {
        try repo.saveSource(makeSource("https://a", name: "A", group: "小说"))
        try repo.removeSourceGroup("小说")
        #expect(try repo.getSource("https://a")?.bookSourceGroup == nil)
        #expect(try repo.allSourceGroups().isEmpty)
    }

    @Test func setGroupBatch() throws {
        try repo.saveSource(makeSource("https://a", name: "A", group: nil))
        try repo.saveSource(makeSource("https://b", name: "B", group: nil))
        try repo.setGroup("漫画", urls: ["https://a", "https://b"])
        #expect(try repo.getSource("https://a")?.bookSourceGroup == "漫画")
        #expect(try repo.getSource("https://b")?.bookSourceGroup == "漫画")
    }
}
