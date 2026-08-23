# B15 子计划：媒体/浏览器专项（先设计后实现）

## Goal

补齐 B15 剩余专项：视频弹幕/悬浮窗、内置浏览器 header/图片保存/下载监听（需 `WKURLSchemeHandler` 自建代理）、验证码对话框、音频后台下载。每个子项**先出设计 + 确认外部源/验证路径**，再实现；外部源自找（公开/可 mock），设备用模拟器。

> 声明：这些子项各自较大、依赖 WKWebView 自建代理 / 外部源 / 设备行为，逐项单独设计+实现；本计划给出每项设计与验收基线，供逐项开工。

## Baseline / Authority Refs

- `docs/gap-analysis.md` 3.7 媒体 / 4. P2 协议/入口
- `docs/aegis/plans/2026-08-22-unfinished-backlog-roadmap.md` B15
- 现状：视频只有裸播放（首章 URL）；内置浏览器只有地址栏+WKWebView；无验证码；音频仅前台播放（backplay 已配 audio 但无 NowPlaying 下载）。

## 子项设计与验收

### B15-a 视频弹幕
- 设计：弹幕数据源（外部源自找/自建 mock json：`[{time, text, color}]`）；`VideoPlayerView` 叠加 `ScrollView`/`Text` 弹幕层（按 `time` 从右向左滚动，`Canvas`/`TimelineView`）；暂停/隐藏切换。
- 数据源：自建 mock（本地 json 或公开 API）。验证：模拟器视频页出现滚动弹幕（手动截图）。

### B15-b 视频悬浮窗
- 设计：播放中缩小为可拖拽悬浮窗（`AVPlayerLayer`/`VideoPlayer` 缩放到小窗 + `draggable`），主页/导航返回后继续。
- 验证：模拟器悬浮窗可拖、后台继续播（需 `UIBackgroundModes: audio`，已有；锁屏/悬浮窗）。

### B15-c 内置浏览器 header（`WKURLSchemeHandler` 自建代理）
- 设计：自定义 `WKURLSchemeHandler` 拦截 http/https，注入自定义 header（从全局 `http_user_agent`/hosts 读取），再 `URLSession` 拉取回填；需处理重定向/内容类型。
- 注意：`WKURLSchemeHandler` 对 http(s) 需用自定义 scheme 劫持或 `WKWebViewConfiguration.setURLSchemeHandler`；实现复杂、可能影响页面 JS/CORS。**降级方案**：`customUserAgent`（已做）+ 对 image/下载用 `URLSession`（hosts 覆盖）→ 图片保存/下载监听走应用层而非 WebView。header 注入列为高风险，先做**设计 + PoC**，验证「内网可带自定义 header 拉取」。
- 验证：模拟器内置浏览器请求带自定义 header（用可控 httpbin/mock 服务回显 header）。

### B15-d 内置浏览器图片保存 / 下载监听
- 设计：`WKNavigationDelegate`/`WKDownload`（iOS15+ `WKDownload`）监听下载；长按图片 or 工具栏「保存/下载」→ `URLSession`（经 `HttpClient`/hosts/UA）拉取 → `guard` FileManager 存文档/相册；已配 `HttpClient` 全局 UA/hosts。
- 验证：模拟器保存图片到相册（`NSPhotoLibraryAddUsageDescription` 权限确认）/下载到 Documents（保存菜单出现 + 文件生成）。

### B15-e 验证码对话框
- 设计：登录/源请求遇到验证码时（`loginCheckJs`/`WebBook` 检测）弹 `VerificationCodeView`（图片验证码 from 源 + `TextField` 输入 → 回填 cookie/token）。
- 验证：mock 一个返回图片验证码的源/或被拦截请求 → 弹框 → 输入 → 重试成功（mock 闭环）。

### B15-f 音频后台下载
- 设计：播放列表后续章节/整书音频排队下载到本地（`ChapterDownloader` 复用 + `URLSession` 经 hosts/UA）+ 后台任务（`BGTaskScheduler` 或只前台并发）。
- 验证：模拟器下载音频到缓存/Documents（进度 + 完成后可离线播）。

## 非目标

- 弹幕外部源用自建/公开 mock（若公开源格式不确定则以 mock 闭环，标注 best-effort）；不做 Cloudflare 挑战（高风险，独立评估）；视频悬浮窗/音频后台在模拟器验证受限，标注手动。

## 结论

这些子项均为**独立、需专项设计+验证**的工作，建议逐项按「设计 → 找/自建外部源或 mock → 实现 → 模拟器验证」推进；header 注入（WKURLSchemeHandler）风险最高，建议先 PoC。每项独立子计划 + 独立提交。
