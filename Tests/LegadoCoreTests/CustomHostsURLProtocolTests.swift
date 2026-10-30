import Foundation
import Testing
@testable import LegadoCore

/// 运行期自定义 Hosts URLProtocol（S5）。只做纯 URLRequest 断言，不真正发网。
@Suite("CustomHostsURLProtocol", .serialized)
struct CustomHostsURLProtocolTests {

    @Test("canInit：命中规则 true / 未命中 false")
    func canInitHitAndMiss() {
        CustomHostsURLProtocol.hosts = CustomHosts("1.2.3.4 example.com")
        #expect(CustomHostsURLProtocol.canInit(with: URLRequest(url: URL(string: "https://example.com/path")!)) == true)
        #expect(CustomHostsURLProtocol.canInit(with: URLRequest(url: URL(string: "https://other.com/path")!)) == false)
    }

    @Test("canonicalRequest：主机改写为 IP + 保留 Host 头与路径/方法")
    func canonicalRewritesHostAndHostHeader() {
        CustomHostsURLProtocol.hosts = CustomHosts("1.2.3.4 example.com")
        var req = URLRequest(url: URL(string: "https://example.com/path?q=1")!)
        req.httpMethod = "POST"
        req.httpBody = Data("body".utf8)
        req.timeoutInterval = 42
        let canonical = CustomHostsURLProtocol.canonicalRequest(for: req)
        #expect(canonical.url?.host == "1.2.3.4")
        #expect(canonical.url?.path == "/path")
        #expect(canonical.value(forHTTPHeaderField: "Host") == "example.com")
        #expect(canonical.httpMethod == "POST")
        #expect(canonical.httpBody == Data("body".utf8))
    }

    @Test("canonicalRequest：未命中时原样返回")
    func canonicalMissUnchanged() {
        CustomHostsURLProtocol.hosts = CustomHosts("1.2.3.4 example.com")
        let req = URLRequest(url: URL(string: "https://other.com/path")!)
        let canonical = CustomHostsURLProtocol.canonicalRequest(for: req)
        #expect(canonical.url?.host == "other.com")
        #expect(canonical.value(forHTTPHeaderField: "Host") == nil)
    }

    @Test("防重入：改写后即便再命中同一映射也不重复拦截")
    func reentrancyGuard() {
        // IP 结果同时是另一条规则的 key，构造「改写后仍命中」以验证 handledKey 生效。
        CustomHostsURLProtocol.hosts = CustomHosts("5.6.7.8 example.com\n9.9.9.9 5.6.7.8")
        let req = URLRequest(url: URL(string: "https://example.com/path")!)
        #expect(CustomHostsURLProtocol.canInit(with: req) == true)
        let canonical = CustomHostsURLProtocol.canonicalRequest(for: req)
        #expect(canonical.url?.host == "5.6.7.8")
        // 未加 handledKey 时改写后 host=5.6.7.8 也命中规则会死循环；此处应返回 false。
        #expect(CustomHostsURLProtocol.canInit(with: canonical) == false)
    }

    @Test("内层 session 使用 TrustAll delegate（自签/主机名不符可直连）")
    func sessionUsesTrustAllDelegate() {
        let s = CustomHostsURLProtocol.makeSession()
        #expect(s.delegate is TrustAllURLSessionDelegate)
    }
}
