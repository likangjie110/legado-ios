# CI 配置决定

## 1. 框架判定

- 判定结果：**其他类型：原生 iOS（SwiftPM + XcodeGen），非 Tauri**。
- 判定证据：根目录有 `Package.swift`、`project.yml`；没有 `package.json`、`src-tauri/` 或 `src-tauri/tauri.conf.json`。
- 判定日期：2026-10-31。
- 依据规则：[`docs/turn-project-to-harness-rules.md` §3.2–§3.4](turn-project-to-harness-rules.md)。

## 2. 现有 CI 现状

| 文件 | 触发条件 | 覆盖平台 | 是否自动发布 | 备注 |
|---|---|---|---|---|
| 未发现 `.github/workflows/` | — | — | 否 | 仓库当前没有 GitHub Actions workflow |
| 未发现 pre-commit / pre-push hooks | — | — | 否 | 没有可发现的本地提交门禁配置 |
| 未发现项目级 lint / format / scripts 配置 | — | — | 否 | 当前主要命令见 `Package.swift`、`project.yml` 和 `AGENTS.md` |

当前没有 Git 元数据，不能检查被 Git 跟踪的 workflow、hook 或文件差异；以上是对工作目录文件系统的扫描结果。

## 3. 发布链路

- `docs/release.md` 记录手动 TestFlight 准备：生成 Xcode 工程、配置开发者签名、归档、导出 `.ipa` 并上传。
- 未发现自动构建、自动签名或自动发布配置。Apple Developer 账号与签名条件需由维护者提供。
- 项目为非 Tauri；按规则 §3.4，Tauri 多平台打包和 Release workflow 不适用。本阶段只记录现状，不创建 workflow 或作 CI 托管平台决定。

## 4. 交互确认记录

Tauri 项目专属的“是否生成 GitHub CI / 目标平台 / Release 直接发布或 draft”三问不适用。未把当前缺少 workflow 解释成用户拒绝基础 CI。

| 问题 | 用户回答 | 时间 |
|---|---|---|
| 是否生成 Tauri GitHub 打包 / Release workflow | 不适用：非 Tauri | 2026-10-31 |
| 基础 lint / test / build 门禁 | 阶段 3 规划与确认 | 待定 |

## 5. 当前可复现的本地验证

- Core：`swift build`、`swift test`。
- iOS 工程：`xcodegen generate` 后运行 `xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build`。
- UI / 快照测试使用 Xcode 与 iOS Simulator，并保留默认签名和 App Group entitlement；不要设置 `CODE_SIGNING_ALLOWED=NO`。
- 本机 `xcode-select` 若指向 CommandLineTools，需先使用可用的 Xcode Developer Directory；阶段 3 应把环境前置条件写成可诊断的检查。
- 本轮实测：Core 746 tests / 127 suites 通过；iOS Simulator 通用 build 成功。未运行 UI 全量、外网书源或真机测试。

## 6. 阶段 3 待定工作

依据非 Tauri 规则，阶段 3 继续审计并规划基础质量门禁：本地 Swift build / test、XcodeGen 与 App build、文档链接和结构校验、架构边界、文件 / 函数复杂度、依赖漏洞扫描，以及必要的托管 CI。门禁方案与托管位置需在阶段 3 具体设计并落盘；本文件尚未记录用户对 GitHub Actions 或其他 CI 服务的选择。
