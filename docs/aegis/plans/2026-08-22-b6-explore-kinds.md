# Batch B · B6：探索页 exploreKinds

## Goal

把发现页从「单 URL 拉列表」升级为 Android 的 `exploreKinds` 模型：解析 `exploreScreen` 自定义控件（url/button/text/toggle/select + JS），渲染控件栏生成探索 URL，分组过滤，上下双向分页 + 页码跳转。

> **规范样例（已从 legado-E 抽取）**：`ExploreKind` 模型 = `title/url/type("url"|"text"|"button"|"toggle"|"select")/action/chars/default`；分类由 `exploreUrl` 经 `@js:`/`<js>` 或 JSON 数组或换行 `title::url` 列表解析而来（对齐 `io.legado.app.data.entities.rule.ExploreKind` + `BookSourceExtensions.exploreKinds()`）。

## Requirement Ready Check

- Requirement source: gap-analysis 5。
- 规范样例：✅ 已从 legado-E 抽取（`ExploreKind` / `exploreKinds()`）。
- Decision: ready（B6-1 已实施；B6-2 / B6-3 待后续子切片）。

## 首切片（B6-1 已实施）

- **B6-1 Core（已实施）**：新增 `Sources/LegadoCore/WebBook/ExploreKind.swift`（`ExploreKind` 模型 + 容错 `init(from:)` + `TypeConst`）+ `ExploreKindsParser.parse`（JSON 数组 / 换行 / `&&` 列表，`@js:` 由调用方先求值）；`ExploreKindsTests`（4 用例）。
- **B6-1 App（已实施）**：`ExploreSourceView` 在 `.task` 解析 `exploreUrl` → `[ExploreKind]`（过滤含 url）；≥2 个时渲染横向分类 chips `.safeAreaInset(edge: .top)`，点击 `loadKind` 调 `exploreBookAwait(url:)`；否则回退原逻辑（直接加载 exploreUrl）。
- **B6-2 控件渲染（已实施）**：新增 `Sources/LegadoCore/WebBook/ExploreUrlBuilder.swift`（`{{title}}` 占位符替换，未替换置空）。`ExploreSourceView` 渲染非 url 控件（text 输入框 / select 下拉 / toggle 开关），值存 `controlValues`（keyed by kind.title，对齐 `infoMap`），「搜索」按钮用 `ExploreUrlBuilder` 把值替换进 `exploreUrl` 模板后重新 `load(url:)`。单测 +2（模板替换 / 未替换置空）。
  - **架构边界（重要）**：Android 的最终取数 URL 由每个 `button` 的 `kind.action` JS 用 `infoMap`/`java` 现拼现抓（`evalButtonClick` 只是跑源自定义 JS），**无固定静态模板**。本切片支持「exploreUrl 本身是 `{{...}}` 模板」的源；真正依赖 `kind.action` JS 现拼的复杂源**未复现**（需 action-JS 执行 + infoMap 持久化 + 列表刷新路径，列为后续）。常见/默认书源走 `url` 分类（B6-1 已支持）。
- **B6-3（已实施）**：双向分页。`ExploreSourceView` 加 `currentPage` 状态 + 底部「上一页 / 第 N 页 / 下一页」分页栏（`safeAreaInset(edge: .bottom)`），`load(url:page:)` 传 `page` 给 `exploreBookAwait(url:page:)`（`AnalyzeUrl` 已支持 URL 内 `<页列表>`，paging 由 `page` 参数驱动）。切分类/搜索归位到第 1 页。UI 回归通过。

## Verification（B6-1 / B6-2-JS / B6-2 控件 已达成）
```bash
swift test --filter ExploreKinds          # 8 用例全绿（含 @js: 求值、URL 构建器）
xcodegen generate && xcodebuild build     # SUCCEEDED
xcodebuild test -only-testing:LegadoUITests/LegadoUITests/testExploreShowsSeededSources  # passed（回归）
```
> 分类 chips 的端到端切换依赖真实书源（网络/JS），自动化仅覆盖解析单测 + 构建 + 无类别源回退回归；真实源分类切换为手动验证。

## Risks / Blockers（B6-2/3）

- `@js:`/`<js>` produce kinds → 需经 JS 引擎求值出 ruleStr 再 `parse`，本切片未在 Core 接入 JS（WebBook 的 engine 为私有）。B6-2 需解决 JS 求值接入点。
- text/select 等控件拼 URL 的 `{{key}}` 占位规则需按 Android `ExploreAdapter` 移植。
- 分页 page 规则约定需与真实书源核对。

## 已知限制（B6 收尾声明）

- **复杂书源的探索表单 action-JS 未复刻**：Android 每个 `button` 的 `kind.action` JS 用 `infoMap`/`java` 现拼 URL 并靠命令式「副作用回调」刷新列表，该「JS action → 通知 UI 加载」的契约在 iOS 中**不存在**且随书源而变、无从忠实复刻；iOS 侧没有对应的桥回调。此行为**不实现**，作为已知限制。
- **已覆盖的路径**：常见/默认书源走 `exploreUrl`（`@js:`/JSON 数组/换行 `title::url`）的 **`url` 分类**（B6-1）与「exploreUrl 本身是 `{{...}}` 模板」的可替换表单（B6-2 + `ExploreUrlBuilder`），以及 `exploreBookAwait(page:)` 驱动的**双向分页**（B6-3）。
- 若后续确有使用 `exploreScreen` 表单 + `action` JS 的真实书源需求，需先定义「JS action → 加载 URL」的合成契约（当前无此契约），另起子计划评估。

## Retirement

- 无旧路径退役；未配置 `exploreScreen`/无多分类的源退回原逻辑。
