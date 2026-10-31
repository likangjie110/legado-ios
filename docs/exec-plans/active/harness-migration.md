# Harness 工程化改造计划

## 0. 元信息

- 项目 / 仓库：legado-ios（SwiftPM Core + iOS App）
- 分支：`harnessing`（本地初始化，未设置 remote）
- 计划版本 / 日期：v1 / 2026-10-31
- 状态：执行中（阶段 1–5 本地验收已完成；GitHub-hosted 运行仍待 remote，收官拆解待用户最终确认）
- 适用规则：[`docs/turn-project-to-harness-rules.md`](../../turn-project-to-harness-rules.md)
- 当前范围：按完整目标推进五阶段；保留 GitHub-hosted 运行这一环境边界，并准备按规则执行收官拆解

## 1. 项目概况

### 技术栈与入口

legado-ios 是 legado（阅读）的 iOS 原生重写。Core 是 SwiftPM 包 `LegadoCore`；iOS App、Widget、Share 扩展由 XcodeGen 的 `project.yml` 生成 Xcode 工程。最低部署版本为 iOS 16，Swift 源码使用 Swift 5 语言模式。核心依赖为 GRDB、SwiftSoup、Fuzi、ZIPFoundation；快照测试使用 swift-snapshot-testing。

| 职责 | 位置 / 入口 | 验证或运行方式 |
|---|---|---|
| Core 数据、规则、解析、WebBook、阅读、备份、媒体、RSS、WebServer | `Sources/LegadoCore/`；包定义 `Package.swift` | `swift build`、`swift test` |
| iOS 启动与依赖装配 | `App/LegadoApp.swift`、`App/DI/Container.swift` | Xcode / XcodeGen |
| App 界面 | `App/Views/` | Legado scheme、iOS Simulator |
| Widget 与 Share 扩展 | `Widget/`、`Share/` | 随 Legado scheme 构建 |
| Core 测试 | `Tests/LegadoCoreTests/` | `swift test`；Xcode scheme 未包含该 bundle |
| UI 与快照测试 | `Tests/LegadoUITests/`、`Tests/LegadoSnapshotTests/` | Xcode + iOS Simulator；测试需保留默认签名和 App Group entitlement |
| 工程定义 | `project.yml` | `xcodegen generate` 生成 `Legado.xcodeproj` |
| 发布说明 | `docs/release.md` | 手动归档、签名、导出与上传 TestFlight |

常用验证命令为 `swift build`、`swift test`、`xcodegen generate`，以及 `xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build`。本轮验证记录见第 3 节；发布准备还依赖 Apple Developer 账号、签名和 App Store Connect 配置。

### 模块依赖图

```mermaid
flowchart TD
  App[SwiftUI App<br/>App/] --> Core[LegadoCore<br/>Sources/LegadoCore/]
  Widget[Widget extension<br/>Widget/] --> Core
  Share[Share extension<br/>Share/ + ShareImportInbox.swift source]
  Core --> Deps[GRDB · SwiftSoup · Fuzi · ZIPFoundation]
  CoreTests[SwiftPM Core tests<br/>Tests/LegadoCoreTests/] --> Core
  UITests[UI tests<br/>Tests/LegadoUITests/] --> App
  Snapshots[Snapshot tests<br/>Tests/LegadoSnapshotTests/] --> App
  XcodeCoreTests[iOS Core test target<br/>not in active scheme] -.-> Core
```

图依据 `Package.swift` 与 `project.yml`。Share target 直接编译 `Sources/LegadoCore/Data/ShareImportInbox.swift`，不能据此描述为依赖整个 Core 产品。当前本地 Git 可追溯但无 remote；`scripts/check_architecture.py` 已验证 Xcode target 边与产品导入符合允许依赖图。

### 当前验证基线（2026-10-31）

- 阶段 1 基线：`swift test --scratch-path .build-xcode` 746 tests / 127 suites 通过。
- 最新验证：`scripts/ci.sh` 通过，Core 为 753 tests / 129 suites，覆盖率 8,919 / 11,054（80.69%），整体及七个关键域通过；XcodeGen 后 iOS Simulator App / Widget / Share 构建成功；确定性 UI 70/70、快照 6/6 通过。
- 未运行 Release Core tests、真机测试或六个外网书源用例；阶段 1 的历史记录不能替代本轮结果。完整门禁排除这六个公共网络用例是已记录的稳定性边界。
- 当前 `xcode-select` 指向 CommandLineTools 时，`xcodebuild` 不可用；显式指定已安装的 Xcode Developer Directory 后构建成功。

## 2. 框架判定与 CI 现状

- 判定：**其他类型（原生 iOS / SwiftPM + XcodeGen），非 Tauri**。
- 证据：根目录有 `Package.swift`、`project.yml`；没有 `package.json`、`src-tauri/` 或 `src-tauri/tauri.conf.json`。详细记录见 [`docs/CI.md`](../../CI.md)。
- 阶段 1 扫描时未发现 `.github/workflows/`、`scripts/`、pre-commit / pre-push hooks 或项目级 lint / format 配置。阶段 2 增加文档检查脚本；阶段 3 已建立本地统一门禁、hooks 与 GitHub Actions 质量 / 依赖扫描工作流。
- `docs/release.md` 记载的是人工 TestFlight 步骤；未发现自动发布链路或发布 workflow。
- 按规则 §3.4，Tauri 多平台打包与 Release 流程不适用；基础质量与依赖门禁按用户决定落地。由于仓库仍无 Git remote，GitHub-hosted workflow 尚无托管运行证据。

## 3. 现状诊断

### 架构与复杂度

已确认的主要边界是 SwiftPM Core 与 SwiftUI App / 扩展分层。项目根 `AGENTS.md:45` 明确禁止 Core 引入 UIKit / SwiftUI。R1 在 `PageLayoutEngine` 中建立 CoreText 字体与基础行高接口，并将 iOS 字体创建移至 App adapter；`scripts/check_architecture.py` 已把三种 UI 框架纳入 Core 禁止导入项。Reader UI 已拆为页面、设置、目录 / 书签、滚动正文、底栏 / 菜单、加载态、覆盖翻页、下载提示和音量键观察器等视图；全书页码估算与定位由 Core 的 `ReaderBookPaginationMap` 管理。`ReaderView.swift` 从 1,333 降至 782 行，`ReaderContainerView.swift` 从 1,086 降至 797 行，两个文件均满足 800 行门禁且 Reader 豁免已移除。更细的函数复杂度和嵌套深度仍未统一量化，留在 TD-METRIC-001。

文件行数扫描发现以下重构候选。行数是定位信号，不等同于圈复杂度或 God Object 结论。阶段 3 已建立 800 行文件上限及精确重复 helper 检查；全仓函数复杂度、嵌套深度与动态性能仍缺统一量化，将在 R1–R4 中按改造域采集前后指标。

| 文件 | 行数 | 初步关注点 |
|---|---:|---|
| `Tests/LegadoUITests/*.swift` | 11 个文件；最大 391 行 | T1 已按产品流拆分；共享启动与导航辅助集中在 `LegadoUITestSupport.swift` |
| `App/Views/Phase3Views.swift` | 1 | 已拆为按功能域组织的独立视图 Module |
| `App/Views/FullTextSearchView.swift` | 126 | R4 后的全文搜索 Module |
| `App/Views/WebBrowserView.swift` | 430 | R4 后的内置浏览器 Module |
| `App/Views/BookSourceDebugView.swift` | 84 | R4 后的书源调试 Module |
| `App/Views/SourceLoginView.swift` | 338 | R4 后的书源登录 Module |
| `App/Views/ConfigSettingsView.swift` | 314 | R4 后的配置中心 Module |
| `App/Views/FileManageView.swift` | 88 | R4 后的文件管理 Module |
| `App/Views/WelcomeView.swift` | 36 | R4 后的欢迎页 Module |
| `App/Views/Reader/ReaderView.swift` | 1,333 | 阅读器 UI 职责边界待拆解 |
| `App/Views/Reader/ReaderContainerView.swift` | 1,086 | 阅读器装配与状态边界待核实 |
| `App/DI/Container.swift` | 521 | 依赖装配、启动副作用与 UI 测试播种 |
| `App/DI/ReplaceRuleExecutorStore.swift` | 38 | 替换规则 JS 执行器缓存与超时重建状态 |
| `App/DI/TtsViewModel.swift` | 203 | TTS SwiftUI 状态与高亮映射 |
| `App/DI/CookieProviderBox.swift` | 15 | 网络线程安全读取 Cookie |
| `Sources/LegadoCore/Engine/AnalyzeRule.swift` | 768 | 规则解析职责，行为兼容风险高 |
| `Sources/LegadoCore/WebBook/WebBook.swift` | 724 | WebBook 编排职责，需结合调用链分析 |

阶段 3 扫描时的 Reader 文件基线分别为 1,333 行和 1,086 行。R1 后 `ReaderView.swift` 为 782 行，`ReaderContainerView.swift` 为 797 行；`ReaderBookPaginationMap` 把估算和全书页码定位收敛到 Core 值类型，质量检查通过。行数仅作结构指标，函数复杂度 / 分支及动态性能仍按 TD-METRIC-001 记录。

### 文档、测试、安全与可靠性

- 文档基础较完整：根 `AGENTS.md` 在阶段 1 基线为 81 行，阶段 2 已压缩至 60 行；`docs/client_doc/00-17` 覆盖主要模块。阶段 2 记录的 Core 分页字体依赖违规已由 R1 修复；README、总览、Reader 引擎 / UI、测试与质量门禁文档已更新到当前实现和 753 / 129 Core 测试结果。
- Core 自动化测试覆盖面较广，当前 `swift test` 全绿；Xcode scheme 有 UI / 快照入口，但 iOS `LegadoCoreTests` 因现存链接问题未纳入 scheme。六个依赖书源外网的 UI 场景、真机音频 / 后台任务 / 系统 Share 面板等不适合作为稳定的每次提交门禁，需分层记录。
- 在 `Sources/`、`App/`、`Share/`、`Widget/` 与 `project.yml` 扫描常见静态密钥模式，未发现候选项。该结果不证明没有所有类型的凭据泄露。
- 2026-10-31 本地 OSV Scanner 扫描 `Package.resolved` 中 4 个锁定包，未发现 advisory；GitHub PR / 定期扫描已配置，托管运行仍待首次推送。
- 没有完整运行时性能剖析或统一的超时 / 并发 / 查询复杂度扫描；当前未形成可量化性能结论。
- 全仓 Engram 辅助图谱抽取范围选择为整个仓库（344 个文件，约 296,786 词）。AST 提取完成；语义抽取 15 批中 9 批未能启动，按技能阈值停止，未生成完整图谱。`.engram/` 留有不完整中间文件，本计划不将其作为审计结论，也不自动删除。

### 扫描边界

已完成框架、构建入口、主要模块、长文件、常见密钥模式、测试入口与 CI 现状扫描。尚无足够证据给出函数级圈复杂度、全仓重复率、依赖漏洞状态、动态性能剖析和 Git 差异审计；这些缺口已列入 [`tech-debt-tracker.md`](../tech-debt-tracker.md)。

## 4. 改造批次划分

| 批次 | 覆盖范围 | 主要目标 | 前置条件 | 回滚方式 |
|---|---|---|---|---|
| G0 | 仓库治理基础 | 已建立本地 Git 元数据、`harnessing` 分支、源快照基线与生成物忽略规则；未配置 remote | 已完成；原始 Git 历史不存在且无法恢复 | 新治理提交可逐个 revert；源快照作为根提交保留 |
| D1 | 入口、架构与工程文档 | 以代码证据对齐 `AGENTS.md`、新增 `ARCHITECTURE.md`、索引与 core beliefs，记录质量基线 | G0；用户裁决 Core 平台适配边界 | 每类文档单独提交，可 revert 对应文档提交 |
| Q1 | 构建、测试与文档门禁 | 本地可复现 lint / 文档 / 架构检查；设计非 Tauri 基础 CI | D1；CI 方案按规则在阶段 3 落盘 | 每个门禁单独提交；回退具体配置或脚本提交 |
| R1 | 阅读器与分页 | 拆分阅读器 UI / 装配热点，保持分页与阅读行为 | Q1；边界决策与回归基线齐备 | 每个文件职责拆分独立提交，以测试对拍后 revert |
| R2 | 规则引擎与 WebBook | 评估规则解析、书源调度的臃肿和重复，优先加固兼容性测试 | Q1；规则行为基线与真实书源 fixture | 单域小提交；任何行为差异另立缺陷条目和提交；已完成 |
| R3 | 数据、导入备份与扩展 | 复核数据库、Share 收件箱、备份和扩展边界 | Q1；迁移与失败路径测试可执行 | 按数据 / Share / 备份子批次 revert；不得回滚已发布数据格式；已完成 |
| R4 | 其他 App UI 与装配 | 已按功能域拆分 `Phase3Views`，并抽出 DI 的执行器缓存、TTS 与 Cookie 支持 Module | Q1；R1-R3 的拆分模式和门禁稳定 | 单业务域提交，可逐提交 revert |
| T1 | 全域测试补全与覆盖率 | 补关键失败 / 边界路径，接入覆盖率和结构测试 | R1-R4；覆盖率阈值基于实际基线确认 | 测试与门禁分别提交；暂时豁免需记录原因和期限 |

任何重构批次若发现需改变业务行为的 bug 或产品语义，先登记独立台账项并单独提交；不得混入纯重构。数据库迁移、书源兼容和阅读分页属于行为敏感区域，必须先有对拍 / 回归测试再拆分。

## 5. 五阶段任务拆解

每阶段均由执行智能体负责，用户负责产品语义决策与最终验收。本地 Git 元数据已恢复；原始历史无法恢复的限制见 TD-GOV-001。

| 阶段 | 工作与产出 | 可机械检查的验收标准 |
|---|---|---|
| 1. 全量扫描与问题清单 | 本计划、[`tech-debt-tracker.md`](../tech-debt-tracker.md)、[`docs/CI.md`](../../CI.md)；登记量化未完成项 | 三份文件存在；计划含五阶段、批次、回滚、决策与证据；CI 判定有路径证据；台账每项字段齐全；`git diff 4e9a85d..9a16db0 -- Sources App Share Widget Tests` 为空，证明阶段 1 未改业务源码 |
| 2. 文档对齐 | 精简 `AGENTS.md`、建立 `ARCHITECTURE.md`、设计文档索引与 core beliefs、质量评分和文档校验 | `AGENTS.md` ≤200 行；所有 Markdown 可从 `docs/index.md` 到达；死链、缺索引文档、缺必需章节、过期模块复核日期与失效源码锚点均触发检查失败；抽查至少 3 条依赖边及 3 篇旧模块文档 |
| 3. 门禁与自动化质量校验 | 明确本地构建 / 测试 / lint / 依赖扫描 / 文档和架构检查；按 §3.4 不配置 Tauri 打包发布；更新 `docs/CI.md` | 干净环境可复现一条入口命令；故意越层依赖、超长文件、死链可被拦截；失败信息含修复指引；CI 决策与配置相符 |
| 4. 分域修复与重构 | 依次执行 R1-R4；每个业务域单独提交，更新模块文档与债务状态 | 每批全量 Core 测试通过；相关 UI / 快照定向测试通过；输入输出对拍一致；每个提交仅一个主题；复杂度与重复度有前后数值 |
| 5. 测试补全与门禁接入 | 执行 T1，补失败与边界路径，建立分层测试、覆盖率阈值、结构检查和 flaky 记录 | 覆盖率报告可复算并达到确认阈值；至少抽样 3 处故意破坏实现使测试失败；连续 3 次约定套件通过；架构和覆盖率门禁能拦截注入缺陷 |

阶段 2-5 必须串行，前一阶段验收并由用户确认后再进入下一阶段。非 Tauri 的阶段 3 不触发规则 §3.3 的三个 Tauri 问题，也不生成多平台桌面 Release 流水线。

## 6. 待人工决策

| 编号 | 决策 | 原因与影响 |
|---|---|---|
| D1 | Git 追溯如何建立？ | 已执行：当前目录和上级无可恢复的 legado-ios Git 元数据；按完整 Harness 目标在本地建立 `harnessing`，将现有项目文件作为导入基线，不猜测或配置 remote。原始历史无法恢复。 |
| D2 | Core 是否允许 UIKit 字体适配？ | 已依据 `AGENTS.md:45` 决定不允许。分页算法继续留在 Core；UIKit 字体构造移至 App adapter，通过 CoreText 类型的窄接口注入。R1 已通过 Core 全量测试、iOS 构建和定向 Reader UI / 快照验证；阅读器职责拆分仍在推进。 |

阶段 3 已设置 800 行 Swift 文件上限、80.0% Core 整体行覆盖率下限，以及 Data 67%、Engine 76%、Http 66%、Parsers 81%、Reader 90%、WebBook 84%、WebServer 65% 的关键域下限。2026-10-31 全量报告为 80.69%（8,919 / 11,054）；阶段 5 mutation 审计、连续运行和门禁故障注入均已完成。

## 7. 进度与决策日志

| 日期 | 阶段 | 动作 | 关联 commit | 决策与理由 |
|---|---|---|---|---|
| 2026-10-31 | 1 | 完成项目框架、主要模块、测试与门禁现状扫描；新增计划、债务台账和 CI 现状记录 | `docs(harness): record phase 1 audit`（本地提交） | 全仓 Engram 语义抽取 9/15 批未启动，按阈值停止；未把不完整图谱用于结论 |
| 2026-10-31 | G0 | 初始化本地 Git `harnessing`，导入 373 个项目文件为根基线；加入生成物与本地状态忽略规则 | `4e9a85d` | 未找到原始 Git 元数据；不设置 remote，不把 `.engram`、构建目录、用户态或 prompt 记录纳入版本库 |
| 2026-10-31 | 2 | 建立代理入口、架构与设计索引、质量评分、文档检查器；校准 README / 总览 / Reader / 测试文档 | `721654f` | Core 的 UIKit / SwiftUI 禁止规则作为目标不变量；分页字体适配排入 R1 |
| 2026-10-31 | 3 | 加入本地 CI、Git hooks、架构 / 品味 / 覆盖率门禁、OSV 与 GitHub Actions；修复 T4 检测窗口的误报 | `d9b233c` | `scripts/ci.sh` 全量通过；OSV 4 包无 advisory；SwiftPM 覆盖率 80.48%；托管运行待 remote |
| 2026-10-31 | 4 / R1 | 分离 Core 分页字体接口与 iOS adapter，抽取 ReaderPageView，强化 UI 框架导入门禁并更新 Reader 文档 | `fix(reader): isolate pagination fonts and page view` | Core 747/127、架构 / 文档 / 质量 / 格式检查、iOS Simulator build、Reader UI / 快照 4/4 均通过；Reader UI 拆分继续 |
| 2026-10-31 | 4 / R2 | 抽取共享规则正则与字典快捷路径；将 Core 诊断迁移到 OSLog；以共享 `loadBookList` 合并搜索 / 发现编排；更新规则与 WebBook 当前态文档 | `refactor(engine): harden rule and book-source boundaries` | `AnalyzeRule` 768→761 行、函数 31→35；`WebBook` 724→744 行、函数 19→20；搜索 / 发现重复编排 2→1；R2 定向 51/51、Core 全量 753/129、质量 / 架构 / 格式门禁通过 |
| 2026-10-31 | 4 / R3 | 收敛 Share 收件箱任务文件枚举入口；复核数据库迁移、WAL 快照、Widget 只读、Share 消费与备份失败路径文档 | `refactor(data): unify Share inbox task enumeration` | R3 定向 40/40；Core 全量 753/129；覆盖率 80.69%（8,919/11,054），Data 68.04%；行为仅收敛重复枚举逻辑 |
| 2026-10-31 | 4 / R4 | 按功能域拆分 Phase 3 视图，移除旧文件大小豁免并更新 App UI / WebBook / HTTP 文档锚点 | `refactor(app): split phase3 views by feature` | 7 个新 Module 均低于 800 行；质量、架构、Swift 变更检查与 iOS Simulator build 通过；未改变调用入口和业务语义 |
| 2026-10-31 | 4 / R4 | 抽出替换规则执行器缓存、TTS 视图模型和 Cookie 读取盒，缩短依赖容器并更新 App 壳层 / TTS / 数据 / 解析器锚点 | `refactor(app): split DI support modules` | `Container.swift` 757→521 行；3 个支持 Module 均低于 250 行；Core / App 依赖装配入口保持不变 |
| 2026-10-31 | T1 | 按产品流拆分 UI 测试、移除单文件大小豁免并更新测试文档锚点 | `refactor(test): split UI tests by product flow` | 76 个测试方法保留；11 个文件最大 391 行；`xcodebuild build-for-testing` 在默认签名下通过；启动参数、App Group 与 XCTest 名称保持不变 |
| 2026-10-31 | 5 | 完成完整本地门禁、三次 Core 连续运行、三处实现 mutation 审计与门禁故障注入复核 | `scripts/mutation_smoke.sh`（审计脚本） | Core 753/129；覆盖率 80.69%；UI 70/70；快照 6/6；三处 mutation 均被测试杀死；GitHub-hosted 运行仍因无 remote 未验证 |

## 8. 阶段 1 验收状态

- [x] 五阶段任务、产出和可机械验收条件已列出。
- [x] 非 Tauri 框架证据与 CI / 发布现状已写入 `docs/CI.md`。
- [x] 已登记有文件路径与行数证据的主要热点、架构边界和验证缺口。
- [x] 已为每个拟议业务域批次写明独立回滚方式。
- [x] Git 元数据和 `harnessing` 分支已建立；原始历史不可恢复，当前改造从根基线开始可追溯。
- [ ] 函数圈复杂度、重复率、依赖漏洞与动态性能基线：当前没有可复核测量，列入台账并在门禁工具就绪后补齐。
- [x] D1、D2 已依据当前工作区和项目级 `AGENTS.md` 落实为执行决定，并记录理由。

## 9. 阶段 2 验收状态

- [x] `AGENTS.md` 为 60 行，保留入口、命令、目录地图、不变量与索引指针。
- [x] `docs/index.md` 可通过分类索引到达仓库全部 61 篇 Markdown；Aegis 索引补入两份遗漏记录。
- [x] 抽查 App / Widget 对 Core 的 SwiftPM 依赖、Share 对 inbox 源文件的直接编译、Core Repository 对共享数据库的依赖，均与工程定义和源码一致。
- [x] 对 `00-overview.md`、`06-reader-engine.md`、`16-testing.md` 抽查源码与测试入口；将 Reader 的 ComicFilter 锚点和两个缺路径锚点改为有效路径，并修正过时的分页 adapter 状态描述。
- [x] `python3 -B scripts/check_docs.py` 通过，覆盖 61 篇 Markdown、死链、索引可达性、必需章节、45 天模块复核期限及源码锚点。
- [x] 检查器单测 7/7 通过，注入死链、漏索引文档、缺失必需章节、缺失源码锚点、越界行号、过期模块日期与超长 `AGENTS.md` 均被拦截。

## 10. 阶段 3 验收状态

- [x] `scripts/ci.sh` 于 2026-10-31 完整退出 0：OSV 扫描、文档检查、31 项脚本测试、架构 / 品味检查、SwiftPM build / test / coverage、XcodeGen、iOS Simulator build、70 个确定性 UI 测试和 6 个快照。
- [x] OSV 扫描 `Package.resolved` 中 4 个锁定包，未发现 advisory；该结果是本地扫描时点结果。
- [x] Core 覆盖率为 80.69%（8,919 / 11,054 executable lines），整体和七个关键域均通过下限。
- [x] 结构与品味门禁的故障注入单测覆盖新增依赖边、越层导入、超长文件、非结构化日志、JSON 形状、强制下标解包、重复 helper、可靠性契约、文档失效与覆盖率不足。
- [x] `scripts/install-hooks.sh` 已配置本地 `core.hooksPath`；`git hook run pre-commit` 通过。
- [x] 两个 GitHub Actions workflow 均经本地 YAML 语法解析；本地复用脚本已通过完整 CI。
- [ ] GitHub-hosted 运行：仓库没有 remote，待首次推送后验证；此项不阻止已授权的本地 R1–R4 重构继续推进。

## 11. 阶段 4 / R4 与 T1 当前验收状态

- [x] 数据、迁移、WAL 快照、Widget 只读与 Share 收件箱定向回归通过：40 tests / 4 suites。
- [x] Share 收件箱的宽松读取与严格消费入口共用任务文件枚举和排序逻辑；不改变旧固定文件认领、失败保留和成功后删除语义。
- [x] Core 全量 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --enable-code-coverage --scratch-path .build-r3` 通过：753 tests / 129 suites。
- [x] 覆盖率报告通过：整体 80.69%（8,919/11,054），Data 68.04%，Engine 77.68%，Http 67.37%，Parsers 82.96%，Reader 94.39%，WebBook 85.84%，WebServer 66.11%。
- [x] R3 已完成；Share 收件箱、数据库、扩展与备份文档已按当前实现复核。
- [x] R4 视图切片已完成：`Phase3Views.swift` 降为 1 行说明 stub，7 个功能 Module 均低于 800 行，删除对应文件大小豁免。
- [x] R4 视图切片验证通过：`check_quality.py`、`check_architecture.py`、`lint_changed_swift.py`、`xcodegen generate` 与 iOS Simulator build。
- [x] R4 装配切片已完成：`Container.swift` 由 757 行降为 521 行；执行器缓存、TTS 视图模型、Cookie 读取盒各自拥有独立 Module，依赖解析与启动行为保持不变。
- [x] T1 UI 测试组织已完成：原 1,945 行文件拆为 11 个按产品流文件，76 个 XCTest 方法保留，最大文件 391 行；旧文件大小豁免已删除。
- [x] T1 编译验证通过：`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build-for-testing`，使用默认签名并成功编译 UI / 快照测试 target。
- [x] 阶段 5：`scripts/mutation_smoke.sh` 三处实现 mutation 均被测试检测到；三份 753/129 Core 日志连续通过；架构 / 覆盖率 / 文档门禁故障注入测试与完整本地门禁通过。
