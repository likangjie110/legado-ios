# legado-ios

把 **legado-E**（Android 阅读 App，Kotlin）改造为 iOS 原生阅读 App 的项目。**重写为主、复用为辅**：书源 JS 规则生态与 Vue3 Web 管理界面直接复用，Android 技术栈按 iOS 生态重写。

> 由 legado-E 派生，遵循 **GPL-3.0**（见 LICENSE）。

## 架构总览

```
┌────────────────────────────────────────────────────────────────┐
│                     App 层（SwiftUI，App/）                     │
│  书架 │ 搜索 │ 发现 │ 书源管理 │ 阅读器 │ 设置 │ 媒体 │ Widget  │
└──────────────┬─────────────────────────────────────────────────┘
               │ 调用
┌──────────────▼─────────────────────────────────────────────────┐
│              WebBook 书源调度层（Sources/LegadoCore/WebBook/）   │
│  AnalyzeUrl（URL 规则 + 选项 JSON + HTTP）                      │
│  AnalyzeRule（规则引擎：XPath/Json/JSoup/Regex/Js）              │
│  搜索 / 发现 / 详情 / 目录 / 正文                                │
│  引擎：JavaScriptCore（书源 JS）+ java 桥（注册表持久化）         │
└──────────────┬─────────────────────────────────────────────────┘
               │
┌──────────────▼─────────────────────────────────────────────────┐
│              Core 层（LegadoCore SwiftPM，可独立测试）           │
│  Parsers ：TXT(编码探测/目录) EPUB(OPF/spine) 分页 本地导入       │
│  Reader  ：PageLayoutEngine（CoreText 断行分页）                  │
│  Tts/Media：AVSpeech/HTTP TTS 队列 · 音频播放列表                │
│  Backup  ：JSON 备份/恢复 · Android zip 兼容 · WebDAV · 下载     │
│  WebServer：HTTP/WS 局域网服务器 + Vue3 前端（复用 modules/web） │
└──────────────┬─────────────────────────────────────────────────┘
               │
┌──────────────▼─────────────────────────────────────────────────┐
│          数据层（GRDB/SQLite，对齐 Android Room schema v89）     │
│  21 实体 + 1 视图 · 7 Repository · 响应式 AsyncStream(≈Flow)    │
└────────────────────────────────────────────────────────────────┘
```

**分层原则**：Core 层承载可由 SwiftPM 独立验证的业务逻辑，不依赖 UIKit、SwiftUI 或 AppKit；分页仍在 Core 使用 CoreText，字体和基础行高由 App adapter 注入（见 [`ARCHITECTURE.md`](ARCHITECTURE.md)）。网络层统一 `HttpClient`（可注入 mock session）。

## 技术栈

| 层 | 选型 | 对应 Android |
|---|---|---|
| 语言 | Swift 5 语言模式（Swift tools 6） | Kotlin |
| UI | SwiftUI（iOS 16+） | XML + ViewBinding |
| 数据库 | GRDB 7（SQLite） | Room 2.7.1（89 版 schema） |
| JS 引擎 | JavaScriptCore | Rhino |
| HTML/XPath/XML | SwiftSoup / Fuzi(libxml2) | Jsoup / JsoupXpath |
| ZIP/加密 | ZIPFoundation / CommonCrypto | zip4j / hutool AES |
| 网络 | URLSession | OkHttp + Cronet |
| 音视频 | AVFoundation / AVKit | Media3 / GSYVideoPlayer |
| 语音 | AVSpeechSynthesizer | Android TTS |
| 前端复用 | modules/web（Vue3）编译产物 | modules/web |

## 完整能力清单

### 📚 书源与内容获取
- ✅ 书源规则引擎：XPath / JSONPath / JSoup（含 ElementsSingle 索引语法）/ 正则 四种解析器 + `&&`/`||`/`%%` 组合 + 平衡嵌套
- ✅ 书源 JS 执行：JavaScriptCore + `java` 桥（ajax/connect/put/get/base64/md5/importScript/登录信息），书源级持久化注册表
- ✅ 搜索 / 发现 / 书籍详情 / 目录（nextTocUrl 翻页）/ 正文，URL 规则（`@js:`/`{{js}}`/`<page>`/选项 JSON/POST/表单/charset）
- ✅ 登录检测（loginCheckJs）、详情 init 重定位、formatJs 标题格式化、webJs（WKWebView）
- ✅ 书源管理：导入（文件/粘贴）/导出/启停/删除，捆绑默认书源开箱可用

### 📖 本地阅读
- ✅ TXT：编码探测（BOM/UTF-8/GBK/GB18030/UTF-16）、TxtTocRule 目录（规则评分选优 + JS 标题格式化）、大文件字节偏移分段读取
- ✅ EPUB：container→OPF→nav/NCX 目录→spine 章节（命名空间扁平化）
- ✅ 本地导入（fileImporter）：TXT/EPUB → 书架
- ✅ 阅读器：横向翻页（CoreText 分页引擎）、字号/行距/四主题（白纸/羊皮纸/护眼绿/夜间）、目录弹层、进度保存、边缘滑切章、章节内容缓存

### 🔊 朗读与媒体
- ✅ TTS：AVSpeechSynthesizer 队列（逐段/暂停/恢复/停止）、HTTP TTS 规则、后台播放（AVAudioSession playback）、读完自动切章
- ✅ 音频书播放列表（AVPlayer）、视频播放（AVKit）、漫画（webtoon 滚动）

### ☁️ 数据与同步
- ✅ 备份/恢复：JSON 全量导出；**Android 备份 zip 兼容导入**（AES/ECB 解密，数据迁移通道）
- ✅ WebDAV 客户端（MKCOL/PUT/GET/PROPFIND/DELETE + Basic Auth）
- ✅ 章节下载（逐章入缓存，跳过已有）

### 🌐 局域网服务
- ✅ 内置 Web 服务器（NWListener HTTP/1.1）：静态托管 **Vue3 Web 前端**（书架/书源编辑） + JSON API（书架/书源/进度）+ WebSocket 搜索

### 📱 应用
- ✅ Widget（WidgetKit 扩展，深链 `legado://` 打开 App）
- ✅ App 图标 / 深链路由 / 启动屏
- 📋 TestFlight 发布步骤（docs/release.md，需开发者账号签名）

## 里程碑

| 阶段 | 内容 | 状态 |
|---|---|---|
| P0 | 项目骨架 + 数据层（GRDB schema/records/repositories + 单测） | ✅ |
| P1 | 规则引擎 analyzeRule + JavaScriptCore 书源 JS 引擎 + java 桥 | ✅ |
| P2 | 书源搜索 / 发现 / 书籍详情（AnalyzeUrl + WebBook） | ✅ |
| P3 | 阅读器 + 文本解析（TXT/EPUB/分页）+ 书架数据流接线 | ✅ |
| P4 | TTS（AVSpeech 队列 + HTTP TTS + 后台播放）+ 书源管理 UI | ✅ |
| P5 | 备份（含 Android zip 兼容）/WebDAV/下载/局域网 Web 服务器（Vue3 前端）/音视频漫画 | ✅ |
| P6 | Widget / App 图标 / 深链 / TestFlight 准备 | ✅ |

## 构建与验证

**数据层/引擎（无需 Xcode，macOS 直接跑）**：

```bash
swift build          # 编译 LegadoCore
swift test           # 全量单测，当前规模与实测结果见 docs/client_doc/16-testing.md
```

**App（需 Xcode）**：

```bash
brew install xcodegen
xcodegen generate
xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
```

## 项目结构

```
├── Package.swift              # SwiftPM：LegadoCore（可独立测试）
├── Sources/LegadoCore/
│   ├── Data/                  # GRDB：21 实体 + 7 Repository + schema-v1.sql
│   ├── Engine/                # 规则引擎（RuleAnalyzer/Regex/JsonPath/JSoup/XPath/AnalyzeRule）
│   │                          # + JS 引擎（JavaScriptCore）+ java 桥
│   ├── Http/                  # HttpClient + StrResponse
│   ├── WebBook/               # AnalyzeUrl + WebBook 调度 + 规则模型 + 书源导入
│   ├── Parsers/               # TXT/EPUB/本地导入/章节存储/编码探测
│   ├── Reader/                # 分页引擎
│   ├── Tts/ · Media/          # 朗读队列 · 音频播放
│   ├── Backup/                # 备份/Android兼容/WebDAV/下载
│   ├── WebServer/             # HTTP/WS 服务器 + Vue3 前端资源
│   └── Resources/             # schema SQL + 默认书源 + web dist
├── App/                       # SwiftUI 壳（视图/路由/DI/音频会话）
├── Widget/                    # WidgetKit 扩展
├── Tests/LegadoCoreTests/     # Core 功能、失败路径与并发回归测试
├── docs/
│   ├── migration-map.md       # Android→iOS 逐项映射明细
│   └── release.md             # TestFlight 发布步骤
└── project.yml                # XcodeGen 定义（生成 Legado.xcodeproj）
```

## 测试体系

- **818 个 Core 测试 / 141 suites**；2026-11-01 最近一次 `swift test --enable-code-coverage` 全通过（覆盖率 81.42%）。此结果不代表同日 Release 构建或完整 UI 套件通过；当前验证日期与边界见 `docs/client_doc/16-testing.md`。
- App 层：82 个 UI 测试（含数据库失败重试、Share 收件箱、深链、阅读器滚动往返、九宫格配置与布局方案）+ 6 个快照（配置中心 4 组合 + 阅读器页 2 组合）。
- Core 网络使用 URLProtocol mock；UI 中 6 个书源网络用例依赖外网，运行时应与确定性回归区分。共享 Mock 由 `@Suite(.serialized)` 隔离。

项目文档总入口见 [`docs/index.md`](docs/index.md)，当前模块图见 [`ARCHITECTURE.md`](ARCHITECTURE.md)。
