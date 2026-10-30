import Foundation

/// 轻量 JSONPath 实现（Jayway jsonpath 兼容子集，覆盖书源常见用法）。
///
/// 支持语法：
/// - `$` 根、`.field` / `['field']` 子节点
/// - `[n]` / `[-n]` 数组索引（负索引从末尾）
/// - `[*]` 通配、`..field` 递归下降
/// - `[?(@.x == 'y')]` 过滤（支持 `==`/`!=`/`=~`/`>`/`<`/`>=`/`<=`、`&&`/`||`、存在性判断）
public enum JsonPathError: Error, Equatable {
    case invalidPath(String)
    case notFound(String)
}

public enum JsonPath {

    // MARK: - 解析

    /// 把 JSON 字符串解析为 Swift 值树（String/[String: Any]/[Any]/数值/Bool）
    public static func parse(_ json: String) -> Any? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    /// 按路径读取
    public static func read(_ root: Any, path: String) throws -> Any {
        let tokens = try tokenize(path)
        var current: Any = root
        for token in tokens {
            switch token {
            case .root:
                continue
            case .child(let key):
                current = try child(current, key: key)
            case .index(let i):
                current = try index(current, i)
            case .wildcard:
                current = try wildcard(current)
            case .recursive(let key):
                current = try recursive(current, key: key)
            case .filter(let expr):
                current = try filter(current, expr: expr)
            }
        }
        return current
    }

    // MARK: - Token

    private enum Token {
        case root
        case child(String)
        case index(Int)
        case wildcard
        case recursive(String)
        case filter(String)
    }

    private static func tokenize(_ path: String) throws -> [Token] {
        guard path.hasPrefix("$") else { throw JsonPathError.invalidPath(path) }
        let chars = Array(path)
        var i = 1
        var tokens: [Token] = [.root]
        while i < chars.count {
            switch chars[i] {
            case ".":
                i += 1
                if i < chars.count && chars[i] == "." { // 递归下降 ..
                    i += 1
                    let key = readKey(chars, &i)
                    tokens.append(.recursive(key))
                } else {
                    let key = readKey(chars, &i)
                    tokens.append(.child(key))
                }
            case "[":
                i += 1
                if i < chars.count && chars[i] == "'" { // ['key']
                    i += 1
                    var key = ""
                    while i < chars.count && chars[i] != "'" {
                        key.append(chars[i]); i += 1
                    }
                    i += 1 // 跳过 '
                    if i < chars.count && chars[i] == "]" { i += 1 }
                    tokens.append(.child(key))
                } else if i < chars.count && chars[i] == "*" { // [*]
                    i += 1
                    if i < chars.count && chars[i] == "]" { i += 1 }
                    tokens.append(.wildcard)
                } else if i < chars.count && chars[i] == "?" { // [?(...)]
                    // 收集括号表达式，直到匹配的最外层 ')' 结束
                    var depth = 0
                    var expr = ""
                    var inQuote: Character? = nil
                    i += 1 // 跳过 ?
                    while i < chars.count {
                        let c = chars[i]
                        if let q = inQuote {
                            expr.append(c)
                            if c == q { inQuote = nil }
                        } else if c == "'" || c == "\"" {
                            inQuote = c
                            expr.append(c)
                        } else if c == "(" {
                            depth += 1
                            expr.append(c)
                        } else if c == ")" {
                            depth -= 1
                            expr.append(c)
                            if depth == 0 {
                                i += 1
                                break // 表达式结束
                            }
                        } else {
                            expr.append(c)
                        }
                        i += 1
                    }
                    if i < chars.count && chars[i] == "]" { i += 1 }
                    // 去掉最外层括号
                    if expr.hasPrefix("(") && expr.hasSuffix(")") {
                        expr = String(expr.dropFirst().dropLast())
                    }
                    tokens.append(.filter(expr))
                } else { // [n] / [-n]
                    var numStr = ""
                    while i < chars.count && chars[i] != "]" {
                        numStr.append(chars[i]); i += 1
                    }
                    if i < chars.count && chars[i] == "]" { i += 1 }
                    guard let n = Int(numStr.trimmingCharacters(in: .whitespaces)) else {
                        throw JsonPathError.invalidPath(path)
                    }
                    tokens.append(.index(n))
                }
            default:
                throw JsonPathError.invalidPath(path)
            }
        }
        return tokens
    }

    private static func readKey(_ chars: [Character], _ i: inout Int) -> String {
        var key = ""
        while i < chars.count && chars[i] != "." && chars[i] != "[" {
            key.append(chars[i]); i += 1
        }
        return key
    }

    // MARK: - 求值

    private static func child(_ current: Any, key: String) throws -> Any {
        if let dict = current as? [String: Any] {
            if let v = dict[key] { return v }
            throw JsonPathError.notFound(key)
        }
        if let arr = current as? [Any] {
            // 隐式映射：对数组每个元素取子节点（支持 $.list[*].title）
            var results: [Any] = []
            for item in arr {
                if let d = item as? [String: Any], let v = d[key] {
                    results.append(v)
                }
            }
            if results.isEmpty { throw JsonPathError.notFound(key) }
            return results
        }
        throw JsonPathError.notFound(key)
    }

    private static func index(_ current: Any, _ i: Int) throws -> Any {
        if let arr = current as? [Any] {
            let idx = i < 0 ? arr.count + i : i
            guard idx >= 0 && idx < arr.count else { throw JsonPathError.notFound("\(i)") }
            return arr[idx]
        }
        throw JsonPathError.notFound("\(i)")
    }

    private static func wildcard(_ current: Any) throws -> Any {
        if let arr = current as? [Any] { return arr }
        if let dict = current as? [String: Any] { return Array(dict.values) }
        throw JsonPathError.notFound("*")
    }

    private static func recursive(_ current: Any, key: String) throws -> Any {
        var results: [Any] = []
        func walk(_ node: Any) {
            if let dict = node as? [String: Any] {
                if let v = dict[key] { results.append(v) }
                for (_, v) in dict { walk(v) }
            } else if let arr = node as? [Any] {
                for v in arr { walk(v) }
            }
        }
        walk(current)
        if results.isEmpty { throw JsonPathError.notFound("..\(key)") }
        return results
    }

    private static func filter(_ current: Any, expr: String) throws -> Any {
        // 对数组元素逐项过滤；对象按值数组处理
        let items: [Any]
        if let arr = current as? [Any] { items = arr }
        else if let dict = current as? [String: Any] { items = Array(dict.values) }
        else { throw JsonPathError.notFound(expr) }

        let filtered = try items.filter { item -> Bool in
            try evalFilter(expr, bind: item)
        }
        return filtered
    }

    // MARK: - 过滤表达式

    /// 过滤表达式求值：支持 `&&`/`||` 连接、括号分组、比较运算符
    static func evalFilter(_ expr: String, bind: Any) throws -> Bool {
        let expr = expr.trimmingCharacters(in: .whitespaces)
        // 按顶层 && 切分（忽略引号内）
        let andParts = splitTopLevel(expr, op: "&&")
        for part in andParts {
            let orParts = splitTopLevel(part, op: "||")
            var anyTrue = false
            for orPart in orParts {
                if try evalComparison(orPart, bind: bind) { anyTrue = true; break }
            }
            if !anyTrue { return false }
        }
        return true
    }

    private static func splitTopLevel(_ expr: String, op: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var depth = 0
        var inQuote: Character? = nil
        let chars = Array(expr)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if let q = inQuote {
                current.append(c)
                if c == q { inQuote = nil }
            } else {
                if c == "'" || c == "\"" { inQuote = c }
                else if c == "(" { depth += 1 }
                else if c == ")" { depth -= 1 }
                if depth == 0 && i + op.count <= chars.count && String(chars[i..<(i + op.count)]) == op {
                    parts.append(current)
                    current = ""
                    i += op.count
                    continue
                }
                current.append(c)
            }
            i += 1
        }
        if !current.isEmpty { parts.append(current) }
        return parts
    }

    private static func evalComparison(_ expr: String, bind: Any) throws -> Bool {
        let expr = expr.trimmingCharacters(in: .whitespaces)
        // 存在性判断：裸路径 @.x
        if !containsOperator(expr) {
            return try resolveOperand(expr, bind: bind) != nil
        }
        // 找顶层比较运算符
        for op in ["==", "!=", "=~", ">=", "<=", ">", "<"] {
            if let idx = findTopLevelOperator(expr, op) {
                let left = expr[expr.index(expr.startIndex, offsetBy: 0)..<expr.index(expr.startIndex, offsetBy: idx)]
                let rightStart = expr.index(expr.startIndex, offsetBy: idx + op.count)
                let right = expr[rightStart...]
                let lv = try resolveOperand(String(left), bind: bind)
                let rv = try resolveOperand(String(right), bind: bind)
                return try compare(lv, rv, op: op)
            }
        }
        return false
    }

    private static func containsOperator(_ expr: String) -> Bool {
        for op in ["==", "!=", "=~", ">=", "<=", ">", "<"] {
            if findTopLevelOperator(expr, op) != nil { return true }
        }
        return false
    }

    private static func findTopLevelOperator(_ expr: String, _ op: String) -> Int? {
        let chars = Array(expr)
        var depth = 0
        var inQuote: Character? = nil
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if let q = inQuote {
                if c == q { inQuote = nil }
            } else {
                if c == "'" || c == "\"" { inQuote = c }
                else if c == "(" { depth += 1 }
                else if c == ")" { depth -= 1 }
                else if depth == 0 && i + op.count <= chars.count && String(chars[i..<(i + op.count)]) == op {
                    return i
                }
            }
            i += 1
        }
        return nil
    }

    /// 解析操作数：`@.x`/`@['x']` 取绑定值；`'str'` 字符串；数字；`/regex/`；true/false
    private static func resolveOperand(_ raw: String, bind: Any) throws -> Any? {
        let raw = raw.trimmingCharacters(in: .whitespaces)
        if raw.isEmpty { return nil }
        if raw.hasPrefix("@") {
            // 对 bind 求路径（去掉 @ 前缀）
            var path = raw
            path.removeFirst()
            if path.hasPrefix(".") || path.hasPrefix("[") {
                do {
                    return try JsonPath.read(bind, path: "$" + path)
                } catch {
                    return nil
                }
            }
            return bind
        }
        if raw.hasPrefix("'") && raw.hasSuffix("'") && raw.count >= 2 {
            return String(raw.dropFirst().dropLast())
        }
        if raw.hasPrefix("\"") && raw.hasSuffix("\"") && raw.count >= 2 {
            return String(raw.dropFirst().dropLast())
        }
        if raw.hasPrefix("/") && raw.hasSuffix("/") && raw.count >= 2 {
            return String(raw.dropFirst().dropLast()) // 正则模式（=~ 时按正则处理）
        }
        if raw == "true" { return true }
        if raw == "false" { return false }
        if raw == "null" { return NSNull() }
        if let n = Double(raw) { return n }
        return raw
    }

    private static func compare(_ lv: Any?, _ rv: Any?, op: String) throws -> Bool {
        switch op {
        case "==":
            if let l = lv, let r = rv { return eq(l, r) }
            return lv == nil && rv == nil
        case "!=":
            if let l = lv, let r = rv { return !eq(l, r) }
            return (lv == nil) != (rv == nil)
        case "=~":
            guard let l = lv as? String, let pattern = rv as? String,
                  let regex = try? NSRegularExpression(pattern: pattern) else { return false }
            let ns = l as NSString
            return regex.firstMatch(in: l, range: NSRange(location: 0, length: ns.length)) != nil
        case ">", "<", ">=", "<=":
            guard let l = lv as? Double, let r = rv as? Double else {
                // 尝试字符串转数字
                guard let ld = Double("\(lv ?? "")"), let rd = Double("\(rv ?? "")") else { return false }
                return compareNum(ld, rd, op: op)
            }
            return compareNum(l, r, op: op)
        default:
            return false
        }
    }

    private static func compareNum(_ l: Double, _ r: Double, op: String) -> Bool {
        switch op {
        case ">": return l > r
        case "<": return l < r
        case ">=": return l >= r
        case "<=": return l <= r
        default: return false
        }
    }

    private static func eq(_ l: Any, _ r: Any) -> Bool {
        if let ln = l as? NSNumber, let rn = r as? NSNumber {
            return ln.doubleValue == rn.doubleValue
        }
        return "\(l)" == "\(r)"
    }
}
