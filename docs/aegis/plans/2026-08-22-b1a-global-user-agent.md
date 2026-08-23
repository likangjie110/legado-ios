# B1 设置中心其他项 · 子计划 S1：全局 User-Agent

## Goal

为所有书源/详情/正文请求注入一个可配置的全局 User-Agent。这是 Batch B 的 B1（设置中心其他项）拆分后的**首个可执行切片**；B1 其余项（自动刷新书架 / 预下载章数 / 语言 / Hosts）各自单独子计划。

- **本切片**：`http_user_agent`（UserDefaults）→ 注入到 `HttpClient` 所有请求；`ConfigSettingsView` 加输入框；Core 单测 + Config UI 回归。

## Architecture / Tech Stack

- Core：`Sources/LegadoCore/Http/HttpClient.swift`（URLSession 封装；已有 `request`/`rawData`/`rawUpload`）。
- App：`App/DI/Container.swift`（`httpClient` 单例，构造于 `Container.swift:68`）；`App/Views/Phase3Views.swift` 的 `ConfigSettingsView`。
- 测试：`Tests/LegadoCoreTests/`（Swift Testing：`@Suite`/`@Test`/`#expect`，mock 用 URLProtocol 拦截）。

## Baseline / Authority Refs

- `docs/gap-analysis.md` 3.6 设置中心（Android「其他设置」含 UA、Hosts 等 ~30 项）
- `docs/aegis/plans/2026-08-22-unfinished-backlog-roadmap.md` Batch B 表 B1
- `Sources/LegadoCore/Http/HttpClient.swift`（既有请求路径）
- `Apps/Views/Phase3Views.swift` `ConfigSettingsView`（既有配置中心 v1）

## Compatibility Boundary

- 不改 `HttpClient` 既有方法签名（仅新增 `userAgentProvider` 属性）。
- 仅当调用方**未显式**传 `User-Agent` 头时才注入；源级/调用方 UA 优先，不覆盖。
- 不改 `ConfigSettingsView` 其它 Section 语义；只新增「网络」Section。

## TDD Route

- Mode: off
- Decision: skipped
- Strict authority: not applicable
- Test posture: post-change regression（新增 Core 单测 + 构建 + Config UI 回归）
- Reason: 新增行为是「缺省时注入 UA」这一纯逻辑，可先写单测；项目 TDD off，按最小改动 + 单测 + 回归处理。
- Verification: `swift test --filter HttpClientUserAgent`；`xcodegen generate && xcodebuild build`；`xcodebuild test -only-testing:LegadoUITests/LegadoUITests/testConfigSettings`。


## Scope Check

- **Fact**：`HttpClient.request/rawData/rawUpload` 均不设置 UA；`ConfigSettingsView` 无 UA 输入。
- **Assumption**：UA 适合作为全局缺省值，仅在请求头缺省时注入；有 UA 的书源规则不受影响。
- **Unknown**：无。UA 只改请求头，无外部依赖。
- **Decision**：code-change；B1 后续子计划在各自计划内展开。

### Change Necessity
- User-visible need: Android 支持自定义 UA，iOS 缺；部分书源按 UA 分流/反爬。
- No-change option: 无。必须在请求头注入才生效。
- Why code change necessary: 需在 `HttpClient` 加注入逻辑 + 配置入口。
- Minimum change boundary: `HttpClient`（+userAgentProvider/注入）+ `Container`（接线）+ `ConfigSettingsView`（输入框）+ 单测。
- Decision: code-change

### Existence Check
- Proposed new surface: 无新 owner/类；只加 `HttpClient.userAgentProvider` 属性与 `ConfigSettingsView` 一个 Section。
- Reuse candidate: 复用 `HttpClient`（既有 owner）与 `ConfigSettingsView`。
- Decision: reuse-existing

### Architecture Integrity Lens
- Invariant: 请求头注入是 `HttpClient` 单一职责；UA 只是缺省缺省头，不改变 URL/方法/正文。
- Canonical owner: `HttpClient`。
- Higher-level path: 无更高层契约。
- Verdict: pass

### Plan Pressure Test
- Owner/contract/retirement: `HttpClient` 仅加属性，无旧路径退役。
- Verification: Core 单测 + build + Config UI。
- Executability: 单文件 + 一个属性 + 一个 Section，清晰。
- Result: proceed

### Plan-Time Complexity Check
- Target files: `HttpClient.swift`（+~12 行）、`Container.swift`（+1 行）、`ConfigSettingsView`（+~12 行）、新增 `HttpClientUserAgentTests.swift`（~55 行）。
- Complexity: 低；`HttpClient` 现有 180 行，add-in-place 不超预算。
- Recommendation: edit-in-place

### Execution Readiness View
- Intent Lock: 仅全局 UA 注入。
- Scope Fence: 不改签名/UAT 头不覆盖；不动书源规则；B1 其它项不在本切片。
- Baseline Lock: gap-analysis 3.6 + HttpClient 既有请求路径。
- Test Obligations: `swift test --filter HttpClientUserAgent`；build；`testConfigSettings`。
- Review Gates: Core 单测全绿 + build + Config UI 通过。
- Drift/Rewind: 单切片一次提交；若需回滚 git diff 为单位。
- Evidence: 3 条单测跑通 + build SUCCEEDED + Config UI 断言通过。
- Advisory Boundary: 执行前投影，非完成权威。


## Tasks

### Task B1-S1-1：`HttpClient` 支持全局 User-Agent

**Files**
- modify: `Sources/LegadoCore/Http/HttpClient.swift`
- create: `Tests/LegadoCoreTests/HttpClientUserAgentTests.swift`

**Why**：让所有请求可在缺省时带上全局 UA，供反爬/分流书源使用。

**Change Necessity**：必须改 `HttpClient` 注入逻辑；`userAgentProvider` 用闭包提供值，App 层注入读 UserDefaults，Core 保持可测。

**Impact / Compatibility**：新增属性，不改既有方法签名；仅缺省时注入。

**Steps**
1. 在 `HttpClient` 内（`public final class HttpClient` 顶部、`session`/`tlsDelegate` 后）加：

```swift
/// 全局 User-Agent 提供者（App 层注入，读 UserDefaults）。
/// 仅当请求头未显式指定 “User-Agent” 时注入；书源规则自带 UA 时以源内为准。
public var userAgentProvider: (() -> String?)?
```

2. 新增私有方法（放在 `makeURL` 附近）：

```swift
/// 请求缺省 UA：未显式指定 “User-Agent” 且提供者有非空值时注入。
private func applyUserAgentIfMissing(_ request: inout URLRequest) {
    if request.value(forHTTPHeaderField: "User-Agent") == nil,
       let ua = userAgentProvider?(), !ua.isEmpty {
        request.setValue(ua, forHTTPHeaderField: "User-Agent")
    }
}
```

3. 在 `request(url:method:headers:body:isForm:charset:timeout:)` 的 `for (k, v) in headers { ... }` 之后调用：

```swift
        for (k, v) in headers {
            request.setValue(v, forHTTPHeaderField: k)
        }
        applyUserAgentIfMissing(&request)
```

4. 在 `rawData(url:headers:timeout:)` 的 headers 循环之后调用 `applyUserAgentIfMissing(&request)`（`let (data, response) = ...` 之前）。

5. 在 `rawUpload(url:data:method:headers:timeout:)` 的 headers 循环之后调用 `applyUserAgentIfMissing(&request)`。

6. 新建 `Tests/LegadoCoreTests/HttpClientUserAgentTests.swift`：

```swift
import Foundation
import Testing
@testable import LegadoCore

/// 捕获请求的 User-Agent（每套件独立协议类，串行执行避免静态污染）。
final class UserAgentMockProtocol: URLProtocol {
    static var lastRequest: URLRequest?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lastRequest = request
        let resp = HTTPURLResponse(
            url: request.url ?? URL(string: "https://ua.mock")!,
            statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("{}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite("HttpClientUserAgent", .serialized)
struct HttpClientUserAgentTests {
    private func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [UserAgentMockProtocol.self]
        return URLSession(configuration: config)
    }

    @Test("userAgentProvider 注入到请求头")
    func providerInjected() async throws {
        UserAgentMockProtocol.lastRequest = nil
        let client = HttpClient(session: makeSession())
        client.userAgentProvider = { "Legado/1.0" }
        _ = try await client.request(url: "https://ua.example.com/x")
        #expect(UserAgentMockProtocol.lastRequest?.value(forHTTPHeaderField: "User-Agent") == "Legado/1.0")
    }

    @Test("调用方显式 UA 优先")
    func callerHeaderWins() async throws {
        UserAgentMockProtocol.lastRequest = nil
        let client = HttpClient(session: makeSession())
        client.userAgentProvider = { "Legado/1.0" }
        _ = try await client.request(url: "https://ua.example.com/x", headers: ["User-Agent": "custom"])
        #expect(UserAgentMockProtocol.lastRequest?.value(forHTTPHeaderField: "User-Agent") == "custom")
    }

    @Test("provider 为空不注入")
    func emptyProviderNoInject() async throws {
        UserAgentMockProtocol.lastRequest = nil
        let client = HttpClient(session: makeSession())
        client.userAgentProvider = { nil }
        _ = try await client.request(url: "https://ua.example.com/x")
        #expect(UserAgentMockProtocol.lastRequest?.value(forHTTPHeaderField: "User-Agent") == nil)
    }
}
```

**Verification**
```bash
swift test --filter HttpClientUserAgent
```

---

### Task B1-S1-2：App 接线（Container 注入 provider）

**Files**
- modify: `App/DI/Container.swift`

**Why**：让 Core 的 `userAgentProvider` 从 UserDefaults 读取（设置后即时生效，无需重启）。

**Change Necessity**：必须在 `httpClient` 创建处注入 provider，否则请求永远缺省 UA。

**Impact / Compatibility**：`httpClient` 构造函数后追加一行；无其它调用点影响。

**Steps**
1. 在 `Container.swift` 的 `httpClient = HttpClient()`（第 68 行）之后追加：

```swift
        httpClient.userAgentProvider = { UserDefaults.standard.string(forKey: "http_user_agent") }
```

**Verification**
```bash
xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
```

---

### Task B1-S1-3：配置中心输入框

**Files**
- modify: `App/Views/Phase3Views.swift`（`ConfigSettingsView`）
- modify: `Tests/LegadoUITests/LegadoUITests.swift`（`testConfigSettings` 补 UA 断言）

**Why**：用户可输入自定义 UA。

**Change Necessity**：必须有 UI 入口读写 `http_user_agent`。

**Impact / Compatibility**：只新增一个 Section，不动既有 Section。

**Steps**
1. 在 `ConfigSettingsView` 的 `@AppStorage` 区（`cleanupOnLaunch` 附近）加：

```swift
@AppStorage("http_user_agent") private var userAgent = ""
```

2. 在「缓存」Section 之前（或之后）新增 Section：

```swift
            Section {
                TextField("User-Agent（留空用默认）", text: $userAgent, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("网络")
            } footer: {
                Text("所有书源/详情/正文请求缺省携带该 UA；书源自带头时以源内为准。")
            }
```

3. 在 `LegadoUITests.swift` 的 `testConfigSettings` 中，滚动找到 UA 输入框并断言存在（该测试已滚动查找「启动清理缓存」，用同样的 `swipeUp` 循环）：

```swift
        // 全局 User-Agent 输入框
        let uaField = app.textFields["User-Agent（留空用默认）"].firstMatch
        for _ in 0..<4 where !uaField.exists { app.swipeUp() }
        XCTAssertTrue(uaField.exists, "User-Agent 输入框缺失")
```

**Verification**
```bash
xcodegen generate && xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
xcodebuild test -only-testing:LegadoUITests/LegadoUITests/testConfigSettings
```


## Risks / Rollback

- 单切片一次 git 提交为回滚单位。
- 若某书源依赖特定 UA，而全局 UA 被设置成错误值，可能影响该源——因「仅缺省注入、源内 UA 优先」风险可控。
- UA 变化即时生效（provider 每次读 UserDefaults），无重启要求。

## Retirement

- 无旧路径退役；`HttpClient` 新增属性为纯增量，不在任何调用链上破坏 UA 缺省行为。

## Self-Review

- Spec coverage：B1「UA」项有 S1-2/3 对应；Core 注入逻辑有 S1-1。
- Placeholder scan：无 TBD/TODO；每步含完整代码/命令。
- Type consistency：`userAgentProvider` 类型 `(() -> String?)?` 跨任务一致；`applyUserAgentIfMissing` 只在 HttpClient 内。
- Compatibility：不覆盖调用方显式 UA；签名未变。
- Change necessity：每个 code-edit 任务均给出 min boundary。
- Existence check：复用 `HttpClient`/`ConfigSettingsView`，无新 owner。
- Complexity：edit-in-place，低熵。
- Architecture integrity：UA 注入归一点在 `HttpClient`。
- Verification：每任务列精确命令。
- Dual-track：无退役轨、无 ADR 信号。
```
