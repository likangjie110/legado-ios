import Testing
import Foundation
@testable import LegadoCore

/// 导出文件名 JS 求值（ExportFileName）
struct ExportFileNameTests {

    let name = "测试书"
    let author = "作者"

    /// js 为 nil → 默认 = 书名 `.suffix`（不含作者）
    @Test func nilJSUsesDefault() {
        #expect(ExportFileName.apply(js: nil, name: name, author: author, suffix: "txt")
                == "测试书.txt")
    }

    /// js 为空白串 → 默认 = 书名 `.suffix`
    @Test func emptyJSUsesDefault() {
        #expect(ExportFileName.apply(js: "   ", name: name, author: author, suffix: "txt")
                == "测试书.txt")
    }

    /// js 求值拼接（bindings name/author）→ `"测试书_作者.suffix"`
    @Test func evalConcatenation() {
        #expect(ExportFileName.apply(js: "name + \"_\" + author", name: name, author: author, suffix: "txt")
                == "测试书_作者.txt")
    }

    /// js 抛错 → 回退默认（书名.suffix）
    @Test func jsThrowFallsBackDefault() {
        #expect(ExportFileName.apply(js: "throw new Error()", name: name, author: author, suffix: "txt")
                == "测试书.txt")
    }

    /// js 结果含非法文件名字符 `/` → 回退默认（书名.suffix）
    @Test func jsIllegalSlashFallsBackDefault() {
        #expect(ExportFileName.apply(js: "name + \"/\" + author", name: name, author: author, suffix: "txt")
                == "测试书.txt")
    }

    /// epubIndex 绑定可求值
    @Test func evalEpubIndexBinding() {
        #expect(ExportFileName.apply(js: "epubIndex + 1", name: name, author: author, epubIndex: 0, suffix: "txt")
                == "1.txt")
    }

    /// 默认（js 为空）时扩展名跟随 suffix
    @Test func epubSuffix() {
        #expect(ExportFileName.apply(js: nil, name: name, author: author, suffix: "epub")
                == "测试书.epub")
    }

    /// 书名的 `/` 在默认名中替换为 `-`
    @Test func slashInNameReplaced() {
        #expect(ExportFileName.apply(js: nil, name: "a/b", author: "作者", suffix: "txt")
                == "a-b.txt")
    }

    /// 空书名 → 兜底 `未命名.suffix`
    @Test func emptyNameFallsBackUnnamed() {
        #expect(ExportFileName.apply(js: nil, name: "", author: author, suffix: "txt")
                == "未命名.txt")
    }

    /// suffix 为空 → 仅返回 base（不含扩展名）
    @Test func emptySuffixReturnsBase() {
        #expect(ExportFileName.apply(js: nil, name: name, author: author, suffix: "")
                == "测试书")
    }

    /// js 求值为空串 → 回退默认（书名.suffix）
    @Test func jsEmptyStringFallsBackDefault() {
        #expect(ExportFileName.apply(js: "''", name: name, author: author, suffix: "txt")
                == "测试书.txt")
    }

    /// js 求值为纯空白 → 回退默认
    @Test func jsWhitespaceOnlyFallsBackDefault() {
        #expect(ExportFileName.apply(js: "'   '", name: name, author: author, suffix: "txt")
                == "测试书.txt")
    }

    /// js 求值为 undefined/null → 回退默认（而非产出 undefined.txt）
    @Test func jsUndefinedOrNullFallsBackDefault() {
        #expect(ExportFileName.apply(js: "undefined", name: name, author: author, suffix: "txt")
                == "测试书.txt")
        #expect(ExportFileName.apply(js: "null", name: name, author: author, suffix: "txt")
                == "测试书.txt")
    }

    /// 书名含其它非法字符 `:` → 替换为 `-`
    @Test func colonInNameReplaced() {
        #expect(ExportFileName.apply(js: nil, name: "a:b", author: author, suffix: "txt")
                == "a-b.txt")
    }

    /// js 结果含非法文件名字符 `*` → 回退默认（书名.suffix）
    @Test func jsIllegalStarFallsBackDefault() {
        #expect(ExportFileName.apply(js: "name + \"*\" + author", name: name, author: author, suffix: "txt")
                == "测试书.txt")
    }
}
