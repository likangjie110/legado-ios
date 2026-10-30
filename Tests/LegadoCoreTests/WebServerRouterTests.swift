import Testing
import Foundation
@testable import LegadoCore

/// Web 服务路由（WebServerRouter）：新增 API 的分发正确性（纯逻辑，不启真实服务器）
struct WebServerRouterApiTests {

    private func router(handlers: (inout WebServerRouter.ApiHandlers) -> Void) -> WebServerRouter {
        var api = WebServerRouter.ApiHandlers()
        handlers(&api)
        return WebServerRouter(api: api)
    }

    @Test func getBookSource() {
        let r = router { api in
            api.getBookSource = { url in ["bookSourceUrl": url, "bookSourceName": "源"] }
        }
        let resp = r.handle(WebRequest(method: "GET", path: "/getBookSource", query: ["url": "https://a"]))
        #expect(resp.status == 200)
        let obj = (try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any])
        #expect(obj?["bookSourceName"] as? String == "源")
    }

    @Test func saveReadConfigParses() {
        let r = router { api in
            api.saveReadConfig = { json in
                (try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]) != nil
            }
        }
        let resp = r.handle(WebRequest(method: "POST", path: "/saveReadConfig",
                                       body: Data(#"{"fontSize":18}"#.utf8)))
        #expect(resp.status == 200)
        let obj = (try? JSONSerialization.jsonObject(with: resp.body) as? [String: Any])
        #expect(obj?["success"] as? Bool == true)
    }

    @Test func deleteBookSourcesParsesArray() {
        var received: [String] = []
        let r = router { api in
            api.deleteBookSources = { urls in
                received = urls
                return true
            }
        }
        let resp = r.handle(WebRequest(method: "POST", path: "/deleteBookSources",
                                       body: Data(#"["https://a","https://b"]"#.utf8)))
        #expect(received == ["https://a", "https://b"])
        #expect(resp.status == 200)
    }

    @Test func deleteReplaceRuleParsesDict() {
        var received: [String: String] = [:]
        let r = router { api in
            api.deleteReplaceRule = { dict in
                received = dict
                return true
            }
        }
        _ = r.handle(WebRequest(method: "POST", path: "/deleteReplaceRule",
                                body: Data(#"{"id":123}"#.utf8)))
        #expect(received["id"] == "123")
    }

    @Test func testReplaceRuleReturnsText() {
        let r = router { api in
            api.testReplaceRule = { dict in
                ContentProcessor.apply(dict["text"] ?? "", rules: [
                    {
                        var rule = ReplaceRule()
                        rule.pattern = dict["pattern"] ?? ""
                        rule.replacement = dict["replacement"] ?? ""
                        rule.isRegex = (dict["isRegex"] ?? "true") != "false"
                        return rule
                    }()
                ], isTitle: false)
            }
        }
        let body = #"{"text":"abc123def","pattern":"\\d+","replacement":"N","isRegex":"true"}"#
        let resp = r.handle(WebRequest(method: "POST", path: "/testReplaceRule", body: Data(body.utf8)))
        #expect(String(data: resp.body, encoding: .utf8) == "abcNdef")
    }

    @Test func refreshTocAndAddLocalBookRoutes() {
        var tocCalled = false
        var addCalled = false
        let r = router { api in
            api.refreshToc = { url in
                tocCalled = true
                return url == "https://a/book"
            }
            api.addLocalBook = { url in
                addCalled = true
                return url.hasPrefix("http")
            }
        }
        let tocResp = r.handle(WebRequest(method: "GET", path: "/refreshToc", query: ["bookUrl": "https://a/book"]))
        #expect(tocCalled)
        let obj = (try? JSONSerialization.jsonObject(with: tocResp.body) as? [String: Any])
        #expect(obj?["success"] as? Bool == true)

        let addResp = r.handle(WebRequest(method: "POST", path: "/addLocalBook",
                                          body: Data("https://x/book.txt".utf8)))
        #expect(addCalled)
        #expect(addResp.status == 200)
    }

    @Test func rssAndReplaceRulesGets() {
        let r = router { api in
            api.getRssSources = { [["sourceUrl": "https://r"]] }
            api.getReplaceRules = { [["id": 1]] }
        }
        let rssResp = r.handle(WebRequest(method: "GET", path: "/getRssSources"))
        #expect(rssResp.status == 200)
        let arr = (try? JSONSerialization.jsonObject(with: rssResp.body) as? [[String: Any]])
        #expect(arr?.count == 1)

        let ruleResp = r.handle(WebRequest(method: "GET", path: "/getReplaceRules"))
        #expect(ruleResp.status == 200)
    }

    @Test func coverAndImageProxy() {
        var called = false
        let r = router { api in
            api.imageProxy = { url in
                called = true
                return Data("mock-image".utf8)
            }
        }
        let resp = r.handle(WebRequest(method: "GET", path: "/cover",
                                       query: ["url": "https://img.example.com/c.jpg"]))
        #expect(called)
        #expect(resp.status == 200)
        #expect(String(data: resp.body, encoding: .utf8) == "mock-image")
        #expect(resp.headers["Content-Type"] == "image/jpeg")

        // 无 URL / 返回 nil → 404
        let missing = r.handle(WebRequest(method: "GET", path: "/image"))
        #expect(missing.status == 404)
    }
}
