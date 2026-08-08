import Foundation

/// 默认数据安装（等价 Android DefaultData）。
/// 首次启动时把内置书源（legado-E defaultData/bookSources.json）与内置 TXT 目录规则写入对应表（表空时）。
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

    /// 内置 TXT 目录规则（表空时安装，等价 Android「导入默认规则」）
    public static let defaultTxtTocRules: [(name: String, rule: String)] = [
        ("中文数字章节", #"^第\s*[0-9一二三四五六七八九十百千万零〇两]+\s*[章节回卷部集篇].*"#),
        ("方括号章节", #"^[【\[]\s*[0-9一二三四五六七八九十百千万零〇两]+\s*[章节回卷部集篇]\s*[】\]]"#),
        ("英文 Chapter", #"^[Cc][Hh][Aa][Pp][Tt][Ee][Rr]\s+[0-9IVXLCivxl]+.*"#),
        ("英文 Part", #"^[Pp][Aa][Rr][Tt]\s+[0-9IVXLCivxl]+.*"#),
    ]

    /// 安装默认 TXT 目录规则（表空时）
    public static func installDefaultTxtTocRules(into repo: SystemRepository) throws {
        let existing = try repo.allTxtTocRules()
        guard existing.isEmpty else { return }
        for (i, item) in defaultTxtTocRules.enumerated() {
            var rule = TxtTocRule()
            rule.id = Int64(Date().timeIntervalSince1970 * 1000) + Int64(i)
            rule.name = item.name
            rule.rule = item.rule
            rule.enable = true
            rule.serialNumber = Int64(i)
            try repo.saveTxtTocRule(rule)
        }
    }
}

