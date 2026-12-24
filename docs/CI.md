# CI 配置决定

## 1. 框架判定

- 判定结果：**其他类型：原生 iOS（SwiftPM + XcodeGen），非 Tauri**。
- 判定证据：根目录有 `Package.swift`、`project.yml`；没有 `package.json`、`src-tauri/` 或 `src-tauri/tauri.conf.json`。
- 判定日期：2026-10-31。
- 依据规则：[`Harness migration archive` §3.2–§3.4](exec-plans/completed/harness-2026-10-31.md)。

## 2. 现有 CI 现状

| 文件 | 触发条件 | 覆盖平台 | 是否自动发布 | 备注 |
|---|---|---|---|---|
| `.github/workflows/ci.yml` | push、pull request、手动 | GitHub `macos-26` | 否 | 运行 `scripts/ci.sh --skip-security-scan`；依赖审计由独立 workflow 覆盖 |
| `.github/workflows/dependency-security.yml` | pull request、push、每周一、手动 | GitHub-hosted reusable workflow | 否 | PR 差异扫描；push、排程与手动触发全仓扫描 |
| `.github/workflows/docs-gardening.yml` | 每周一、手动 | GitHub `ubuntu-24.04` | 否（只开 draft PR） | 权限 `contents: write`、`pull-requests: write`；检查文档链接、索引、源码锚点、新鲜度并运行门禁单测，发现漂移时在固定分支 `docs/drift-report` 生成报告并创建或更新 draft PR，不改动文档与源码 |
| `scripts/hooks/pre-commit` | 本地提交前 | 本机 Python 与 Xcode 工具链 | 否 | 文档、架构、质量、门禁单测和改动 Swift 格式 |
| `scripts/hooks/commit-msg` | 本地提交信息生成时 | 本机 Python | 否 | 检查 Conventional Commits 标题、正文、验证说明与测试状态标记 |
| `scripts/hooks/pre-push` | 本地推送前 | 本机完整工具链、OSV Scanner 或 Docker | 否 | 执行 `scripts/ci.sh` 完整门禁 |
| `scripts/check_docs.py` | pre-commit、CI | Python 标准库 | 否 | Markdown 链接、索引可达性、必需章节与源码行号锚点；模块文档复核日期以 `WARNING` 输出，不阻塞提交 / CI |
| `scripts/docs_drift_report.py` | 每周文档任务、手动 | Python 标准库 | 否 | 复用 `check_docs.lint`（含模块文档新鲜度）的结果渲染 Markdown 漂移报告；`--dry-run` 只写 stdout，`--output` 落盘；无漂移时不产出报告并以 0 退出 |
| `scripts/check_architecture.py`、`check_quality.py`、`lint_changed_swift.py` | pre-commit、完整本地 CI、GitHub CI | Python、选定 Xcode 工具链 | 否 | Xcode target 边界、Core UI 框架边界、T1–T8 品味规则与改动格式 |
| `scripts/check_coverage.py` | 完整本地 CI、GitHub CI | Python、SwiftPM 覆盖率报告 | 否 | 整体 / 关键域覆盖率门限 |
| `scripts/check_metrics.py` | pre-push、完整本地 CI、GitHub CI | Python | 否 | 函数长度、近似圈复杂度、跨文件重复与指标豁免 |

当前本地 Git 仓库位于 `harnessing` 分支，根提交 `d681a9c`（2026-12-22 历史重建后；原导入根 `4e9a85d` 已不可解析）导入现有工作区；2026-11-01 已配置 GitHub remote `likangjie110/legado-ios`，原始历史不可恢复。CI 与 Dependency security 已有托管运行证据；默认分支已于 2026-12-23 切换为 `harnessing`，`docs-gardening` 可用 `workflow_dispatch` / 每周排程运行，2026-12-24 首次手动运行 51606763337 验证了报告生成与 `docs/drift-report` 分支推送；开启仓库 Actions PR 权限后重跑 51614382384，成功创建 draft PR #1，workflow 因 `docs/client_doc/16-testing.md` 复核日期过期（漂移仍在）按设计失败。以上 workflow / hook 结论同时依据当前文件扫描与版本库状态。

## 3. 发布链路

- `docs/release.md` 记录手动 TestFlight 准备：生成 Xcode 工程、配置开发者签名、归档、导出 `.ipa` 并上传。
- 未发现自动构建、自动签名或自动发布配置。Apple Developer 账号与签名条件需由维护者提供。
- 项目为非 Tauri；按规则 §3.4，Tauri 多平台打包和 Release workflow 不适用。本阶段只记录现状，不创建 workflow 或作 CI 托管平台决定。

## 4. 交互确认记录

Tauri 项目专属的“是否生成 GitHub CI / 目标平台 / Release 直接发布或 draft”三问不适用。未把当前缺少 workflow 解释成用户拒绝基础 CI。

| 问题 | 用户回答 | 时间 |
|---|---|---|
| 是否生成 Tauri GitHub 打包 / Release workflow | 不适用：非 Tauri | 2026-10-31 |
| 非 Tauri GitHub Actions 基础质量与依赖检查 | 添加 GitHub Actions；仅覆盖质量门禁与依赖安全扫描 | 2026-10-31 |

## 5. 当前可复现的本地验证

- 完整本地门禁：`scripts/ci.sh`。
- Core：`swift build --disable-automatic-resolution --scratch-path .build-harness`、`swift test --disable-automatic-resolution --enable-code-coverage --scratch-path .build-harness`、`python3 -B scripts/check_coverage.py`；`scripts/ci.sh` 在构建前后用 `git diff --quiet HEAD -- Package.resolved XcodePackages/Package.resolved` 守卫锁文件。
- iOS 工程：`xcodegen generate` 后运行 `xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' -derivedDataPath .build-harness/DerivedData -disableAutomaticPackageResolution -onlyUsePackageVersionsFromResolvedFile build`。`project.yml` 的 `postGenCommand` 会把提交的 `XcodePackages/Package.resolved` 复制到生成工程的 `Legado.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`，Xcode 因此不再改写根目录 `Package.resolved`；`scripts/ci.sh` 在构建与测试后校验根锁文件、`XcodePackages/Package.resolved` 与生成的 workspace 锁文件一致且未被改写。
- Xcode 锁文件更新：修改 SwiftPM 依赖后运行 `swift package resolve`；需要刷新 Xcode 依赖时，删除生成的 workspace `Package.resolved` 后运行 `xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' -derivedDataPath .build-harness/DerivedData -resolvePackageDependencies`，把根 `Package.resolved` 复制到 `XcodePackages/Package.resolved`，再运行 `swift package resolve` 还原 SwiftPM 锁文件并提交两个锁文件。
- 文档：`python3 scripts/check_docs.py`（结构性错误以非零退出，模块文档复核日期过期只输出 `WARNING`）、`python3 -m unittest discover -s scripts/tests`。
- 架构与品味规则：`python3 scripts/check_architecture.py`、`python3 scripts/check_quality.py`、`python3 scripts/check_metrics.py`、`python3 scripts/lint_changed_swift.py`。
- 依赖漏洞：`scripts/security_scan.sh`；使用本机 `osv-scanner` 或 Docker 中固定版本 OSV Scanner。
- 本地钩子：`scripts/install-hooks.sh`。
- UI / 快照测试使用 Xcode 与 iOS Simulator，并保留默认签名和 App Group entitlement；不要设置 `CODE_SIGNING_ALLOWED=NO`。默认 `scripts/ci.sh` 只跑 76 个确定性 UI 用例并跳过快照；固定渲染 Xcode/iOS 环境用 `scripts/ci.sh --snapshots` 单独运行 6 个快照。
- 若 `xcode-select` 指向 CommandLineTools，完整门禁会优先选用 `/Applications/Xcode.app`，或提示设置 `DEVELOPER_DIR`。
- 2026-11-08 复验（未跑完整门禁）：`swift build --disable-automatic-resolution --scratch-path .build-harness` 成功（49.30 秒）；`swift test --disable-automatic-resolution --enable-code-coverage --scratch-path .build-harness` 在 Xcode 工具链下 **818 tests / 141 suites 全通过**，覆盖率 **81.49%**（9,419 / 11,558），构建与测试前后 `Package.resolved` 均未改写；`scripts/ci.sh --snapshots` 路径未在本轮执行。
- 阶段 3–5 最新完整本地门禁（2026-11-01）为 **818 tests / 141 suites**、9,393 / 11,536 行（81.42%）；整体及 Data / Engine / Http / Media / Parsers / Reader / Tts / WebBook / WebServer 域下限通过。OSV 扫描 4 个锁定包、未发现 advisory；iOS Simulator 通用 build 成功；本地确定性 UI 76/76 通过，快照 6/6 在固定渲染环境单独执行通过（2026-11-06 复验 6/6；默认 `scripts/ci.sh` 跳过 `LegadoSnapshotTests`，固定渲染环境用 `scripts/ci.sh --snapshots` 运行）。托管 CI 运行 76 个确定性 UI 用例并同样跳过 `LegadoSnapshotTests`（runner 字体渲染与本地基线不一致），另有 6 个外网书源用例按门禁约定跳过，真机测试未运行。

## 6. 当前 CI 决策

按用户于 2026-10-31 的决定添加 GitHub Actions，范围为质量门禁、依赖漏洞扫描和定期文档新鲜度检查。项目为原生 iOS / SwiftPM + XcodeGen，因此不生成 Tauri 多平台打包、Release 或自动发布 workflow。模块文档复核日期过期在 pre-commit、`scripts/ci.sh` 与 GitHub CI 中仅输出 `WARNING`，不阻断提交或构建；由每周 `docs-gardening` 将其写入漂移报告并创建 draft PR。

触发条件、权限、Action SHA、门禁含义与修复指引见 [`quality-gates.md`](quality-gates.md)。仓库已于 2026-11-01 配置 GitHub remote，CI 与 Dependency security 有托管成功运行；默认分支已于 2026-12-23 切换为 `harnessing`；2026-12-24 手动 run 51614382384 已验证 `docs-gardening` 的托管 draft PR 路径（PR #1），详见下。

### 每周文档漂移报告（draft PR 试点）

- 触发：`schedule` 每周一 08:29 UTC 与 `workflow_dispatch`；并发组 `docs-gardening` 串行执行，避免两次运行同时改写报告分支。签出固定使用 `ref: github.event.repository.default_branch`，手动触发也以默认分支为基准。
- 权限：只用 `contents: write` 与 `pull-requests: write`，不额外声明其他权限。
- 产物：先在 `$RUNNER_TEMP` 生成报告，只把 `.github/docs-drift/report.md` 写入固定分支 `docs/drift-report`，并在 draft PR 正文内嵌报告全文与复核要求。报告含生成日期、`scripts/check_docs.py` 源码指纹、仓库提交、失败项表格与逐条修复建议，由 `scripts/docs_drift_report.py` 的纯函数渲染，CLI 只负责采集与落盘。
- 幂等：分支上的报告与本轮输出逐字节相同时跳过提交、推送与 PR 更新，只写 step summary；同一漂移复用同一个 draft PR（按 `docs/drift-report` 查已有 PR，命中则更新正文，否则新建 draft），不会重复开 PR；无漂移时不生成报告文件、不改动分支与 PR，任务以退出码 0 结束。
- 边界：本任务只报告、不自动改文档。提交前用 `git diff --cached --name-only` 校验暂存区只含报告文件，出现其他路径立即失败；draft 状态与正文复核要求把修正留给维护者，修复提交走正常分支。
- 本地 dry-run：`python3 -B scripts/docs_drift_report.py --dry-run` 只把报告写到 stdout、不落盘，`--output <path>` 落盘；退出码 0 表示无漂移、1 表示有漂移、2 表示参数或采集错误。注入漂移的验证方式是从 `git archive HEAD` 解出临时副本、改坏其中一个链接后运行，真实仓库不受影响。
- 托管验证现状（2026-11-01；2026-12-24 更新）：仓库已配置 GitHub remote `likangjie110/legado-ios` 并推送 `harnessing`；CI 与 Dependency security 已在 GitHub runner 实际运行，托管暴露并修复了排序 locale、覆盖率报告路径、UI 测试语言与元素树竞态等仅托管环境出现的问题。代码版本 `8846c89`（原 `3321335`）的 CI run 41280797250 通过；随后仅文档变更的提交 `fd077d0`（原 `b81bac3`）触发的运行在 1–4 秒内失败且无 job steps/日志，判断为账户 Actions 配额/计费限制，待恢复后重跑。2026-11-06 复核：`gh workflow list` 只列出默认分支上的 CI 与 Dependency security；`gh workflow run docs-gardening.yml --ref harnessing` 返回 HTTP 404「workflow not found on the default branch」；失败 run（如 41283233494、41283348837，以及当日推送 `596dce9`（原 `e300fa0`）触发的 42242755709、42242755985）的注解为账户支付失败或 spending limit，与计费判断一致。2026-11-06 推送 `d783d20`（原 `3769aad`）后，CI run 42242899055 排队 15 分钟后以「The job was not acquired by Runner of type hosted even after multiple attempts」取消，重试同样如此；同推送的 Dependency security run 42242899421 仍是计费失败。`docs-gardening` 的 `workflow_dispatch` 仍要求 workflow 位于默认分支（`main` 目前是旧发布历史，尚未合并 `harnessing`），因此 draft PR 路径尚未托管触发；分支保护是否允许 Actions 推送 `docs/drift-report` 也待该 workflow 进入默认分支后确认。文档检查器的行内代码盲区已于 2026-11-01 修复：行内代码替换为等长空白，链接文字为行内代码时仍参与断链检查，行内代码里的示例链接不误报（`scripts/tests/test_check_docs.py`）。2026-12-23 默认分支由 `main` 切换为 `harnessing`，`docs-gardening` 出现在 `gh workflow list`；2026-12-24 手动触发 run 51606763337：checkout、检查器单测、漂移报告生成与 `docs/drift-report` 分支推送（commit `921ec18`）成功，检测到 `docs/client_doc/16-testing.md` 复核日期过期（46 天）；draft PR 步骤失败于「GitHub Actions is not permitted to create or approve pull requests（createPullRequest）」，仓库 `can_approve_pull_request_reviews=false`。开启该设置（保持 `default_workflow_permissions=read`）并清理报告分支后重跑 run 51614382384：全部步骤（含 `docs/drift-report` 推送 `a2820ed` 与创建 draft PR #1）成功，仅「Fail the run while drift remains」因 `16-testing.md` 漂移仍在按设计失败。同日以临时回退 `docs/client_doc/05-parsers.md` 复核日期验证 PR 更新路径：run 51616363843 创建 draft PR #2，改变报告内容后 run 51616554321 经 `gh pr edit` 更新同一 PR #2（报告中的仓库提交随临时提交变化，过期 357→356 天）；还原日期后 run 51616700241 无漂移成功，随后关闭 PR #2 并删除 `docs/drift-report` 分支（临时验证提交已从分支历史移除）。首轮每周排程运行尚待验证。
