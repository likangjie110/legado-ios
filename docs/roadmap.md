# legado-ios 未完成功能完成计划(Roadmap)

> 状态:📋 执行中
> 来源:2026-08-24 差距盘点(见 docs/gap-analysis.md) + 媒体/Web 两项网络调研
> 维护约定:完成一个阶段后,更新第 6 节「执行跟踪表」;有重大变更同步 gap-analysis.md。

## 1. 网络可解决性判定(调研结论,2026-08-24)

| 残余项 | 网络可解决? | 结论与依据 |
|---|---|---|
| 真实弹幕源 | ✅ 完全可解决 | 弹幕由书源 `subContent` 规则驱动(与 Android 对齐),非公共 API 依赖。方案:content rule 媒体化 + Bilibili XML 解析 + 弹幕层扩展 top/bottom/左右。备选:DPlayer 协议(公共后端无 SLA)、DanmakuKit(qyz777)渲染 |
| 音频书真实源 | ✅ 可解决 | 书源生态存在 `bookSourceType=1` 音频源,播放链路已接线,缺 content rule 音频分支 + 可用源 |
| 验证码真实源 | ✅ 可解决 | WebView 加载 `loginUrl` 让用户输验证码 + 抓 Cookie,不走 OCR(合规)。骨架(cookieProvider→注入链)已就绪 |
| WKWebView header 注入 | ❌ 不可行,维持现状 | Apple 官方文档+SO:公开 API 无解(URLSchemeHandler 禁 http/https、NSURLProtocol 对 WKWebView 失效、ContentRuleList 不能改 header);私有 API 有拒审风险。带 header 抓取继续走 HttpClient 层 |
| Cloudflare 挑战 | ✅ 部分可行(合规) | Cloudflare 官方:mobile 用 WebView 渲染挑战 + 用户交互/等待自动通过;关键风险 UA 一致性 + Cookie/storage 持久化。需真机实测 |
| 多语言物理校对 | ✅ 大部分可自动化 | XCUITest 对 `-app_language en` 逐屏文本/子树断言 + `swift-snapshot-testing` 快照(固定 trait);人工只抽查 |
| 音量键翻页/真机方向 | ❌ 只能真机验证 | 保留为发布前验证项 |

## 2. 前置约束(必须先读)

- **视频书源类型映射不一致(最关键)**:Android `BookSourceType`:0=文本 / 1=音频 / 2=图片 / 3=下载站 / 4=视频;iOS 目前 `getBookType()` 直接返回 `bookSourceType`,`ReaderDestinationView` 用 `case 1 音频 / 2 图片 / 3 视频 / default 文本` → Android 视频源(type=4)导入后落进文本阅读器。**接线媒体真实源前必须先修此映射。**
- AVPlayer 不支持 DASH(.mpd)/FLV(Android ExoPlayer 支持);主流有声书/视频源多为 mp3/m4a/HLS,覆盖足够。
- 现有弹幕层只做右→左滚动,真实弹幕含 top/bottom/左→右,需扩展渲染。
- 合规:legado 生态听书/视频书源多为第三方内容,保留「App 不提供内容」免责声明;自动绕过 CF/OCR 拆验证码属违规,禁止。

## 3. 阶段计划

### 阶段 1 · 媒体真实源接线(前置:类型映射修复)
| # | 任务 | 依赖/风险 | 规模 |
|---|---|---|---|
| 1.0 | 修复视频书源类型映射:BookSourceImporter/Rules.getBookType 处理 bookSourceType 4→3(或迁移 Android 位标志语义) | 独立 | 小 |
| 1.1 | content rule 媒体化:analyzeContent 增加 book.type 分支(视频 subContent→弹幕、音频→歌词);音频/视频播放器先跑 content rule 取真实 URL | 依赖 1.0 | 中 |
| 1.2 | 视频弹幕:DanmakuItem 加 type/可 Codable 颜色 + Bilibili XML 解析(复用 Fuzi)+ DanmakuView 扩展 top/bottom/左→右 | 依赖 1.1 | 中 |
| 1.3 | 音频书:getContentAwait 音频分支(JSON 数组源取首项/拼接)+ 提供可用 bookSourceType=1 源 + 演示数据保底 | 依赖 1.1;版权风险 | 中 |

验证:单测(解析器/类型映射/media 分支)+ 导入真实书源模拟器播放;UI 测试(视频页弹幕/音频页播放)。

### 阶段 2 · 断链与占位设置修复
| # | 任务 | 说明 | 规模 |
|---|---|---|---|
| 2.1 | 启动清理缓存执行:Container 启动读 cleanup_cache_on_launch 调现有清理 | 一行接线 | 小 |
| 2.2 | 查词/朗读选中重启 | 风险最高:上次因 UITextView 换行问题整体撤回。先验证渲染方案(NSLayoutManager 正确测量 或 SwiftUI Text+自定义长按菜单),再做选词菜单接线(DictQuery 已就绪) | 大 |
| 2.3 | AboutView 更新日志措辞修正(2.2 完成前先删「长按选词/查词」表述) | 极小 | 极小 |

### 阶段 3 · 书源登录/验证码真实化
| # | 任务 | 说明 | 规模 |
|---|---|---|---|
| 3.1 | ✅ 已完成：SourceLoginView 改为 WKWebView 加载 loginUrl(真实登录页含验证码)→ 抓 Cookie(loginUrl 域∪书源域,httpCookieStore 含 HttpOnly + document.cookie 兜底)存 cookies 表 → 复用 cookieProvider 注入链 | 保留 VerificationCodeView mock 兜底;不做 OCR;Cookie 桥接仍需真机验证 | 中 |
| 3.2 | 暴露验证码图 URL 的源:VerificationCodeView 换真实图片源 | 依赖 3.1 | 小 |

### 阶段 4 · Web 与设置增强
| # | 任务 | 说明 | 规模 |
|---|---|---|---|
| 4.1 | Cloudflare 挑战:检测 cf-chl/challenge-platform → 等待自动通过;未过保留页面手动完成;CF 域名不设自定义 UA | 合规路径 | 小 |
| 4.2 | 日/夜独立主题色组 + 壁纸 | 设置中心增强 | 中 |
| 4.3 | 封面规则/默认封面图/WiFi 加载封面 | 同上 | 中 |
| 4.4 | 替换规则超时/作用范围/排除范围 | 规则引擎增强 | 中 |
| 4.5 | RSS 正文 WebView 黑白名单/全屏视频/图片保存 | B15 下载监听未覆盖 RSS WebView | 中 |
| 4.6 | 朗读联动高亮(逐段高亮+自动翻页) | TTS 体验增强 | 中 |
| 4.7 | 翻页 3D 卷页/仿真模式 | v1 明确不做,按需求后置 | 大(可砍) |

### 阶段 5 · App 级 v2(低优先)
检测更新、多启动图标(alternateIcon)、控制中心磁贴 —— 均独立,小-中。

### 阶段 6 · 验证与发布
| # | 任务 | 方式 |
|---|---|---|
| 6.1 | en UI 自动化校对 | XCUITest 逐屏文本断言(先)+ 固定环境快照(后) |
| 6.2 | 真机验证清单 | 音量键翻页、横竖屏锁定、CF 挑战、Cookie 桥接、后台 TTS/音频锁屏控制 |
| 6.3 | 全量回归 | swift test + UI 测试(基线 414 用例) |

## 4. 执行顺序

6.0(类型映射)→ 1.0 → 1.1 → 1.2/1.3 → 2.1 → 3.1 → 4.1 → 4.2~4.6 → 6.x;2.2(查词)独立高风险,单独排验证窗口。优先级:P0 = 1.0/1.1/2.1;P1 = 1.2/1.3/3.1;P2 = 4.x + 2.2;P3 = 阶段 5。

## 5. 参考依据

- 弹幕链路(Android legado-E):`model/webBook/BookContent.kt`(subContent→putDanmaku)、`help/gsyVideo/BiliDanmukuParser.kt`(Bilibili XML 格式;type: 1 右→左/6 左→右/5 顶/4 底)、`model/VideoPlay.kt`
- Bilibili XML API:`https://api.bilibili.com/x/v1/dm/list.so?oid=<cid>`(新版 seg.so 为 protobuf,不推荐)
- DPlayer 弹幕协议:`MoePlayer/DPlayer-node`、`laravel-danmaku`;公开后端 `api.prprpr.me/dplayer`(无 SLA)
- iOS 弹幕库:`qyz777/DanmakuKit`
- CF Turnstile mobile:https://developers.cloudflare.com/turnstile/get-started/mobile-implementation/ (WebView 要求 JS/DOM storage/challenges.cloudflare.com 可达;UA 一致性;websiteDataStore 持久化)
- 快照测试:pointfreeco/swift-snapshot-testing、uber/ios-snapshot-test-case、doordash-oss/swiftui-preview-snapshots
- 音频书自托管:Audiobookshelf(advplyr/audiobookshelf)

## 6. 执行跟踪表

### 2026-10-24 复查问题修复（已完成）

目标：修复本轮全部复查发现；保留现有导入格式、深链与书源兼容行为。按失败测试 → 根因修复 → 回归验证推进，不修改已发布 schema-v1.sql 的语义。

- [x] HTTP 请求目标/请求行边界校验，畸形输入返回错误而不崩溃。
- [x] TXT 全链路统一 UTF-16 偏移，覆盖 CRLF、emoji、组合字符、BOM 与末章读回。
- [x] 通用导入、订阅应用传播保存错误，成功数与真实提交一致，失败回滚。
- [x] Share 投递失败可见；消费串行/幂等，失败保留任务，成功删除。
- [x] Android 备份逐成员校验，无效成员使整次恢复失败且不写库。
- [x] WebDAV 使用真实 PROPFIND，清理只处理时间戳备份文件并保留进度文件。
- [x] TTS 请求/播放身份及取消语义，旧请求/旧 delegate 回调不得推进新队列。
- [x] 音频完成通知限定当前 item，停止/暂停后的迟到事件不得起播。
- [x] Reader feed 请求代次、当前正文/章节一致；续章任务响应停止和离开。
- [x] 持久库初始化失败进入可重试错误界面，禁止回退可写内存库。
- [x] JS 跨引擎执行资源有界，超时旧执行失去桥写入/网络副作用权限。
- [x] 详情页相对链接以最终响应 URL 为基址。
- [x] 迁移夹具真实缺少待迁移列，证明 v2/v3 迁移保留数据。
- [x] Widget 禁止创建共享数据库；迁移识别并安全替换未初始化的空目标，保留旧库并传播失败。
- [x] 替换规则的绝对截止时间贯通排队与底层 JS，外层短超时后旧脚本不得继续写入。
- [x] Release 下 XML/HTML 缓冲生命周期安全：修复优化构建的 XPath、EPUB、WebDAV 解析回归。
- [x] 书架本地导入复用后台导入入口，避免主线程解析大文件。
- [x] 同批更新对应模块当前态文档、全量 Core、iOS 构建及 UI/快照回归，逐项核验原始复现。

验收：`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --scratch-path .build-xcode` 与 `--configuration release` 均为 746 tests / 127 suites 通过；Release iOS Simulator build 成功；排除 6 个书源外网用例后 70 UI + 6 快照通过，最后变更后再跑 6 UI + 6 快照通过。完整命令与实际覆盖见 `docs/client_doc/16-testing.md`，本机日志保留在修复会话。当前目录无 Git 元数据，在原工作区按独立文件范围修改，生成工程仅用于本机验证，不提交生成物。

| 验收范围 | 关键回归证据 |
|---|---|
| HTTP / TXT / 旧偏移兼容 | `WebServerRequestParsingTests`、`TxtUTF16OffsetTests`、`LocalBookBOMTests`、`LegacyTxtReadingTests` |
| 导入 / 订阅 / Share | `ImportServiceFailureTests`、`RuleSubscriptionServiceTests`、`ShareInboxConsumerTests`、Share UI |
| 恢复 / WebDAV / 详情重定向 | `AndroidBackupImportTransactionTests`、`WebDavSecurityTests`、`WebDavBackupSchedulerTests`、`WebBookDetailRedirectTests` |
| TTS / 音频 / Reader | `HttpTtsSessionTests`、`MediaStateMachineTests`、`ReaderChapterStateTests`、A→B→A 滚动 UI |
| 数据库启动 / Widget 迁移 | `MigrationTests` 冻结历史夹具、`AppGroupTests` WAL 快照与安装失败、启动失败/重试 UI |
| JS / Release 文档解析 | `LegadoScriptExecutionTests`、`LegadoScriptDeadlineTests`、`ContentProcessorTests`、`MarkupParsingTests`，Debug/Release 全量 |

边界：系统真实发声、后台唤醒与系统分享面板需设备验证；本轮未重跑 6 条书源外网 UI。JS 硬循环仍占用受限配额，但不能再发起原生桥调用；不使用私有中断 API，不把该限制描述成已终止脚本。

| 日期 | 阶段 | 状态 |
|---|---|---|
| 2026-08-24 | 1.0 类型映射修复 | ✅ 完成（getBookType 4→3 / 3→0，位标志优先视频；导出 roundtrip 不变） |
| 2026-08-24 | 1.1 content rule 媒体化 | ✅ 部分完成（getMediaContentAwait：播放地址 + subContent→弹幕/歌词含 http 拉取；视频/音频播放器接线真实 URL。弹幕渲染/歌词展示仍为 1.2/1.3） |
| 2026-08-24 | 1.2 视频弹幕 | ✅ 完成（DanmakuParser 解析 Bilibili XML/DPlayer JSON；DanmakuItem 加 mode+颜色 hex；DanmakuView 支持 top/bottom/左→右；VideoBookPlayerView 接真实弹幕，空/失败保留 mock 演示。同轨道重叠未避让，留 TODO(ponytail)） |
| 2026-08-24 | 1.3 音频书 | ✅ 完成（歌词区平铺展示[不做逐行]；播放 URL 懒解析[按章取真实地址，未播章占位]；不捆绑内置音频源，保留现有降级 + 注释说明可导入 bookSourceType=1。下载前未解析章的下载为占位 URL，后续优化） |
| 2026-08-24 | 2.1 启动清理缓存 | ✅ 完成（Container 启动读 cleanup_cache_on_launch，开启时异步执行一次清理，失败静默；清理本体 CacheRepository.cleanupExpired 已有单测） |
| 2026-08-24 | 2.2 查词/朗读选中 | ✅ 完成（SelectablePageView 重建：UITextView 只读 + editMenuForTextIn 自定义菜单[查词/朗读选中/复制]；DictLookupView 重建（纯文本分节 v1）；修复两处关键 bug——UITextView intrinsic 宽度撑爆页面(1066px→402px)导致点击错位、tap 无长按上限导致选词菜单被清空(longPress require(toFail))；测试 helper longestTextLabel 兼容 textView。UI 回归：阅读器 10 用例全绿） |
| 2026-08-24 | 2.3 AboutView 更新日志措辞 | ✅ 完成（「长按选词/查词」改为「正文支持长按复制（查词/朗读选中已暂停，后续版本恢复）」；en/zh 本地化同步） |
| 2026-08-24 | 3.1 书源登录 WebView + Cookie 桥接 | ✅ 完成（SourceLoginView 内嵌 WKWebView 加载 loginUrl；登录后 WKHTTPCookieStore(含 HttpOnly)+document.cookie 兜底抓取 → CookieJar 序列化(多域过滤: loginUrl∪bookSourceUrl) → 存 cookies 表 → cookieProvider 自动注入；无 loginUrl 保留手动 Cookie 兜底；清除设备登录态按钮；loginCheckJs 尽力自动判定。UI 测试 testSourceLoginWebView 用 bundle mock 页。遗留: 真实 HTTP Set-Cookie 回环未测） |
| 2026-08-24 | 4.1 Cloudflare 挑战 | ✅ 完成(CFChallengeDetector 纯逻辑+浏览器横幅状态机 waiting→manual,不自动绕过;mock 页 UI 测试通过;真机真实 CF 待验证) |
| 2026-08-24 | 4.2 日/夜主题色组+壁纸 | ✅ 完成(accent_color_dark 夜间色+AccentThemePolicy;壁纸 PhotosPicker→Documents/wallpaper.jpg+模糊滑杆;WallpaperBackground 全局底层;夜间未配回退日间) |
| 2026-08-24 | 4.3 默认封面图+WiFi 加载 | ✅ 完成(DefaultCoverArtwork 渐变+书本 symbol;cover_wifi_only+CoverDisplayPolicy/WifiMonitor;封面规则降级 v2 说明) |
| 2026-08-24 | 4.4 替换规则增强 | ✅ 完成(字段 schema 已预置无需迁移;JS 超时 3s 默认+跳过;作用/排除范围(书名/书URL/源URL/源名,前缀匹配);UI 输入+标记;风险:JS 超时不中断线程,复杂 JS 仅字面替换 v1)。复审修复:@js/{{}} 求值串行化(串行队列+并发探针单测,防共享 JSContext 非线程安全)+替换规则 JS 执行器按书源隔离缓存(Container 按 sourceKey 分流,P1-b/c) |
| 2026-08-24 | 4.5 RSS 增强 | ✅ 完成(URL 黑白名单(导航级,子资源需 WKContentRuleList);全屏/画中画视频;长按存图(复用 BrowserMediaSaver);设置入口+UI 测试)。复审修复:RssUrlFilter 通配规则仅按 host 判定,不再对完整 URL 做未锚定子串匹配(防白名单被 query 域名绕过/黑名单误伤,P1-a) |
| 2026-08-24 | 4.6 朗读联动高亮 | ✅ 完成(ReadAloudMapper 句级切分+UTF-16 范围映射;SelectablePageView 背景高亮;自动翻页/单章滚动跟随;HTTP TTS 仅段级;feed 多章模式不支持)。复审修复:splitSentences 改用组合字符序列遍历,修复代理对(emoji/补充平面)强解包崩溃(P0);自动切章朗读改用与高亮一致的繁简转换后文本(P2-TTS) |
| 2026-08-24 | 4.7 3D 卷页/仿真 | ⏭ 暂缓(roadmap 标注可砍,v1 注释明确不做) |
| 2026-08-24 | 5.x 检测更新/多图标/磁贴 | ⏭ 延后(无 git remote/.github 发布渠道→检测更新无处可查;仅 1 张 AppIcon 无变异资源→多图标需设计资源;iOS 无磁贴 API→Android WebTileService 无对应物,降级需 App Intents/控制中心插件,价值低) |
| 2026-08-24 | 5.x | ⏳ 待做 |
| 2026-08-24 | 6.1 en UI 自动化校对 | ✅ 完成（testEnglishUICoverage 9 屏逐屏断言：关键英文短语 + CJK 残留检测(白名单排除种子用户数据)；发现并修复 3 处 en 残留：强调色名未本地化、语言脚注 key 缺失、阅读器繁简状态跨用例残留；776 key 双语对齐；快照层留后续增强）。复审修复:查词(DictLookupView)与 RSS 正文过滤(RssUrlFilterSettingsView)硬编码中文改 String(localized:),补 7 条缺失 key,en/zh 现 783 对称(P2-i18n) |
| 2026-08-24 | 6.2 真机验证 | ⏭ 需真机设备（音量键翻页/横竖屏锁定/CF 真实挑战/Cookie 桥接/后台 TTS/音频锁屏控制），发布前执行 |
| 2026-08-24 | 6.3 全量回归 | ✅ 完成（swift test 491/491；全量 UI 套件 34 用例仅 1 失败→testTOCBookmarkEdit 经 HEAD worktree 验证为既有失败(HEAD 同样失败)，修复为 cells 级长按后通过） |
| 2026-08-25 | 5.x 检测更新 | ✅ 完成（Sources/LegadoCore/Update/UpdateChecker.swift：compareVersions 纯函数 + HttpClient 注入查 GitHub releases/latest；AboutView「检查更新」入口，Alert 去更新/忽略 + Toast 已最新/失败；发布渠道=公开仓库 likangjie110/legado-ios-release（私有仓库需 token 不可内置，已确认转公开）；zh/en 6 key；单测 3 + UI 测试 testAboutCheckUpdate。遗留：匿名限流 60/h、真机无，1 请求/次可接受） |
| 2026-08-25 | 5.x 多启动图标 | ✅ 完成（预置 4 套图标 icon1-4.png（红/绿/橙/深灰，Pillow 基于 AppIcon 生成）+ CFBundleAlternateIcons 预声明 + 设置中心「App 图标」选择 setAlternateIconName（completionHandler 容错）。平台约束：用户导入→运行时设为系统图标不可行（只能切预打包图标），已确认改预置方案+设置切换。遗留：真机 alt-icon 识别未实测；快速连点偶发失败 toast） |
| 2026-08-25 | 4.4 替换规则 JS 修复 | ✅ 完成（全局 jsEvalQueue → per-executor 队列（ObjectIdentifier key，同 executor 仍串行）；超时回调弃用 engine（Container K=3 上限，重试受限时跳过 JS 规则保留原文不污染内容）；超时保留队列条目避免新建队列 JSCore 并发访问；processed/processedTitle 移出主线程（后台求值+缓存状态渲染）。ponytail 注释：孤儿线程有界（每源≤K）。测试：per-executor 隔离/超时弃用重建/队列复用/上限跳过 等，ContentProcessorTests 17 用例。遗留：无 @js: 源模拟器冒烟；孤儿 queue 条目跨源累计可用后续清理） |
| 2026-08-25 | 6.1 遗留：en 未覆盖页+快照层 | ✅ 完成（testEnglishUICoverage 扩至 11 屏：搜索页（Enter title/author/搜索历史/搜索范围菜单）+ 发现页（Discovery Channels/UI源A/B 断言）；修复 SearchView 2 处硬编码中文 accessibilityLabel、补 8 文案 key。快照层：swift-snapshot-testing 接入，LegadoSnapshotTests target（TEST_HOST=Legado.app），配置中心 4 组合基线（light/dark×en/zh），固定 393×852@3x+locale+colorScheme+关动画+壁纸清理。遗留：搜索页无快照基线（.searchable 离屏伪影，后续考虑 XCUITest 运行态截图）；ConfigSettingsView 色名/图标名改环境驱动本地化） |
| 2026-08-25 | 4.2/4.3 遗留：壁纸背景/封面规则 v2 | ✅ 完成（共享 listTransparentBackground()=.scrollContentBackground(.hidden)：四 Tab+设置中心+常用子页（sheet 呈现页除外）；封面规则 v2：BookSource.coverRule 字段（v3 迁移+导入导出 roundtrip）+ 优先级 customCoverUrl→coverRule→coverUrl→占位（CustomCoverStore 相对路径 covers/<bookId>.jpg、解码失败回退网络）+ 详情页自定义封面（PhotosPicker/恢复默认）+ 删书清理封面。遗留：SourceManagementView 已补；真机观感待验） |
