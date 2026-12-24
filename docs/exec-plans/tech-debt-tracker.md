# Harness 技术债台账

> 状态：Harness 收官更新（2026-10-31）；2026-11-06 复核托管边界与剩余缺口；2026-12-22 复核历史重建后的提交哈希与双锁文件扫描口径。只登记有当前仓库证据的问题；未测量项明确标作未知，不推断为通过或失败。
> 维护：每项修复后更新状态、验收证据；行为修复与行为变更必须分开提交。

| ID | 标题 | 位置 | 类别 | 严重度 |
|---|---|---|---|---|
| TD-GOV-001 | 原始 Git 元数据缺失，历史无法恢复；当前 Harness 已建立新本地追溯基线 | 根提交 `d681a9c`（2026-12-22 历史重建后）、分支 `harnessing` | 依赖 / 流程 | P0 |
| TD-GOV-002 | 生成物与本地状态缺少忽略规则 | `.gitignore`；`project.yml:1` 说明工程由 XcodeGen 生成 | 流程 | P1 |
| TD-ARCH-001 | Core 禁止 UI 框架导入；分页字体通过 CoreText 接口由 App 注入 | `Sources/LegadoCore/Reader/PageLayoutEngine.swift:1-21`；`App/Views/Reader/ReaderPaginationFontAdapter.swift:1-32` | 架构 | P1 |
| TD-SIZE-001 | 阅读器 UI 文件超过 800 行上限 | R1 前 `ReaderView.swift` 1,333 行、`ReaderContainerView.swift` 1,086 行；R1 后分别为 782、797 行 | 复杂度 | P1 |
| TD-SIZE-002 | 大型视图与依赖容器集中多项职责 | `App/Views/Phase3Views.swift:1`（已降为 1 行）；7 个视图 Module（36–430 行）；`App/DI/Container.swift:1`（521 行）及 3 个 DI 支持 Module（15–203 行） | 复杂度 | P1 |
| TD-SIZE-003 | UI 测试集中在单个大型文件，维护与场景隔离成本高 | `Tests/LegadoUITests/`（T1 后 11 个文件，最大 391 行） | 测试 / 复杂度 | P1 |
| TD-SIZE-004 | 规则解析与 WebBook 编排是高行为风险的大型模块 | `Sources/LegadoCore/Engine/AnalyzeRule.swift:1`（761 行）；`Sources/LegadoCore/WebBook/WebBook.swift:1`（744 行） | 复杂度 | P1 |
| TD-TEST-001 | iOS Core 测试 bundle 未纳入 Xcode scheme；SwiftPM 已指定为唯一 Core 测试入口 | `project.yml:193`、`scripts/ci.sh` | 测试 | P2 |
| TD-TEST-002 | 外网书源与真机 / 系统集成场景无法作为稳定本地门禁 | `docs/client_doc/16-testing.md:6`（测试边界说明）；`docs/release-checklist.md` | 测试 | P1 |
| TD-TEST-003 | 文件管理 UI 用例依赖 Documents 累积状态，列表懒加载时找不到种子文件 | `Tests/LegadoUITests/LegadoUITestsEnglishAndOnboarding.swift:321` | 测试 | P2 |
| TD-TEST-004 | 阅读器翻页动画用例依赖设置面板关闭后的 chrome 可见性 | `Tests/LegadoUITests/LegadoUITestsReaderRegression.swift:169` | 测试 | P2 |
| TD-CI-001 | GitHub-hosted 工作流验证与账户配额边界 | `.github/workflows/`；托管 CI run 41280797250 通过；失败 run 41283233494 为账户计费限制 | 流程 | P1 |
| TD-SEC-001 | 依赖扫描托管验证 | `scripts/security_scan.sh`、`.github/workflows/dependency-security.yml`；托管扫描 run 41269697385 / 41269934569 通过 | 安全 / 依赖 | P2 |
| TD-DOC-001 | Core 边界与测试现状文档需要统一并更新日期 | README、架构地图、Reader / 测试模块文档与检查器 | 文档 | P1 |
| TD-METRIC-001 | 函数复杂度、重复率、深嵌套和动态性能没有统一基线 | 全仓；当前仅完成 Swift 文件行数盘点 | 复杂度 / 性能 | P2 |
| TD-AI-001 | 每周文档任务只检查漂移，尚未自动生成治理 PR | `.github/workflows/docs-gardening.yml` | 流程 / 自动化 | P2 |

## 条目详情

### TD-GOV-001 — 缺少 Git 元数据

- **证据：** 初始化前仓库根及上级没有 legado-ios `.git`；当前分支为 `harnessing`；2026-12-22 历史重建后根提交为 `d681a9c`（原始导入根 `4e9a85d` 已不可解析）。
- **修复建议：** 原始历史没有可恢复副本；保留本地导入基线并从本次 Harness 变更开始逐提交追溯。不配置未经确认的 remote。
- **业务行为影响：** 无。
- **关联批次：** G0。
- **验收方式：** `git status` 正常；分支为 `harnessing`；根基线及后续每个改造提交可查；无 remote 被擅自添加。
- **状态：** 已完成（原始历史不可恢复）。

### TD-GOV-002 — 缺少生成物忽略规则

- **证据：** `.gitignore` 覆盖 `.build`、`.build-xcode`、`.swiftpm/xcode`、`.engram`、`Legado.xcodeproj`、`prompt-history.txt`、Python bytecode 等生成或本地状态；`git check-ignore -v` 已验证项目生成物与本地状态命中。
- **修复建议：** 维护忽略规则时只排除本地产物和凭据，不忽略源码、测试、规则文档或快照基线。
- **业务行为影响：** 无。
- **关联批次：** G0。
- **验收方式：** `git check-ignore -v` 命中生成工程、两类构建目录、Engram 缓存、Xcode 用户状态与 prompt 记录；`git ls-files` 包含源码、测试和文档。
- **状态：** 已完成。

### TD-ARCH-001 — Core 与平台 UI 框架边界冲突

- **证据：** `PageLayoutEngine.swift:1-2` 只导入 CoreText / Foundation；`ReaderPaginationFont` 提供 CoreText 字体及行高接口，App adapter 构造 UIKit 字体（`PageLayoutEngine.swift:4-21`、`ReaderPaginationFontAdapter.swift:1-32`）。架构门禁把 UIKit / SwiftUI / AppKit 作为 Core 禁止导入项（`scripts/check_architecture.py:23-29`）。
- **修复建议：** 已完成 CoreText 分页接口、Core 默认字体和 iOS adapter；保持分页基线测试与架构故障注入测试作为回归保护。
- **业务行为影响：** 预期无；若移动测量实现，分页结果必须保持一致。
- **关联批次：** D1、R1。
- **验收方式：** `ARCHITECTURE.md` 与 AGENTS 约束只保留一个明确口径；架构结构测试允许 / 拒绝目标 import；分页回归测试通过。
- **状态：** 已完成（R1；Core 全量测试、架构门禁、iOS Simulator 构建及 Reader 定向 UI / 快照均通过）。

### TD-SIZE-001 — 阅读器 UI 文件过大

- **证据：** R1 前 `ReaderView.swift` 1,333 行、`ReaderContainerView.swift` 1,086 行；R1 后分别为 782、797 行。Reader 设置、目录 / 书签、滚动正文、底栏 / 菜单、加载态、覆盖翻页、下载提示与音量键观察器已提取为独立视图 / 类型；Reader 文件豁免已删除，`scripts/check_quality.py` 通过。
- **修复建议：** 已完成 R1 拆分；维持文件上限门禁。函数复杂度、分支与嵌套深度的全域指标仍由 TD-METRIC-001 跟踪。
- **业务行为影响：** 无；保持分页、翻页、进度、手势和 TTS 行为。
- **关联批次：** R1。
- **验收方式：** `ReaderView.swift` 与 `ReaderContainerView.swift` 均低于 800 行且无豁免；Core 全量测试、相关 Reader UI / 快照与完整本地 CI 通过。
- **状态：** 已完成（`scripts/ci.sh` 通过，753 / 129 Core 测试；确定性 UI 70/70 与快照 6/6 通过）。

### TD-SIZE-002 — 视图与 DI 文件职责集中

- **证据：** R4 视图切片后 `Phase3Views.swift` 为 1 行说明 stub；`FullTextSearchView.swift` 126 行、`WebBrowserView.swift` 430 行、`BookSourceDebugView.swift` 84 行、`SourceLoginView.swift` 338 行、`ConfigSettingsView.swift` 314 行、`FileManageView.swift` 88 行、`WelcomeView.swift` 36 行。装配切片后 `Container.swift` 为 521 行，`ReplaceRuleExecutorStore.swift` 38 行、`TtsViewModel.swift` 203 行、`CookieProviderBox.swift` 15 行。
- **修复建议：** 已按视图域和服务生命周期切分 Phase 3 与 DI 支持 Module；后续只在出现独立行为边界时继续拆分，不改变依赖装配行为。
- **业务行为影响：** 无。
- **关联批次：** R4。
- **验收方式：** 依赖解析和启动相关测试通过；文件指标下降；App build 成功。
- **状态：** 已完成（R4；视图、执行器缓存、TTS 和 Cookie 支持 Module 均已拆分）。

### TD-SIZE-003 — UI 测试集中于大型文件

- **证据：** T1 将原 `LegadoUITests.swift` 的 1,945 行拆为 `Tests/LegadoUITests/` 下 11 个按产品流组织的文件，最大文件 391 行；当前 Xcode target 仍递归包含该目录，76 个 `func test…` 方法可枚举。
- **修复建议：** T1 按书架、导入、阅读器、WebDAV、Share 等场景拆测试文件，先维持用例语义和启动约定。
- **业务行为影响：** 无。
- **关联批次：** T1。
- **验收方式：** 用例数与运行结果不丢失；相关分组可独立筛选；模拟器签名 / App Group 约束仍有效；`build-for-testing` 编译通过。
- **状态：** 已完成（T1；保留默认签名与 `group.io.legado.app` entitlement 约束）。

### TD-SIZE-004 — 规则解析与 WebBook 编排热点

- **证据：** R2 前 `AnalyzeRule.swift` 768 行、31 个函数；`WebBook.swift` 724 行、19 个函数。R2 后分别为 761 行、35 个函数和 744 行、20 个函数；搜索 / 发现的重复编排从 2 处收敛为共享 `loadBookList` 1 处，固定规则正则从 8 个局部构造收敛为 `SourceRulePatterns` 1 个入口。行数受格式化与共享辅助类型影响，不能单独作为复杂度结论。
- **修复建议：** 已完成 R2 的稳定边界拆分与兼容性加固；后续只在有独立行为边界时继续拆分，并用真实规则 fixture 对拍。
- **业务行为影响：** 无；任何兼容性缺陷另开 bug 条目。
- **关联批次：** R2。
- **验收方式：** 规则解析、默认书源回归、详情重定向、搜索聚合测试通过；复杂度与重复指标改善。
- **状态：** R2 已完成；大型文件和函数级复杂度仍由 TD-METRIC-001 跟踪。

### TD-TEST-001 — Core 测试入口统一使用 SwiftPM

- **证据：** `project.yml:193` 明确说明 iOS `LegadoCoreTests` bundle 有 GRDB / ZIPFoundation 链接问题并暂不进入 scheme；`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` 可运行 Core 测试，本轮 753 / 129 通过。
- **修复建议：** 保留 SwiftPM `swift test` 作为 Core 唯一测试入口；将结构、质量和覆盖率检查接入统一 CI。Xcode scheme 继续负责 App、Widget、Share 与 UI / 快照构建。
- **业务行为影响：** 无。
- **关联批次：** Q1、T1。
- **验收方式：** Core 测试入口在 `docs/CI.md` 和本地门禁中唯一、可复现；若恢复 Xcode target，则完整 scheme 构建与测试成功。
- **状态：** 已接受（阶段 3；统一入口已由 `scripts/ci.sh` 执行，Xcode Core test bundle 不再作为当前验收要求）。

### TD-TEST-002 — 网络与设备验证边界

- **证据：** `scripts/ci.sh` 覆盖 Core 测试、通用 iOS Simulator build、确定性 UI 与快照测试；真机音频、后台任务、系统 Share 面板和真实外网书源仍需对应设备 / 系统环境。
- **修复建议：** 将确定性测试纳入常规门禁；外网和真机项作为独立验收矩阵，记录环境、用例及失败归属。
- **里程碑：** 每个发布候选提交前，按 `docs/release-checklist.md` 在可用签名设备、系统集成和真实书源环境中完成对应清单，并登记结果。
- **业务行为影响：** 无。
- **关联批次：** Q1、T1。
- **验收方式：** 门禁清楚区分离线 / 外网 / 真机层；离线主门禁不依赖不可控书源镜像；发布前设备清单有结果记录。
- **状态：** 待处理。

### TD-TEST-003 — 文件管理 UI 用例依赖 Documents 累积状态

- **证据：** 2026-11-06 完整本地门禁（`scripts/ci.sh --skip-security-scan`）在 `Tests/LegadoUITests/LegadoUITestsEnglishAndOnboarding.swift:325` 失败：`种子文件未显示`。模拟器 Documents 已累积 25 个文件（多轮测试留下的备份与 `uitest.txt`），SwiftUI List 懒加载使折叠区外的种子文件不在无障碍树；卸载 App 清空容器后同一用例通过，确认与产品代码无关。
- **修复建议：** 用例改用既有 `scrollUntilFound` 滚动查找种子文件；不改变文件列表排序或产品行为。
- **业务行为影响：** 无；只调整测试定位方式。
- **关联批次：** T1 之后的门禁稳定性。
- **验收方式：** 在 Documents 预置 30 个额外文件后运行 `testFileManage` 通过；完整本地门禁复跑通过。
- **状态：** 已完成（2026-11-06）；累积 31 个文件的场景通过。

### TD-TEST-004 — 阅读器翻页动画用例依赖 chrome 可见性

- **证据：** 2026-11-06 完整本地门禁第二次运行中 `testReaderCoverPageMode` 与 `testReaderNoAnimationPageMode` 均失败（`覆盖模式下右区点击未翻页` / `无动画模式下右区点击未翻页`），同日第一次运行两用例通过。设置面板关闭后 chrome 可见性不稳定：`ReaderView.handleTap` 在 `showChrome` 为真时先收起 chrome 并返回，测试盲点中区后右区点击会被吞掉。
- **修复建议：** 用例仅在 `Aa` 按钮存在（chrome 展开）时点中区收起，并等待其消失后再取正文基线；不改变阅读器点击语义。
- **业务行为影响：** 无；只调整测试定位方式。
- **关联批次：** T1 之后的门禁稳定性。
- **验收方式：** 两个用例连续两轮通过（本轮实测）；完整本地门禁复跑通过。
- **状态：** 已完成（2026-11-06）。

### TD-CI-001 — GitHub-hosted 工作流待验证

- **证据：** `.github/workflows/ci.yml` 与 `dependency-security.yml`、本地脚本及 hooks 已建立；2026-11-01 将分支推送到 GitHub 仓库 `likangjie110/legado-ios` 后，托管 CI 与 Dependency security 均实际运行。托管 CI 暴露并修复了五类仅在托管环境出现的问题：locale 相关排序断言、SwiftPM 覆盖率报告路径差异、en_US runner 下 UI 测试语言回退、元素树遍历竞态、滚动模式阅读器识别；代码版本 `8846c89`（原 `3321335`）的 CI run 41280797250 通过（37m1s），Dependency security 连续成功。随后仅文档变更的提交 `fd077d0`（原 `b81bac3`）触发的 CI 与 Dependency security 在 1–4 秒内失败且 job 0 steps、无日志，判断为 GitHub 账户 Actions 配额/计费限制而非代码问题；待配额恢复后重跑该提交。
- **修复建议：** 后续推送继续观察托管运行；新增工作流或平台行为变化时按 run 结果修正。
- **里程碑：** 已记录质量与依赖安全 workflow 的运行结果，并同步 `docs/QUALITY_SCORE.md`。
- **业务行为影响：** 无；修复集中在校验脚本、测试基线与 CI 配置。
- **关联批次：** Q1。
- **验收方式：** 本地 `scripts/ci.sh` 全量成功；托管 CI 与 Dependency security 均成功；故障注入单测拦截越层依赖、死链、超限文件并输出修复提示。
- **状态：** 已完成（2026-11-01）；托管 CI 与依赖扫描均有成功运行证据。2026-11-06 复核：`fd077d0` 与 `033cda8`（原 `b81bac3`、`96e605f`）的失败 run（如 41283233494、41283348837）均在 job 启动前终止，GitHub 注解为账户支付失败或 spending limit，确认属计费限制而非代码问题。同日推送 `596dce9`（原 `e300fa0`）后新触发的 run 42242755709、42242755985 仍以 3 秒失败且注解一致。2026-11-06 推送 `d783d20`（原 `3769aad`）的 CI run 42242899055 则排队 15 分钟后以「The job was not acquired by Runner of type hosted even after multiple attempts」取消（attempt 2 重试同样如此），同推送的 Dependency security run 42242899421 仍在启动前因账户支付 / spending limit 失败；账单与 runner 容量两种表现都阻止托管验证，账单恢复后需重跑重建历史对应的最新提交及其后推送（2026-12-22 远端头为 `7b8cc03`）。

### TD-SEC-001 — 依赖扫描托管结果待观察

- **证据：** 本地 OSV Scanner 扫描 `Package.resolved` 的 4 个 SwiftPM 锁定包与 `XcodePackages/Package.resolved` 的 8 个锁定包（2026-12-22 双锁文件复扫），未发现 advisory；托管 PR 差异扫描、push、每周排程和手动 workflow 已配置。2026-11-01 首次推送 `harnessing` 后，Dependency security 工作流在 GitHub 托管 runner 上两次执行成功（run 41269697385、41269934569），全量扫描未发现 advisory。
- **修复建议：** 托管扫描已建立基线；新依赖或 advisory 出现时按 PR/排程结果评估升级与兼容性。
- **业务行为影响：** 仅审计无行为影响；依赖升级须单独验证解析、备份和数据库行为。
- **关联批次：** Q1；如发现漏洞，按实际风险另立修复项。
- **验收方式：** 依赖清单与漏洞报告可复现；未处理项含严重度、影响版本与处置理由。
- **状态：** 已完成（2026-11-01）；本地与托管扫描均无 advisory。

### TD-DOC-001 — 架构与测试文档口径漂移

- **证据：** README、架构总览、Reader 引擎 / UI、测试与质量门禁说明现与分页字体注入、全书页码映射及 App 适配器一致；2026-11-01 Core 为 818 / 141、覆盖率 81.42%；`docs/index.md` 与模块索引连接当前文档树，文档检查器验证全部 62 篇 Markdown、源码锚点和 45 天模块复核期限。
- **修复建议：** 已完成入口、架构地图、文档索引和本轮抽查文档的口径对齐；新文档持续按检查器反馈更新链接、锚点和复核日期。
- **业务行为影响：** 无。
- **关联批次：** D1。
- **验收方式：** 对齐后的陈述与源码一致；索引和行号检查通过；测试日期与引用日志一致。
- **状态：** 已完成并持续维护（阶段 2 建立基线；阶段 4 / R1 更新分页边界与测试实测；2026-11-01 文档检查覆盖 62 篇 Markdown 通过；`scripts/tests` 73/73 通过）。

### TD-METRIC-001 — 复杂度、重复与性能基线缺失

- **证据：** `scripts/check_metrics.py` 与 `scripts/metrics-baseline.json`（2026-11-01 实测：330 个 Swift 文件、2,569 个函数，最长函数 175 行、最高近似复杂度 73，跨文件 5 行重复窗口 55/3,244 = 1.70%），超阈值项逐条登记在 `scripts/metrics-exemptions.json` 并带到期日；`Tests/LegadoCoreTests/PerformanceBudgetTests.swift` 为分页、规则解析与繁简转换设确定性预算（实测约 150 ms / 190–200 ms / 7–9 ms，预算 2 s / 2 s / 100 ms）。
- **修复建议：** 新增或改动函数时跑 `python3 -B scripts/check_metrics.py`；拆分超限函数或按原因/到期日登记豁免；预算只用于捕捉数量级回归，不放宽到失去意义。
- **业务行为影响：** 无。
- **关联批次：** Q1，之后按 R1-R4 排序。
- **验收方式：** 同一工具可重跑并产生基线报告；注入超长函数、高复杂度、跨文件重复、过期/增长/漂移豁免均被拒绝（`scripts/tests/test_metrics.py`）。
- **状态：** 已完成（2026-11-01）；基线为实测值，`--write-baseline` 拒绝无评审地抬高重复预算。

### TD-AI-001 — 定期文档维护未自动生成治理 PR

- **证据：** `.github/workflows/docs-gardening.yml` 每周与手动运行文档检查；漂移时由 `scripts/docs_drift_report.py` 生成报告，推送到固定 `docs/drift-report` 分支并创建/更新 **draft** PR（`contents: write`、`pull-requests: write`）。工作流只新增报告文件，不改源码或文档内容；同内容重复运行不产生新提交/PR。2026-11-06 复核：远端 `origin` 已配置，但 `gh workflow list` 只列出默认分支上的 CI 与 Dependency security；`gh workflow run docs-gardening.yml --ref harnessing` 返回 HTTP 404「workflow not found on the default branch」，且 `schedule` 只在默认分支运行，因此托管验证仍不可达。`origin/main` 是旧发布历史，与 `harnessing` 无共同祖先（31 个提交不在 main），合并或切换默认分支属于维护者决策。2026-12-23 默认分支已由 `main` 切换为 `harnessing`，`docs-gardening` 现可由 `workflow_dispatch` 与每周排程运行；2026-12-24 手动触发 run 51606763337：checkout、检查器单测、漂移报告生成与 `docs/drift-report` 分支推送（`921ec18`）成功，漂移条目为 `docs/client_doc/16-testing.md` 复核日期过期（46 天）；draft PR 步骤失败，GitHub 报「GitHub Actions is not permitted to create or approve pull requests (createPullRequest)」，`actions/permissions/workflow` 返回 `default_workflow_permissions=read`、`can_approve_pull_request_reviews=false`。开启仓库设置 `can_approve_pull_request_reviews=true`（保持 `default_workflow_permissions=read`）并清理首次运行留下的报告分支后重跑 run 51614382384：checkout、检查器单测、漂移报告生成、`docs/drift-report` 推送（`a2820ed`）与创建 draft PR #1 全部成功，仅「Fail the run while drift remains」因 `16-testing.md` 漂移仍在按设计失败；PR 更新（`gh pr edit`）与首轮每周排程运行尚未验证。2026-12-24 复核 `docs/client_doc/16-testing.md` 并更新复核日期，漂移清除；无漂移 run 51614922042 成功（5s，跳过报告/PR 步骤），同日关闭 draft PR #1 并删除 `docs/drift-report` 分支。同日进一步验证 PR 更新路径：临时回退 `docs/client_doc/05-parsers.md` 复核日期运行 51616363843 创建 draft PR #2；再调整日期改变报告运行 51616554321，同一 PR #2 被 `gh pr edit` 更新（`updatedAt` 15:37:20Z→15:38:24Z，过期 357→356 天）；还原日期后 run 51616700241 无漂移成功，PR #2 已关闭、`docs/drift-report` 分支已删除（临时验证提交已清理出分支历史）。
- **修复建议：** 默认分支与 Actions PR 权限均已就绪，draft PR 创建与更新路径均已托管验证（run 51614382384 → PR #1；51616363843 创建 PR #2、51616554321 更新同一 PR 后清理）；剩余验证为首轮每周排程（`16-testing.md` 已于 2026-12-24 复核并更新日期，漂移清除；draft PR #1/#2 已关闭，`docs/drift-report` 分支已删除）。随后评估是否引入托管 agent 做范围受限的自动修复。
- **里程碑：** 默认分支切换与 Actions PR 权限就绪（2026-12-23/24）；draft PR 创建与更新路径已托管验证（2026-12-24）；首轮每周排程待后续运行验证；自动修改文档仍需单独的审查与凭据策略。
- **业务行为影响：** 无；报告分支不含文档修正。
- **关联批次：** Harness 后续治理。
- **验收方式：** 本地注入漂移后 `python3 -B scripts/docs_drift_report.py --dry-run` 产出报告且退出码为 1；单测覆盖报告渲染、转义、无漂移不产出与 workflow 契约；托管运行已验证报告生成、远端分支推送、draft PR 创建与更新（51614382384 → PR #1；51616363843 创建 PR #2、51616554321 更新 PR #2；51616700241 无漂移成功）；每周排程路径待后续运行验证。
- **状态：** 本地实现完成（2026-11-01）；默认分支切到 `harnessing`（2026-12-23）并开启 Actions PR 权限；托管验证通过 draft PR 创建与更新路径（2026-12-24，run 51614382384 → PR #1；51616363843 创建 PR #2、51616554321 更新同一 PR 后清理），`16-testing.md` 已于 2026-12-24 复核并更新日期（漂移清除）；首轮每周排程待后续运行验证。
