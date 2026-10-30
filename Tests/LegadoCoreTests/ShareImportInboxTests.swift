import Testing
import Foundation
@testable import LegadoCore

/// Share 导入收件箱（P1）：独立任务文件、成功后删除、失败保留重试。
struct ShareImportInboxTests {
    private func makeContainer() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("share-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func enqueueCreatesDistinctTaskFiles() throws {
        let container = try makeContainer()
        defer { try? FileManager.default.removeItem(at: container) }

        let a = try ShareImportInbox.enqueue(text: "内容A", in: container)
        let b = try ShareImportInbox.enqueue(text: "内容B", in: container)

        #expect(a != b)
        #expect(FileManager.default.fileExists(atPath: a.path))
        #expect(FileManager.default.fileExists(atPath: b.path))
        let items = ShareImportInbox.pendingItems(in: container)
        #expect(Set(items.map(\.text)) == ["内容A", "内容B"])
    }

    @Test func pendingItemsIncludesLegacySingleFileChannel() throws {
        let container = try makeContainer()
        defer { try? FileManager.default.removeItem(at: container) }
        let legacy = container.appendingPathComponent(ShareImportInbox.legacyFileName)
        try Data("旧通道内容".utf8).write(to: legacy)

        let items = ShareImportInbox.pendingItems(in: container)
        #expect(items.map(\.text) == ["旧通道内容"])
        #expect(items.first?.url.lastPathComponent == ShareImportInbox.legacyFileName)
    }

    @Test func removeDeletesOnlyImportedItem() throws {
        let container = try makeContainer()
        defer { try? FileManager.default.removeItem(at: container) }
        let a = try ShareImportInbox.enqueue(text: "A", in: container)
        _ = try ShareImportInbox.enqueue(text: "B", in: container)
        let first = try #require(ShareImportInbox.pendingItems(in: container).first(where: { $0.url == a }))

        try ShareImportInbox.remove(first)

        #expect(!FileManager.default.fileExists(atPath: a.path))
        #expect(ShareImportInbox.pendingItems(in: container).map(\.text) == ["B"])
    }

    @Test func emptyFilesAreIgnored() throws {
        let container = try makeContainer()
        defer { try? FileManager.default.removeItem(at: container) }
        let dir = container.appendingPathComponent(ShareImportInbox.directoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("  \n".utf8).write(to: dir.appendingPathComponent("share-empty.txt"))

        #expect(ShareImportInbox.pendingItems(in: container).isEmpty)
    }

    @Test func pendingItemsAreOrderedByName() throws {
        let container = try makeContainer()
        defer { try? FileManager.default.removeItem(at: container) }
        let early = Date(timeIntervalSince1970: 1_000)
        let late = Date(timeIntervalSince1970: 2_000)
        _ = try ShareImportInbox.enqueue(text: "后", in: container, now: late)
        _ = try ShareImportInbox.enqueue(text: "先", in: container, now: early)

        #expect(ShareImportInbox.pendingItems(in: container).map(\.text) == ["先", "后"])
    }

    @Test func enqueueThrowsWhenContainerIsUnavailable() {
        #expect(throws: (any Error).self) {
            try ShareImportInbox.enqueue(text: "不能丢失的内容", in: nil)
        }
    }

    @Test func enqueueThrowsWhenInboxCannotBeCreated() throws {
        let container = try makeContainer()
        defer { try? FileManager.default.removeItem(at: container) }
        let inbox = container.appendingPathComponent(ShareImportInbox.directoryName)
        try Data("blocking file".utf8).write(to: inbox)

        #expect(throws: (any Error).self) {
            try ShareImportInbox.enqueue(text: "不能丢失的内容", in: container)
        }
        #expect(try String(contentsOf: inbox, encoding: .utf8) == "blocking file")
    }
}
