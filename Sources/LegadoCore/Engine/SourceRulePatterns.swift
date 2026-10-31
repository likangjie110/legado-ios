import Foundation

enum SourceRulePatterns {
    static let javascript = compile(
        "<js>([\\w\\W]*?)</js>|@js:([\\w\\W]*)",
        options: [.caseInsensitive]
    )
    static let webJavaScript = compile(
        "@webjs:([\\w\\W]{5,})",
        options: [.caseInsensitive]
    )
    static let putDirective = compile(
        "@put:(\\{[^}]+?\\})",
        options: [.caseInsensitive]
    )
    static let captureReference = compile("\\$\\d{1,2}")
    static let templateReference = compile(
        "@get:\\{[^}]+?\\}|\\{\\{[\\w\\W]*?\\}\\}",
        options: [.caseInsensitive]
    )
    static let pageSelection = compile("<(.*?)>")
    static let urlOptions = compile("\\s*,\\s*(?=\\{)")

    static func matches(_ expression: NSRegularExpression?, in value: String) -> [NSTextCheckingResult] {
        guard let expression else { return [] }
        let ns = value as NSString
        return expression.matches(in: value, range: NSRange(location: 0, length: ns.length))
    }

    static func firstMatch(_ expression: NSRegularExpression?, in value: String) -> NSTextCheckingResult? {
        guard let expression else { return nil }
        let ns = value as NSString
        return expression.firstMatch(in: value, range: NSRange(location: 0, length: ns.length))
    }

    private static func compile(
        _ pattern: String,
        options: NSRegularExpression.Options = []
    ) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: options)
    }
}
