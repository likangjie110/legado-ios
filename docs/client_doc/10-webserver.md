# 10 局域网 Web 服务（WebServer）

> 状态：已核实（请求行与 target 边界于 2026-12-22 复核，基于当前工作区源码）
> 来源：`Sources/LegadoCore/WebServer/`；`Sources/LegadoCore/Resources/web/`；`App/WebServerController.swift`；`Tests/LegadoCoreTests/WebServerRequestParsingTests.swift`
> 维护：修改本模块前先读本文，改后同批更新；映射表见根目录 `AGENTS.md`。

## 1. 职责与边界

基于 `NWListener` 的局域网 HTTP/1.1 静态站 + JSON API + WebSocket 单向推送，用于浏览器访问书架/书源编辑。静态资源是 Vue3 + Vite 构建产物（`Resources/web`：`index.html` 含 `#app`、hash 命名 assets、vendor/BookShelf/BookChapter 分包，共 15 文件），由 `Package.swift` 的 `.copy("Resources/web")` 打包。

## 2. 服务器与协议

- `LegadoWebServer` 基于 `NWListener(TCP)`，`port=0` 时系统分配并回写 `boundPort`；每连接解析一次请求，响应固定 `Connection: close`（`Sources/LegadoCore/WebServer/LegadoWebServer.swift:79-106`、`:272-283`）。
- 认证：REST 需 `Authorization: Bearer` 或 `?token=`；静态路径（`/`、`/index.html`、`/assets/`、已知扩展名）免令牌（`LegadoWebServer.swift:49-67`）；WS 还需 Origin 白名单（默认 `localhost/127.0.0.1`，忽略端口，App 追加局域网 IP）（`:71-77`；`App/WebServerController.swift:23-26`）。
- `parseHTTPRequest` 请求行严格为 `method SP target SP version` 三段；method 接受 ASCII token（保留大小写与合法扩展方法），version 接受 `HTTP/1.0`、`HTTP/1.1`。缺 version、多余字段、重复/首尾空格、非法 method/version 均返回 `.invalid`（`LegadoWebServer.swift:206-219`）。
- target 仅接受以 `/` 开头的 origin-form，保留原始编码路径；禁止空路径、裸 `?`/`??`、absolute-form、authority-form、`*`、fragment、原始空白/控制字符、非 URI 字符及不完整百分号转义；按首个 `?` 分割路径与 query，允许 query 为空，内部空 `&` 段跳过，兼容 `/?`、`/path?`、连续 `&`、空值、无值参数及百分号解码（`LegadoWebServer.swift:220-238`；`Tests/LegadoCoreTests/WebServerRequestParsingTests.swift:80-155`）。
- header key 小写化，支持 `Content-Length` body；限制 header ≤64KB、body ≤4MB，负数/非数字/超限 `Content-Length` 返回 `.invalid`，未收全返回 `.needMoreData`；`.invalid` 在连接层响应 400，接收缓冲总大小超过 header+body 上限时响应 413；兼容入口 `parseHTTP` 对非法/未收全请求返回 nil（`LegadoWebServer.swift:151-195`、`:239-267`）。
- `/searchBook`、`/bookSourceDebug`、`/rssSourceDebug` 走 WS 握手（101 + Accept，发送文本帧后 close）（`LegadoWebServer.swift:305-394`）。

## 3. 路由与安全

- `WebServerRouter` 静态文件优先（非 `/api`、非 `/get`），再分发 23 组路由：书架/书源/RSS/替换规则/进度/章节/刷新目录/本地导入/图片代理（`Sources/LegadoCore/WebServer/WebServerRouter.swift:90-172`）。
- 静态服务用 standardized 前缀 + `..` 双重防穿越（`WebServerRouter.swift:231`）。
- 图片代理拒绝非 http(s)、userinfo、localhost 与字面内网/回环/链路本地/组播 IP，但不做 DNS 解析（`WebServerRouter.swift:198-245`）。
- `WebSocketFrame`：encode 服务端不掩码，支持 7/16/64 位长度；parse 支持掩码并返回消耗字节；`acceptKey` 按 RFC6455 SHA1+Base64（`WebSocketFrame.swift:18-84`）。

## 4. App 层接线

- `WebServerController` 非启动常驻，由设置页 `WebServerView` 手动 start/stop；构建书架、书源、RSS、阅读配置、替换规则、图片代理等 API 路由，端口取 `web_port`（越界回退 8080），展示 `en0` 局域网 IP 与 `authToken`（`App/WebServerController.swift:19-45`、`:84-258`、`:326-352`）。
- 设置页关闭页面即 stop（`App/Views/ToolViews.swift:53-54`）。

## 5. 依赖

- Network 框架、Data 的 `SearchBook/BookSource/RssSource`、`Bundle.module` web 资源；`WebBook` 搜索/调试、`XPath`/规则引擎（经 Controller 注入的闭包）。

## 6. 当前状态与限制

- 无 TLS、chunked、keep-alive；请求限制为 header 64KB / body 4MB（`LegadoWebServer.swift:151-153`）；token 可出现在 URL。
- WS 仅服务端单向发送，无收帧/ping-pong。
- 搜索/刷新 TOC/本地导入使用信号量阻塞，最长 60/120s。
- 局域网需 `NSLocalNetworkUsageDescription`（`App/Info.plist:97`）；`UIBackgroundModes` 仅 audio（`:106`），Web 服务不保证后台运行。
- Web 前端为构建产物，源码不在本仓库。

## 7. 测试覆盖

- `Tests/LegadoCoreTests/P5RemainderTests.swift:89`：WebSocketFrame；`:127`：Router；`:372`：真实 `NWListener` + URLSession 集成。
- `Tests/LegadoCoreTests/WebServerSecurityTests.swift:6`：鉴权/Origin/SSRF/穿越；`Tests/LegadoCoreTests/WebServerRouterTests.swift:6`：路由分发；`Tests/LegadoCoreTests/WebServerRequestParsingTests.swift:6`：负数/极大/非数字 Content-Length、空 query 段、超长 header、畸形请求行；`:80`/`:97`/`:105`/`:118` 验证裸 query、不完整请求行、非法 method/target 的拒绝；`:126`/`:137`/`:147`/`:159` 验证合法 origin-form、扩展 method、版本/编码及兼容入口。
- 缺口：`WebServerController` 映射无直接单测。

## 8. 关键锚点

- `Sources/LegadoCore/WebServer/LegadoWebServer.swift:79` — NWListener 启动
- `LegadoWebServer.swift:151` — 请求大小上限
- `LegadoWebServer.swift:196` — `parseHTTPRequest`（校验/边界）
- `LegadoWebServer.swift:210` — 请求行分段与 method/version 校验
- `LegadoWebServer.swift:222` — origin-form target 校验
- `LegadoWebServer.swift:265` — `parseHTTP` 兼容入口
- `LegadoWebServer.swift:305` — WS 握手
- `Sources/LegadoCore/WebServer/WebServerRouter.swift:90` — 路由分发
- `WebServerRouter.swift:198` — 图片代理白名单
- `WebServerRouter.swift:231` — 静态文件/防穿越
- `Sources/LegadoCore/WebServer/WebSocketFrame.swift:18` — 帧编码
- `WebSocketFrame.swift:39` — 帧解析
- `App/WebServerController.swift:84` — API 路由组装
- `App/WebServerController.swift:23` — Origin 白名单
- `App/Info.plist:97` — 局域网权限说明
