import Foundation

extension Book: Identifiable {
    public var id: String { bookUrl }
}

extension Book {
    /// 该书是否启用替换净化（等价 Android `book.getUseReplaceRule()`，默认 true）。
    /// 持久化于 `readConfig` JSON：`{"useReplaceRule": false}`。
    public var useReplaceRule: Bool {
        guard let data = readConfig?.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let v = json["useReplaceRule"] as? Bool else { return true }
        return v
    }

    /// 设置该书替换净化开关（写入 `readConfig` JSON，保留其它键）。
    public mutating func setUseReplaceRule(_ on: Bool) {
        var json: [String: Any] = [:]
        if let data = readConfig?.data(using: .utf8),
           let existing = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            json = existing
        }
        json["useReplaceRule"] = on
        if let data = try? JSONSerialization.data(withJSONObject: json),
           let s = String(data: data, encoding: .utf8) {
            readConfig = s
        }
    }
}
