import Foundation
import Testing
@testable import LegadoCore

/// 必须同时在 Debug/Release 跑：临时 C 字符数组的生命周期在优化构建中更短。
struct MarkupParsingTests {
    @Test func temporaryHTMLBuffersRemainValidThroughParsing() {
        for index in 0..<30 {
            let analyzer = XPathAnalyzer(doc: "<div><a href='/\(index)'>正文\(index)</a></div>")
            #expect(analyzer.getString("//a") == "正文\(index)")
            #expect(analyzer.getString("//a/@href") == "/\(index)")
        }
    }

    @Test func temporaryXMLBuffersRemainValidThroughWebDAVParsing() throws {
        for index in 0..<30 {
            let xml = "<multistatus><response><href>/\(index)</href></response></multistatus>"
            #expect(try WebDavClient.parseMultiStatus(Data(xml.utf8)) == [WebDavItem(href: "/\(index)", isDirectory: false, size: 0)])
        }
    }
}
