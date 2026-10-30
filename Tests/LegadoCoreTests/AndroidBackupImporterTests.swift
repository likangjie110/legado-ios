import Testing
import Foundation
import ZIPFoundation
@testable import LegadoCore

/// Android 备份导入（P1）：先解析校验，再单事务提交；任一失败整体回滚。
struct AndroidBackupImportTransactionTests {
    @Test(arguments: ["null", "42", "{\"bookSourceName\":\"missing-url\"}", "{\"bookSourceUrl\":\"\",\"bookSourceName\":\"empty-url\"}"])
    func invalidSourceMemberAbortsEntireRestore(_ member: String) throws {
        let app = try AppDatabase.inMemory()
        let sources = "[{\"bookSourceUrl\":\"https://valid.example\",\"bookSourceName\":\"valid\"},\(member)]"
        let zip = try makeZip([
            "bookshelf.json": try bookJSON([Book(bookUrl: "https://a/1", name: "书一")]),
            "bookSource.json": Data(sources.utf8),
        ])
        #expect(throws: AndroidBackupImporter.BackupError.invalidFile("bookSource.json")) {
            _ = try AndroidBackupImporter.importZip(data: zip, password: "", database: app)
        }
        #expect(try BookRepository(db: app.dbQueue).allBooks().isEmpty)
        #expect(try BookSourceRepository(db: app.dbQueue).allSources().isEmpty)
    }
    private func makeZip(_ entries: [String: Data]) throws -> Data {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("backup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("backup.zip")
        let archive = try Archive(url: url, accessMode: .create)
        for (name, data) in entries {
            try archive.addEntry(
                with: name, type: .file, uncompressedSize: Int64(data.count),
                provider: { position, size in
                    let start = Int(position)
                    return data.subdata(in: start..<min(start + size, data.count))
                }
            )
        }
        return try Data(contentsOf: url)
    }

    private func bookJSON(_ books: [Book]) throws -> Data {
        try JSONEncoder().encode(books)
    }

    @Test func importsAllFilesAndReportsCounts() throws {
        let app = try AppDatabase.inMemory()
        let books = [
            Book(bookUrl: "https://a/1", name: "书一"),
            Book(bookUrl: "https://a/2", name: "书二"),
        ]
        let source = BookSource(bookSourceUrl: "https://s/1", bookSourceName: "源一")
        let sourceJSON = try JSONEncoder().encode([source])
        let zip = try makeZip([
            "bookshelf.json": try bookJSON(books),
            "bookSource.json": sourceJSON,
        ])

        let result = try AndroidBackupImporter.importZip(data: zip, password: "", database: app)

        #expect(result.books == 2)
        #expect(result.bookSources == 1)
        #expect(try BookRepository(db: app.dbQueue).allBooks().count == 2)
        #expect(try BookSourceRepository(db: app.dbQueue).allSources().count == 1)
    }

    @Test func invalidFileAbortsWithoutPartialWrites() throws {
        let app = try AppDatabase.inMemory()
        let zip = try makeZip([
            "bookshelf.json": try bookJSON([Book(bookUrl: "https://a/1", name: "书一")]),
            "bookSource.json": Data("这不是 JSON".utf8),
        ])

        #expect(throws: AndroidBackupImporter.BackupError.self) {
            _ = try AndroidBackupImporter.importZip(data: zip, password: "", database: app)
        }
        // 全有或全无：合法文件也不得写入
        #expect(try BookRepository(db: app.dbQueue).allBooks().isEmpty)
        #expect(try BookSourceRepository(db: app.dbQueue).allSources().isEmpty)
    }

    @Test func invalidZipThrows() {
        let app = try? AppDatabase.inMemory()
        guard let app else { return }
        #expect(throws: AndroidBackupImporter.BackupError.self) {
            _ = try AndroidBackupImporter.importZip(data: Data("nope".utf8), password: "", database: app)
        }
    }

    @Test func unknownFilesAreIgnored() throws {
        let app = try AppDatabase.inMemory()
        let zip = try makeZip([
            "notes.txt": Data("ignored".utf8),
            "bookshelf.json": try bookJSON([Book(bookUrl: "https://a/1", name: "书一")]),
        ])

        let result = try AndroidBackupImporter.importZip(data: zip, password: "", database: app)
        #expect(result.books == 1)
    }
}
