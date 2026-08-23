import Foundation
import JavaScriptCore

/// 书籍导出文件名（移植 Android `Book.getExportFileName`）。
/// js（配置项 `bookExportFileName`）为空 → 默认 `.name`（书名）作文件名：对书名的文件系统非法字符
/// `[/\:*?"<>|]` 全部替换为 `-`，空书名兜底 `未命名`；
/// 否则用 JS 引擎求值（bindings：name/author/epubIndex）得文件名字符串，再 `+ "." + suffix`；
/// 求值出错（`ctx.exception`）、结果为 `undefined`/`null`/空，或结果含文件系统非法字符时回退默认。
/// 仅用 bindings 求值，不需要 `java`/`source` 桥。
public enum ExportFileName {

    /// 生成导出文件名。
    /// - Parameters:
    ///   - js: 用户配置的文件名 JS 表达式（bookExportFileName）；nil 或空白表示用默认（书名）。
    ///   - name: 书名
    ///   - author: 作者（仅作为 JS binding 传入，默认文件名不含作者）
    ///   - epubIndex: 预留的章节/EPUB 分卷下标（当前恒为 0，未接线）
    ///   - suffix: 扩展名（如 "txt"/"epub"）；传空串时只返回 base，用于组合带额外后缀的文件名。
    public static func apply(js: String?, name: String, author: String, epubIndex: Int = 0, suffix: String) -> String {
        let safeName = name.replacingOccurrences(of: "[\\\\/:*?\"<>|]", with: "-", options: .regularExpression)
        let base = safeName.isEmpty ? "未命名" : safeName
        let dot = suffix.isEmpty ? "" : "."
        let js = js ?? ""
        guard !js.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let ctx = JSContext() else { return base + dot + suffix }
        ctx.setObject(name as NSString, forKeyedSubscript: "name" as NSString)
        ctx.setObject(author as NSString, forKeyedSubscript: "author" as NSString)
        ctx.setObject(epubIndex as NSNumber, forKeyedSubscript: "epubIndex" as NSString)
        let result = ctx.evaluateScript(js)
        // 求值抛错（如 throw new Error()）→ 回退默认
        if ctx.exception != nil { return base + dot + suffix }
        let evaluated = result?.toString()?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let e = evaluated,
           !e.isEmpty,
           e.lowercased() != "undefined",
           e.lowercased() != "null",
           e.range(of: "[\\\\/:*?\"<>|]", options: .regularExpression) == nil {
            return e + dot + suffix
        }
        return base + dot + suffix
    }
}
