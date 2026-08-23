import Foundation
import Testing
@testable import LegadoCore

@Suite("CustomHosts")
struct CustomHostsTests {

    @Test("hosts 文件格式 ip domain")
    func hostsFormat() {
        let hosts = CustomHosts("1.2.3.4 example.com\n5.6.7.8 api.example.com")
        #expect(hosts.resolve(url: URL(string: "https://example.com/a")!)?.url.host == "1.2.3.4")
        #expect(hosts.resolve(url: URL(string: "https://api.example.com/a")!)?.hostHeader == "api.example.com")
    }

    @Test("键值格式 domain=ip")
    func keyValue() {
        let hosts = CustomHosts("example.com=1.2.3.4")
        #expect(hosts.resolve(url: URL(string: "http://example.com/x")!)?.url.host == "1.2.3.4")
    }

    @Test("大小写不敏感与路径保留")
    func caseAndPath() {
        let hosts = CustomHosts("1.2.3.4 Example.COM")
        let resolved = hosts.resolve(url: URL(string: "https://example.com/path?q=1")!)
        #expect(resolved?.url.host == "1.2.3.4")
        #expect(resolved?.url.path == "/path")
        #expect(resolved?.hostHeader == "example.com")
    }

    @Test("未命中返回 nil")
    func miss() {
        let hosts = CustomHosts("1.2.3.4 example.com")
        #expect(hosts.resolve(url: URL(string: "https://other.com/a")!) == nil)
    }

    @Test("注释行忽略")
    func commentIgnored() {
        let hosts = CustomHosts("# comment\n1.2.3.4 example.com")
        #expect(hosts.resolve(url: URL(string: "https://example.com/")!) != nil)
    }

    @Test("空文本无映射")
    func empty() {
        #expect(CustomHosts("").resolve(url: URL(string: "https://example.com/")!) == nil)
    }
}
