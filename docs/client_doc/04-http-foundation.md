# 04 网络与基础服务（Http / Image / Theme / Dict / Update）

> 状态：已核实（2026-12-22，基于当前工作区源码）
> 来源：`Sources/LegadoCore/Http/`、`Image/`、`Theme/`、`Dict/`、`Update/`；相关单测
> 维护：修改本模块前先读本文，改后同批更新；映射表见根目录 `AGENTS.md`。

## 1. 职责与边界

提供全项目统一 HTTP 客户端、自定义 hosts 拦截、图片解码策略、主题/封面策略、词典查询与更新检查。该模块不感知书源规则语义，仅被 WebBook / Backup / Rss / Dict / App 层复用。

## 2. HttpClient

- 响应模型 `StrResponse { url, body, code, callTime, headers }`；`url` 为最终响应 URL（重定向后是跳转目标），`headers` 暴露服务端响应头（键大小写保留），`callTime` 为毫秒（`Sources/LegadoCore/Http/HttpClient.swift:4-21`、`:138-147`）。
- 构造：`init(session:tlsPolicy:)` 可注入 `URLSession` 供 mock（`HttpClient.swift:55`）；`TLSPolicy = .trustAll`（默认，书源兼容：`.default` + `CustomHostsURLProtocol` + TrustAll delegate，`:60-66`）或 `.standard`（系统证书链/主机名校验，无 delegate，`:67-70`）；WebDAV 备份/同步使用 `.standard`（`Sources/LegadoCore/Backup/WebDavClient.swift:37-41`）。
- 请求：GET/POST/HEAD；逐头 `setValue`；每请求 `timeoutInterval`，默认 30s（`HttpClient.swift:95-112`）。
- UA：仅当请求无 `User-Agent` 且 `userAgentProvider` 返回非空才注入，调用方显式头优先（`HttpClient.swift:113`、`:183-189`）。
- POST：`isForm` → `application/x-www-form-urlencoded`（`:117`）；非表单且无 `Content-Type` → `application/json; charset=utf-8`；body 一律 UTF-8。`charset` 参数只用于响应解码，不参与请求编码（`HttpClient.swift:114-129`、`:136`、`:200-214`）。
- 响应解码：UTF-8 快路径；其余 IANA 字符集经 `CFStringEncoding` 转换（GBK/Big5 等），失败回退 UTF-8（`HttpClient.swift:200-214`）。
- 重定向：未实现 `willPerformHTTPRedirection`，走 URLSession 默认跟随；delegate 只处理 server trust（`HttpClient.swift:22-35`）。`StrResponse.url` 取 `response.url`（最终 URL），书源解析相对链接不会被重定向前的请求 URL 误导（`:143`）。
- Cookie：无显式逻辑，沿用共享 `HTTPCookieStorage`；Cookie 头由上层注入（`HttpClient.swift:72`、`Sources/LegadoCore/WebBook/WebBook.swift:352-359`）；响应头经 `StrResponse.headers` 暴露（`:144`）。
- 错误：仅 `HttpError.invalidURL`（`HttpClient.swift:226-228`）；网络错误透传 `URLError`；非 2xx 不抛错，作为 `code` 返回。
- `rawData` / `rawUpload` 返回 `(Data, statusCode)`，全量读入，无流式/进度（`HttpClient.swift:150-189`）。

## 3. CustomHosts 与 URLProtocol

- 解析支持 `ip domain` 与 `domain=ip` 两种写法，忽略空行与 `#` 注释；以“首个 token 含点即视为 IP”判定，因此 `example.com 1.2.3.4` 会被误判（`Sources/LegadoCore/Http/CustomHosts.swift:12-34`）。
- `resolve` 命中时返回“改写 host 的 URL + 原 Host 值”（`CustomHosts.swift:37-43`）。
- `CustomHostsURLProtocol`：静态 hosts 由 `NSLock` 保护（`CustomHostsURLProtocol.swift:12-17`）；`canInit` 要求命中映射且无 `handledKey`（`:32-35`）；`canonicalRequest` 重建请求、写 Host 头、复制 method/headers/timeout/body 并打 `handledKey` 防重入（`:37-48`），未复制 `httpBodyStream`；`startLoading` 经专属 ephemeral + TrustAll 会话发网（`:26-30`、`:50-68`）。
- 映射为进程级全局单份；仅命中 host 的请求被拦截。App 在 DI 与配置中心写入（`App/DI/Container.swift:91-94`、`App/Views/ConfigSettingsView.swift:218-223`）。

## 4. 图片与主题策略

- `ImageDecoding`：`maxPixelDimension = ceil(max(w,h)*scale*2)`，非法输入返回 1；`byteCount = w*h*4`；`costLimit = min(128MB, physicalMemory/4)`（`Sources/LegadoCore/Image/ImageDecoding.swift:13-29`）。App 的 `RemoteImageCache` 用于 `NSCache` costLimit 与 ImageIO 降采样（`App/Views/SharedViews.swift:181`、`:199`、`:205`）。
- `AccentThemePolicy`：深色且 `darkHex` 非空 → dark；否则 light；空串 = 系统默认（`Sources/LegadoCore/Theme/AccentThemePolicy.swift:18-23`）。App 侧消费见 `App/Theme/AppTheme.swift:41`，色彩解析用 `ColorHex`（`Sources/LegadoCore/Data/ColorHex.swift:10`）。
- `CoverDisplayPolicy`：本地自定义封面 → custom；无 `coverUrl` → placeholder；`wifiOnly && !isOnWiFi` → placeholder；其余 network（`Sources/LegadoCore/Theme/CoverDisplayPolicy.swift:29-33`、`:39-47`）。`resolveCoverUrl` 优先级：非空 `coverRuleUrl` > 非空标准 URL > nil（`:53-56`）；WebBook 解析期调用（`Sources/LegadoCore/WebBook/WebBook.swift:584`）。

## 5. 词典查询

- 空词/空规则直接返回 `[]`；`withTaskGroup` 每规则并行（`Sources/LegadoCore/Dict/DictQuery.swift:31-42`）。
- 单规则：`DefaultJavaSourceBridge(name: rule.name)` + `LegadoScriptEngine` + `AnalyzeUrl(urlRule, key: word, baseUrl: urlRule)`，`initUrl()` → `getStrResponse()` → `AnalyzeRule.setContent` → `getString(showRule)`，空 `showRule` 取 `"$"`（`DictQuery.swift:45-70`）。
- 异常写入 error 不中断其它规则；结果按 id（=规则名）排序。不读 `enabled`，由调用方以 `enabledDictRules()` 过滤（`App/Views/DictLookupView.swift:66`、`Sources/LegadoCore/Data/Repositories/SystemRepository.swift:98`）。空 `urlRule` 的规则被静默丢弃。
- 内置有道词典规则见 `Sources/LegadoCore/WebBook/DefaultData.swift:66`；`DictRule` 模型见 `Sources/LegadoCore/Data/Records/System.swift:178`。

## 6. 更新检查

- 默认仓库 `likangjie110/legado-ios-release`；GET `api.github.com/repos/{repo}/releases/latest`，`Accept: application/vnd.github+json`（`Sources/LegadoCore/Update/UpdateChecker.swift:32`、`:78-87`）。
- 刻意使用独立 ephemeral 会话走标准 TLS，不复用 TrustAll（`UpdateChecker.swift:26-39`）；非 2xx 抛 `UpdateCheckError.http(code)`（`:84-86`）。
- `compareVersions`：去 `v` 前缀、按点分段数字比较、缺段补 0、同值带后缀（预发布）小于纯数字（`UpdateChecker.swift:44-75`）。
- AboutView 与 `CFBundleShortVersionString` 比较后弹窗（`App/Views/AboutView.swift:6`、`:97-98`）。无 ETag/条件请求/限流退避。

## 7. 跨模块依赖

- `HttpClient` 被 `AnalyzeUrl`、`DefaultJavaSourceBridge`、`WebDavClient`、`AudioBookDownloader`、`HttpTtsEngine`、`RssFetcher`、`RemoteBookImporter`、`BookSourceImporter`、`DictQuery` 复用。
- `DictQuery` 依赖 `AnalyzeUrl` / `AnalyzeRule` / `LegadoScriptEngine` / `DefaultJavaSourceBridge` / `WebJsExecutor` 与 `DictRule`。
- Theme 策略被 `AppTheme`、`BookCoverView`、`WebBook` 消费。

## 8. 当前状态与限制

- 本模块无 TODO/FIXME。
- Swift 5 语言模式（`Package.swift:40`、`:47`）；`HttpClient` 未标 `Sendable`，`userAgentProvider` 为可变 `var`（依赖 DI 启动期写入）。
- 默认 TLS 全信任是书源场景的取舍；更新检查与 WebDAV 备份/同步走标准 TLS（`UpdateChecker.swift:26-39`、`WebDavClient.swift:37-41`）。WebDAV 默认拒绝 `http://`，仅在显式 `allowInsecureHTTP` 时允许（`WebDavClient.swift:95-105`）。
- `StrResponse` 无响应头/重定向链/Cookie 访问；非 2xx 需调用方判 `code`；`charset` 不用于请求体编码；图片全量读入。
- CustomHosts 全局单份、格式启发式有歧义（见 §3）、内层会话无磁盘缓存。
- `UpdateChecker` 未显式设超时，而 UI 测试按 30s 等待“检查更新”，口径不完全一致（`Tests/LegadoUITests/LegadoUITestsPhase2.swift:82-96`）。

## 9. 测试覆盖

- `UpdateCheckerTests`（3）：版本比较/成功解码/403；`DictQueryTests`（4）：showRule/并行/空输入/网络失败；`DictQueryDefaultRuleTests`（1）；`ColorHexTests`（6）；`AccentThemePolicyTests`（4）；`CoverDisplayPolicyTests`（9）；`CustomHostsTests`（6）；`CustomHostsURLProtocolTests`（5）；`HttpClientUserAgentTests`（3）；`ImageDecodingTests`（3）。
- 间接使用 `HttpClient` 的套件：AnalyzeUrl、WebBook、WebBookSearch、WebBookFix、CheckSource、BookSourceImport、RemoteBookImporter、AudioBookDownloader、MediaTypeAndContentRule、KuwoRule、ExploreKinds、WebDAV 相关，均以 URLProtocol 注入 mock。

## 10. 关键锚点

- `Sources/LegadoCore/Http/HttpClient.swift:47` — 可注入 session（mock 入口）
- `Sources/LegadoCore/Http/HttpClient.swift:54` — 默认会话与 CustomHosts 注册
- `Sources/LegadoCore/Http/HttpClient.swift:104` — 表单 Content-Type
- `Sources/LegadoCore/Http/HttpClient.swift:194` — 字符集解码
- `Sources/LegadoCore/Http/HttpClient.swift:204` — 错误模型
- `Sources/LegadoCore/Http/CustomHosts.swift:21` — hosts 格式判定
- `Sources/LegadoCore/Http/CustomHostsURLProtocol.swift:33` — `canInit` 命中判定
- `Sources/LegadoCore/Http/CustomHostsURLProtocol.swift:42` — 改写 Host 头
- `Sources/LegadoCore/Image/ImageDecoding.swift:13` — 缩略图最大边长
- `Sources/LegadoCore/Theme/AccentThemePolicy.swift:18` — 日夜强调色规则
- `Sources/LegadoCore/Theme/CoverDisplayPolicy.swift:29` — 封面展示规则
- `Sources/LegadoCore/Dict/DictQuery.swift:31` — 并行查询入口
- `Sources/LegadoCore/Dict/DictQuery.swift:64` — 默认 `showRule="$"`
- `Sources/LegadoCore/Update/UpdateChecker.swift:44` — 版本比较
- `Sources/LegadoCore/Update/UpdateChecker.swift:78` — Releases/latest 请求
- `Sources/LegadoCore/WebBook/DefaultData.swift:66` — 内置有道词典规则
- `Sources/LegadoCore/WebBook/WebBook.swift:302` — 登录 Cookie 注入请求头
