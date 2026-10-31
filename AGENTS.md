# AGENTS.md — legado-ios

legado-ios 是 legado Android 阅读 App 的 iOS 原生实现，使用 SwiftUI、SwiftPM 与 XcodeGen。

## 从这里开始

- 分层、模块关系与允许的依赖方向：[`ARCHITECTURE.md`](ARCHITECTURE.md)
- 长期架构原则：[`docs/design-docs/core-beliefs.md`](docs/design-docs/core-beliefs.md)
- 文档入口：[`docs/index.md`](docs/index.md)
- 技术债与待办：[`docs/exec-plans/tech-debt-tracker.md`](docs/exec-plans/tech-debt-tracker.md)
- 构建与 CI 决定：[`docs/CI.md`](docs/CI.md)
- 按业务域查模块文档：[`docs/client_doc/INDEX.md`](docs/client_doc/INDEX.md)

## 常用命令

```bash
scripts/ci.sh
scripts/install-hooks.sh
swift build
swift test
python3 scripts/check_docs.py
python3 -m unittest discover -s scripts/tests
xcodegen generate
xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
```

Core 日常测试走 SwiftPM。App、Widget、Share 改动需运行 Xcode build；UI / 快照测试使用模拟器默认签名和 App Group entitlement。环境要求与可复现命令见 [`docs/testing.md`](docs/testing.md)。

## 代码地图

| 路径 | 职责 | 修改前阅读 |
|---|---|---|
| `Sources/LegadoCore/Data/` | 数据库、迁移、记录、Repository | `docs/client_doc/01-data-layer.md` |
| `Sources/LegadoCore/Engine/` | 规则解析与脚本执行 | `docs/client_doc/02-rule-engine.md` |
| `Sources/LegadoCore/WebBook/` | 书源搜索、详情、目录、导入 | `docs/client_doc/03-webbook.md`、`17-book-source-compatibility.md` |
| `Sources/LegadoCore/Http/`、`Image/`、`Theme/`、`Dict/`、`Update/` | 网络与基础能力 | `docs/client_doc/04-http-foundation.md` |
| `Sources/LegadoCore/Parsers/` | TXT / EPUB 与内容处理 | `docs/client_doc/05-parsers.md` |
| `Sources/LegadoCore/Reader/` | 分页、阅读状态与策略 | `docs/client_doc/06-reader-engine.md` |
| `Sources/LegadoCore/Tts/`、`Media/`、`Rss/`、`Backup/`、`WebServer/` | Core 功能域 | 对应 `docs/client_doc/07-10-*.md` |
| `App/` | SwiftUI、启动、依赖装配与系统适配 | `docs/client_doc/11-14-*.md` |
| `Widget/`、`Share/` | 系统扩展 | `docs/client_doc/15-widget-share.md` |
| `Tests/` | Core、UI、快照测试 | `docs/client_doc/16-testing.md` |
| `project.yml`、`Package.swift` | XcodeGen / SwiftPM 工程事实来源 | `docs/CI.md` |

## 必须保持的不变量

- Core 不得导入 UIKit、SwiftUI 或 AppKit；现有 CoreText、CoreGraphics、JavaScriptCore、AVFoundation、Network、WebKit 与业务库依赖按 [`ARCHITECTURE.md`](ARCHITECTURE.md) 登记。新增平台框架前先说明必要性和测试边界。
- Core 业务逻辑不得复制到 App 或扩展；依赖只沿 [`ARCHITECTURE.md`](ARCHITECTURE.md) 的允许方向流动。
- 数据库使用串行 `DatabaseQueue`；schema 变更新增迁移，不改变已发布 schema 的语义。
- 书源、规则、网络请求和导入文件均在输入边界校验；外部数据不得导致进程崩溃。
- WebDAV 默认标准 TLS 并拒绝明文 HTTP；书源网络策略的例外只经显式策略表达。
- Share 使用 App Group 独立任务文件；主 App 成功消费后删除，失败保留重试。
- 书源类型读取映射为 3→0、4→3；导出保留源值。重构保持这些既有业务行为。
- 生成的 `Legado.xcodeproj`、构建缓存、`.engram/` 和用户态文件不入版本库；忽略规则见 `.gitignore`。
- 修 bug、变更产品行为与纯重构分别登记、分别提交；完成的检查必须来自本轮命令输出。
- 每个提交使用 Conventional Commits 标题，正文说明动机、影响和验证命令；按单一职责拆分。提交信息由 `scripts/hooks/commit-msg` 检查，完整规则见 [PR 模板](.github/PULL_REQUEST_TEMPLATE.md)。
- 无法从代码、文档和测试证据确定的产品语义，先记录并向用户确认；重构先建立回归护栏并保持行为不变。

## 文档和计划

- 开始模块任务时先读 `docs/client_doc/INDEX.md` 对应文档；改实现后同批校正文档和真实 `file:line` 锚点。
- 文档入口、当前质量分与 CI 决策分别见 `docs/index.md`、`docs/QUALITY_SCORE.md`、`docs/CI.md`。
- 阶段计划写在 `docs/exec-plans/active/`；结项后归档到 `completed/`，技术债统一维护在 `tech-debt-tracker.md`。
- `CLAUDE.md` 通过导入复用本文件，规则只在 `AGENTS.md` 维护。
