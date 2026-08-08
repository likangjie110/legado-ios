import Foundation

/// 远程书籍导入（等价 Android RemoteBookActivity）：从 URL 拉取 TXT/EPUB 并导入。
public enum RemoteBookImporter {

    /// 拉取并导入（返回完整本地书数据，由调用方落库）
    public static func fetchAndImport(
        url: String,
        client: HttpClient,
        tocRules: [TxtTocRule] = []
    ) async throws -> ImportedLocalBook {
        let (data, code): (Data, Int)
        do {
            (data, code) = try await client.rawData(url: url)
        } catch {
            throw BookSourceImportError.networkError(error.localizedDescription)
        }
        guard (200..<300).contains(code) else { throw BookSourceImportError.badStatus(code) }
        guard !data.isEmpty else { throw LocalBookError.emptyFile }

        let ext = URL(string: url)?.pathExtension.lowercased() ?? ""
        let safeExt = ["txt", "text", "epub"].contains(ext) ? ext : "txt"
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("remote-\(Int(Date().timeIntervalSince1970)).\(safeExt)")
        try data.write(to: fileURL)
        return try LocalBookImporter.importFile(url: fileURL, tocRules: tocRules)
    }
}
