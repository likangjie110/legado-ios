import Foundation
import Testing
@testable import LegadoCore

@Suite("BookshelfJSON")
struct BookshelfJSONTests {

    private func book(_ url: String, name: String) -> Book {
        var b = Book()
        b.bookUrl = url
        b.name = name
        b.author = "作者"
        b.origin = "https://src.com"
        b.originName = "源"
        return b
    }

    @Test("往返编码解码")
    func roundTrip() throws {
        let books = [book("u1", name: "书1"), book("u2", name: "书2")]
        let data = try BookshelfJSON.encode(books, now: 1_700_000_000_000)
        let decoded = try BookshelfJSON.decode(data)
        #expect(decoded.count == 2)
        #expect(decoded[0].name == "书1")
        #expect(decoded[1].bookUrl == "u2")
    }

    @Test("裸数组兼容")
    func bareArray() throws {
        let books = [book("u1", name: "A")]
        let data = try JSONEncoder().encode(books)
        let decoded = try BookshelfJSON.decode(data)
        #expect(decoded.count == 1)
        #expect(decoded[0].name == "A")
    }

    @Test("空数据报错")
    func emptyData() {
        #expect(throws: BookshelfJSON.JSONError.empty) {
            try BookshelfJSON.decode(Data())
        }
    }

    @Test("merge 覆盖同 URL 保留不同 URL")
    func merge() {
        let existing = [book("u1", name: "旧1"), book("u2", name: "旧2")]
        let imported = [book("u1", name: "新1"), book("u3", name: "新3")]
        let merged = BookshelfJSON.merge(existing: existing, imported: imported)
        #expect(merged.count == 3)
        #expect(merged.first { $0.bookUrl == "u1" }?.name == "新1")
        #expect(merged.first { $0.bookUrl == "u2" }?.name == "旧2")
        #expect(merged.first { $0.bookUrl == "u3" }?.name == "新3")
    }

    @Test("过高版本拒绝")
    func unsupportedVersion() throws {
        let payload = BookshelfJSON.Payload(version: 99, books: [])
        let data = try JSONEncoder().encode(payload)
        #expect(throws: BookshelfJSON.JSONError.unsupportedVersion(99)) {
            try BookshelfJSON.decode(data)
        }
    }
}
