import Foundation

/// 默认数据安装（等价 Android DefaultData）。
/// 首次启动时把内置书源（legado-E defaultData/bookSources.json）写入书源表（表空时）。
public enum DefaultData {

    /// 安装默认书源（书源表为空时）
    public static func installDefaultSources(into repo: BookSourceRepository) throws {
        let existing = try repo.allSources()
        guard existing.isEmpty else { return }
        guard let url = Bundle.module.url(forResource: "defaultBookSources", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = String(data: data, encoding: .utf8) else { return }
        let sources = BookSourceImporter.parse(json)
        for source in sources {
            try repo.saveSource(source)
        }
    }
}
