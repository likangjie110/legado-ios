import Foundation

/// Share 收件箱消费服务；由调用方在后台任务调用，不依赖 App/SwiftUI。
public struct ShareInboxConsumer {
    public struct Failure: Equatable {
        public let url: URL
        public let message: String
    }

    public struct Report: Equatable {
        /// 本次实际提交的内容条数（文件删除失败仍可能大于 0）。
        public fileprivate(set) var imported = 0
        /// 已完成清理的任务数。
        public fileprivate(set) var processed = 0
        public fileprivate(set) var failures: [Failure] = []
        public fileprivate(set) var isBusy = false

        public var isEmpty: Bool { imported == 0 && processed == 0 && failures.isEmpty }
    }

    private let importService: ImportService
    private let removeItem: (ShareImportInbox.Item) throws -> Void
    private static let flightLock = NSLock()
    private static var inFlight: Set<String> = []

    public init(importService: ImportService,
                removeItem: @escaping (ShareImportInbox.Item) throws -> Void = ShareImportInbox.remove) {
        self.importService = importService
        self.removeItem = removeItem
    }

    public func consume(in containerURL: URL) -> Report {
        var report = Report()
        let identity = containerURL.standardizedFileURL.resolvingSymlinksInPath().path
        guard Self.begin(identity) else {
            report.isBusy = true
            return report
        }
        defer { Self.end(identity) }

        let urls: [URL]
        do {
            try ShareImportInbox.claimLegacyFile(in: containerURL)
            urls = try ShareImportInbox.pendingURLs(in: containerURL)
        } catch {
            report.failures.append(Failure(url: containerURL, message: error.localizedDescription))
            return report
        }
        for url in urls {
            do {
                let item = try ShareImportInbox.readItem(at: url)
                let result = importService.importShareItem(item)
                if let error = result.error {
                    report.failures.append(Failure(url: url, message: error))
                    continue
                }
                report.imported += result.count
                try removeItem(item)
                report.processed += 1
                // 文件已删除，即使收据清理失败也不能将已完成任务重新排入待处理列表。
                try? importService.removeShareReceipt(for: item, kind: result.kind)
            } catch {
                report.failures.append(Failure(url: url, message: error.localizedDescription))
            }
        }
        return report
    }

    private static func begin(_ identity: String) -> Bool {
        flightLock.lock()
        defer { flightLock.unlock() }
        return inFlight.insert(identity).inserted
    }

    private static func end(_ identity: String) {
        flightLock.lock()
        defer { flightLock.unlock() }
        inFlight.remove(identity)
    }

}
