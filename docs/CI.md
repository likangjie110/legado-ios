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
| `.github/workflows/docs-gardening.yml` | 每周一、手动 | GitHub `ubuntu-24.04` | 否 | 检查文档链接、索引、源码锚点、新鲜度，并运行检查器回归测试 |
| `scripts/hooks/pre-commit` | 本地提交前 | 本机 Python 与 Xcode 工具链 | 否 | 文档、架构、质量、门禁单测和改动 Swift 格式 |
| `scripts/hooks/commit-msg` | 本地提交信息生成时 | 本机 Python | 否 | 检查 Conventional Commits 标题、正文、验证说明与测试状态标记 |
| `scripts/hooks/pre-push` | 本地推送前 | 本机完整工具链、OSV Scanner 或 Docker | 否 | 执行 `scripts/ci.sh` 完整门禁 |
| `scripts/check_docs.py` | pre-commit、CI | Python 标准库 | 否 | Markdown 链接、索引可达性、必需章节、模块文档新鲜度与源码行号锚点 |
| `scripts/check_architecture.py`、`check_quality.py`、`check_coverage.py`、`lint_changed_swift.py` | pre-commit、CI | Python、选定 Xcode 工具链 | 否 | Xcode target 边界、Core UI 框架边界、T1–T8 品味规则、整体 / 关键域覆盖率与改动格式 |

当前本地 Git 仓库位于 `harnessing` 分支，根提交 `4e9a85d` 导入现有工作区；未配置 remote，且没有可恢复的原始历史。以上 workflow / hook 结论同时依据当前文件扫描与版本库状态。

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
- Core：`swift build --scratch-path .build-harness`、`swift test --enable-code-coverage --scratch-path .build-harness`、`python3 -B scripts/check_coverage.py`。
- iOS 工程：`xcodegen generate` 后运行 `xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' -derivedDataPath .build-harness/DerivedData build`。
- 文档：`python3 scripts/check_docs.py`、`python3 -m unittest discover -s scripts/tests`。
- 架构与品味规则：`python3 scripts/check_architecture.py`、`python3 scripts/check_quality.py`、`python3 scripts/lint_changed_swift.py`。
- 依赖漏洞：`scripts/security_scan.sh`；使用本机 `osv-scanner` 或 Docker 中固定版本 OSV Scanner。
- 本地钩子：`scripts/install-hooks.sh`。
- UI / 快照测试使用 Xcode 与 iOS Simulator，并保留默认签名和 App Group entitlement；不要设置 `CODE_SIGNING_ALLOWED=NO`。
- 若 `xcode-select` 指向 CommandLineTools，完整门禁会优先选用 `/Applications/Xcode.app`，或提示设置 `DEVELOPER_DIR`。
- 阶段 3–5 最新完整本地门禁（2026-10-31）为 **753 tests / 129 suites**、8,917 / 11,054 行（80.67%）；整体及 Data / Engine / Http / Parsers / Reader / WebBook / WebServer 域下限通过。OSV 扫描 4 个锁定包、未发现 advisory；iOS Simulator 通用 build 成功；确定性 UI 70/70、快照 6/6 通过。另有 6 个外网书源用例按门禁约定跳过，真机测试未运行。

## 6. 当前 CI 决策

按用户于 2026-10-31 的决定添加 GitHub Actions，范围为质量门禁、依赖漏洞扫描和定期文档新鲜度检查。项目为原生 iOS / SwiftPM + XcodeGen，因此不生成 Tauri 多平台打包、Release 或自动发布 workflow。

触发条件、权限、Action SHA、门禁含义与修复指引见 [`quality-gates.md`](quality-gates.md)。仓库尚无 Git remote，当前只能在本地验证 workflow 文件与复用脚本；实际托管执行要等分支推送后确认。
