# 07 朗读与媒体核心（TTS / 音频播放 / 弹幕解析）

> 状态：TTS / 音频状态机已核实（2026-12-22，基于当前工作区源码）；真机音频限制见第 8 节
> 来源：`Sources/LegadoCore/Tts/`（3 文件）、`Sources/LegadoCore/Media/`（4 文件）；`App/DI/TtsViewModel.swift` 中的 TTS 视图模型
> 维护：修改本模块前先读本文，改后同批更新；映射表见根目录 `AGENTS.md`。

## 1. TtsController 与引擎

- `TtsEngine` 保留无参数 `onFinished` / `onWillSpeakRange` 协议，现有 fake 无需增加方法（`Sources/LegadoCore/Tts/TtsController.swift:5`）。系统引擎逐段保存 utterance 及回调快照（`:37`），`didFinish` / 范围通知仅接受当前 synthesizer + utterance；`didCancel` 清理当前段，不触发自然完成（`:69`、`:76`、`:81`）。
- 队列由控制器维护 `texts/currentIndex/state`。公开只读 `sessionID: UUID` 在每次 `start` / `stop` / `jump` 时更新，包括 idle 时 stop、无文本时 jump；暂停恢复、段间推进及自然完成保持身份（`Sources/LegadoCore/Tts/TtsController.swift:103`、`:129`、`:139`、`:153`、`:166`、`:199`、`:232`）。
- 每段回调捕获会话和段身份，旧会话及重复结束不进入新段；暂停期间属于当前段的终结事件只记一次，恢复后消费，避免 HTTP 下载失败或自然结束恰好撞上暂停后永久无声。stop/new start/jump 清除待消费事件（`Sources/LegadoCore/Tts/TtsController.swift:147`、`:206`、`:225`）。`onComplete` 仅在自然读到末段后触发并保留 session（`:245`）。
- 定时停止用 deadline + 注入时钟，到期调用同一个 `stop()`，即使队列已自然结束也更新身份、取消旧续章等待（`Sources/LegadoCore/Tts/TtsController.swift:179`、`:189`）；App 每秒 tick（`App/DI/TtsViewModel.swift:179-200`）。

## 2. 朗读与阅读器联动

- `ReadAloudMapper`：视图模型按 `\n` 切段（`App/DI/TtsViewModel.swift:140`），`segments(for:)` 构建映射（`Sources/LegadoCore/Reader/ReadAloudMapper.swift:82`）。
- `willSpeakRange` 的段内 UTF-16 经 `sentence(forParagraph:)` 换算整章范围（`App/DI/TtsViewModel.swift:202`；`ReadAloudMapper.swift:55`），阅读器据此高亮 / 自动翻页（`App/Views/Reader/ReaderView.swift:670`）。
- 自动切章：自然完成回调携带完成时 UUID，在登记任务前、等待下一章后均与当前 session 比较；停止、新会话或离开可取消持有任务，迟到完成事件不得获取新会话许可（`App/DI/TtsViewModel.swift:73-78`、`:255`；`App/Views/Reader/ReaderContainerView.swift:598`、`:616`）。
- 后台：`.playback/.spokenAudio`（`App/AudioSessionManager.swift:20`）+ 启动调用（`App/LegadoApp.swift:12`）+ `UIBackgroundModes=audio`（`App/Info.plist:110`）；锁屏/耳机键远程命令由 `AudioNowPlayingManager` 按「控制者」分发（`App/AudioNowPlayingManager.swift:36`、`:44`、`:101`），控制权栈是 Core 的 `AudioCommandOwnership`（`Sources/LegadoCore/Media/AudioCommandOwnership.swift:17`）：音频书无人占用时初始化即登记、首次起播再次登记（`App/Views/Media/MediaViews.swift:127`），朗读进入 playing/paused 时接管（play/pause→`toggle`、next/previous→上一段/下一段，`App/DI/TtsViewModel.swift:86-97`），回到 idle 立即释放，离开音频书页面 deinit 释放，两者不会同时占用远程命令。
- 音频中断：`AudioSessionManager` 把 `AVAudioSession.interruptionNotification` 转成主线程回调（`App/AudioSessionManager.swift:32`），TtsViewModel 仅接线（`App/DI/TtsViewModel.swift:100-123`）；是否恢复由 Core 纯逻辑 `TtsAudioInterruptionPolicy` 判定（`Sources/LegadoCore/Tts/TtsAudioInterruptionPolicy.swift:9`）——中断开始时在朗读、系统 `shouldResume`、当前仍停在中断造成的暂停，三者同时满足才恢复，用户中途手动暂停/停止会撤销恢复意愿（`App/DI/TtsViewModel.swift:171`、`:180`）。

## 3. HttpTtsEngine

- 只使用 `HttpTTS.url` 与 `header`（`Sources/LegadoCore/Tts/HttpTtsEngine.swift:28`）；`{{speakText}}` 替换后按 `urlQueryAllowed` 编码（`:113`），header 由 JSON 字符串转字典（`:118`）。
- 请求固定 GET、无 body，经 `HttpClient.rawData` 取原始字节，不校验状态码 / `Content-Type`；默认交 `AVAudioPlayer(data:)` 解码（`Sources/LegadoCore/Tts/HttpTtsEngine.swift:24`、`:44`；`Sources/LegadoCore/Http/HttpClient.swift:150`）。
- 保存请求 `Task`，新 `speak`、`stop` 和销毁取消旧任务；成功解码 / 播放前、失败回调前都校验取消状态与请求身份，旧成功响应不得重播、旧失败不得推进新队列（`Sources/LegadoCore/Tts/HttpTtsEngine.swift:36`、`:45`、`:50`、`:57`、`:75`、`:87`）。当前请求失败仍按原语义结束当前段（`:60`）。
- 播放完成同时校验 `AVAudioPlayer` 实例与请求身份，并使用该请求捕获的回调；stop 不发自然完成，暂停下载时响应可准备音频，恢复前不起播（`Sources/LegadoCore/Tts/HttpTtsEngine.swift:40`、`:55`、`:65`、`:75`、`:99`）。
- `rate/pitch` 被忽略，无句级范围回调（`Sources/LegadoCore/Tts/HttpTtsEngine.swift:21`、`:36`）。

## 4. 音频播放（AudioPlaylistController）

- 实际类名 `AudioPlaylistController`（`Sources/LegadoCore/Media/AudioPlayerController.swift:96`）。AVPlayer 封装只为当前 item 注册结束通知，同时校验 item、观察身份，结束仅消费一次；换 item / 暂停 / stop / 销毁撤销观察，忽略外部或旧 item（`:33`、`:41`、`:50`、`:67`、`:90`）。
- 列表 / 索引 / 前后曲（`Sources/LegadoCore/Media/AudioPlayerController.swift:127`、`:177`）；模式顺序 / 单曲 / 随机，自动播完按模式推进（`:98`、`:196`）；倍速 clamp 0.25–2.0，底层 `defaultRate` 保留换曲 / 暂停恢复倍速（`:58`、`:163`）；睡眠定时 deadline + tick（`:237`、`:246`）。
- `isLoaded` 区分“未装载 / 暂停”；`playPause` 未装载时先 `play(url)`，已暂停才 `resume`，stop 清装载态（`Sources/LegadoCore/Media/AudioPlayerController.swift:110`、`:144`、`:169`）。
- 每次装载 / 恢复重新绑定播放身份，暂停 / stop 先失效回调再调用底层；自动推进必须同时满足当前身份、已装载、播放中，因此迟到完成不会恢复播放或切换新列表（`Sources/LegadoCore/Media/AudioPlayerController.swift:144`、`:169`、`:196`、`:216`、`:221`）。
- 无进度、时长、seek API。App 桥接与锁屏信息见 `App/Views/Media/MediaViews.swift:64`、`:111`（远程命令控制者登记 `:125`）。

## 5. 弹幕解析与轨道分配

- `DanmakuParser.swift:42-49`：首字符 `<` 走 Bilibili XML，否则 DPlayer JSON，均失败返回空。
- XML 取 `p` 前两项 time/mode，第 4 项十进制颜色（`:63-73`）；空文本或非法 time/mode 跳过。
- JSON 将 right/top/bottom/left 映射为 mode 1/5/4/6（缺省 right），color 支持数字或 `#` 字符串（`:85-106`）；十进制转 `#RRGGBB`（`:111-113`）；id 为序号。
- `DanmakuLaneAllocator`（`Sources/LegadoCore/Media/DanmakuLaneAllocator.swift:24`）：输入弹幕条目与滚动/固定轨道数，输出三个区域的 `id → 轨号`。规则：滚动弹幕占中段轨区，顶部/底部固定弹幕各占靠边轨区，三者互不干扰；同一区域同轨的展示窗口（滚动 8s / 固定 4s，可按 `Timing` 注入）不得重叠；无空闲轨道时复用最早释放的轨道（`Sources/LegadoCore/Media/DanmakuLaneAllocator.swift:84`），保证不丢弹幕。
- 分配是纯逻辑且顺序无关（内部按触发时间排序），App 侧只需按模式取对应区域的轨号换算纵向坐标（`App/Views/Media/DanmakuView.swift:111`、`:210`）。

## 6. 依赖

- Rss 模型/仓库：`Sources/LegadoCore/Data/Records/Rss.swift:5`、`:147`、`Sources/LegadoCore/Data/Repositories/RssRepository.swift:33`、`:57`；`HttpTTS` 模型：`Sources/LegadoCore/Data/Records/System.swift:53`。
- `RssSourceImporter` 由导入服务持久化 RSS 配置（`Sources/LegadoCore/WebBook/ImportService.swift:62`），App 通过 `importContent` 调用该服务（`App/DI/Container.swift:458`），局域网服务也直接解析 RSS 配置（`App/WebServerController.swift:216`）。
- 三模块 Core 源文件不依赖 Parsers。

## 7. 当前状态与限制

- 注释明确的 v1 边界：`ruleArticles`/`ruleNextPage` 未实现（RSS，见 `08-rss.md`），JS 动态分类留 v2。
- `sortUrl` 无导入/编辑入口（`RssSourceImporter.swift:23-32`；`App/Views/RssEditViews.swift:10-24`、`:84-94`），多分类实际不可达。
- RSS 正文仅用 content/description 纯文本，`ruleContent` 不参与（`App/Views/RssViews.swift:470`）；源 `header` 未用于抓取。
- 队列自然结束统一走 `TtsController.onComplete`，手动 stop / jump / restart 通过会话身份取消旧回调；异步续章调用方必须在等待结束后重新比较 `sessionID`（`Sources/LegadoCore/Tts/TtsController.swift:103`、`:199`、`:232`）。
- 音频无进度 / 时长 / seek API；结束通知限定当前 `AVPlayerItem`（`Sources/LegadoCore/Media/AudioPlayerController.swift:5`、`:67`）。
- 远程命令与音频中断只在编译级验证：耳机键/锁屏键、来电中断的真实设备行为未实测（需要真机 + 系统来电/蓝牙耳机）。
- 目标模块无 FIXME/版权合规注释，亦无内容授权校验。

## 8. 测试覆盖

- `Tests/LegadoCoreTests/P3AndP4Tests.swift:196`：`TtsController`；`P4P5Tests.swift:68`：`HttpTts`；`P5RemainderTests.swift:170`：`AudioPlaylist`；`DanmakuParserTests.swift:6`。
- `MediaStateMachineTests.swift:40`：装载态、暂停 / 停止 / 换列表后迟到完成、重复段完成、旧系统语音回调；`:130` 起以真实 `AVFoundationAudioPlayer` / `AVPlayerItem` 验证外部 / 旧 item 与暂停 / stop 通知；`:276` 起覆盖会话身份、自然结束、idle stop 与定时停止。
- `HttpTtsSessionTests.swift:103`：真实引擎、客户端和 URLSession，以 URLProtocol 控制迟到响应；覆盖停止取消、旧播放器身份、下载暂停、暂停期间失败及自然结束后恢复。真实音频字节解码，仅声音输出替换为确定性 Fake（`Tests/LegadoCoreTests/HttpTtsSessionTests.swift:259`、`:280`；`Tests/LegadoCoreTests/MediaStateMachineTests.swift:215`）。
- `ReadAloudMapperTests.swift:5`；`TtsAudioInterruptionPolicyTests.swift:5`：中断恢复判定（播放中被打断才恢复、系统不建议恢复不恢复、已非暂停不重复恢复、手动暂停撤销恢复）；`:48` 起：`AudioCommandOwnership` 接管 / 释放回退 / 重复登记去重。
- `DanmakuLaneAllocatorTests.swift:5`：同轨窗口不重叠、滚动与顶部/底部固定分区、空闲轨与最早释放轨复用、空输入与 0 轨道、未知模式回退、分配顺序无关。
- 未覆盖系统实际发声、真实 HTTP 服务及真机后台音频/耳机键、真机来电中断；系统语音测试控制 synthesizer 投递，音频通知测试使用真实 item 手动投递结束通知（`Tests/LegadoCoreTests/MediaStateMachineTests.swift:34`、`:130`；`HttpTtsSessionTests.swift:69`）。UI 结构覆盖 `Tests/LegadoUITests/LegadoUITestsFeatureFlows.swift:58`、`Tests/LegadoUITests/LegadoUITestsPhase1.swift:144`、`Tests/LegadoUITests/LegadoUITestsReaderRegression.swift:220`。

## 9. 关键锚点

- `Sources/LegadoCore/Tts/TtsController.swift:103` — 公开朗读 `sessionID`
- `TtsController.swift:129` — `start` 逐段朗读入口
- `TtsController.swift:166` — `jump` 使旧会话失效
- `TtsController.swift:153` — `stop` 使旧会话失效（包括 idle）
- `TtsController.swift:108` — `onComplete`（自然结束）
- `TtsController.swift:232` — `speakNext` 段推进 / 结束并保留会话身份
- `Sources/LegadoCore/Tts/HttpTtsEngine.swift:36` — 保存任务、请求身份及回调快照
- `HttpTtsEngine.swift:75` — 取消请求与播放器
- `HttpTtsEngine.swift:99` — 播放器实例与请求身份校验
- `HttpTtsEngine.swift:113` — `{{speakText}}` URL 构建
- `Sources/LegadoCore/Media/AudioPlayerController.swift:67` — 只观察当前 item
- `AudioPlayerController.swift:110` — `isLoaded` 装载态
- `AudioPlayerController.swift:144` — `playPause` 未装载先 play
- `AudioPlayerController.swift:196` — 按播放模式自动切歌及状态校验
- `Sources/LegadoCore/Media/DanmakuParser.swift:42` — XML/JSON 格式判定入口
- `App/DI/TtsViewModel.swift:74` — `onComplete` 触发自动续章
- `App/Views/Reader/ReaderContainerView.swift:599` — 按会话身份自动切章并续读
- `App/DI/TtsViewModel.swift:146` — `ReadAloudMapper` 高亮映射构建
- `App/Views/Reader/ReaderView.swift:670` — 按朗读句自动翻页
- `App/AudioSessionManager.swift:20` — 后台音频会话配置
- `App/AudioSessionManager.swift:32` — 音频中断通知转发（主线程）
- `App/AudioNowPlayingManager.swift:36` — 远程命令控制者登记
- `App/AudioNowPlayingManager.swift:94` — 只执行当前控制者的回调
- `Sources/LegadoCore/Media/AudioCommandOwnership.swift:17` — 远程命令控制权栈
- `Sources/LegadoCore/Tts/TtsAudioInterruptionPolicy.swift:9` — 中断恢复判定
- `App/Info.plist:110` — `UIBackgroundModes audio`
