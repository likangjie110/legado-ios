# legado-ios 项目开发文档索引（docs/client_doc）

> 状态：目录与链接于 2026-10-31 核验；各模块内容的核验日期见对应文首，不表示本轮重读全部模块。
> 来源：`Sources/`、`App/`、`Share/`、`Widget/`、`Tests/` 与当前模块文档清单。
> 维护：本目录为编号式模块文档，一篇一个模块；改代码前先读对应文档，改完同批更新。规则见根目录 `AGENTS.md`。

## 阅读顺序

| 编号 | 文档 | 覆盖范围 | 状态 |
|---|---|---|---|
| 00 | [项目总览](00-overview.md) | 定位、技术栈、分层架构、目录结构、构建/测试、里程碑与当前状态 | 已核实 |
| 01 | [数据层](01-data-layer.md) | GRDB、schema v89、21 实体 + 1 视图、7 Repository、App Group | 已核实 |
| 02 | [规则引擎](02-rule-engine.md) | AnalyzeRule、Regex/JsonPath/Jsoup/XPath、JavaScriptCore、java 桥 | 已核实 |
| 03 | [书源调度](03-webbook.md) | AnalyzeUrl、搜索/发现/详情/目录/正文、导入/检测、聚合 | 已核实 |
| 04 | [网络与基础服务](04-http-foundation.md) | HttpClient、CustomHosts、Image/Theme/Dict/Update | 已核实 |
| 05 | [本地解析器](05-parsers.md) | 编码探测、TXT/EPUB、本地/远程导入、正文净化、章节缓存 | 已核实 |
| 06 | [阅读引擎](06-reader-engine.md) | 分页算法、自动翻页、预下载、朗读映射、繁简/漫画滤镜 | 已核实 |
| 07 | [朗读与媒体核心](07-tts-media-core.md) | TTS 队列、HTTP TTS、音频播放列表、弹幕解析 | 已核实 |
| 08 | [RSS](08-rss.md) | 抓取/分页、源导入、URL 过滤、分类解析 | 已核实 |
| 09 | [备份与同步](09-backup-sync.md) | JSON 备份、Android zip 兼容、WebDAV、下载与导出、进度同步 | 已核实 |
| 10 | [局域网 Web 服务](10-webserver.md) | NWListener HTTP/1.1、JSON API、WebSocket、Vue3 静态站 | 已核实 |
| 11 | [App 壳层](11-app-shell.md) | 启动、DI、路由/深链、全局服务、主题 | 已核实 |
| 12 | [App 主界面](12-app-ui-core.md) | 书架/搜索/发现/详情/换源/书源管理/RSS/设置 | 已核实 |
| 13 | [阅读器 UI](13-reader-ui.md) | ReaderContainer/ReaderView、分页接线、进度、TTS、自动翻页 | 已核实 |
| 14 | [媒体 UI](14-media-ui.md) | 音频/漫画/视频分派、悬浮窗、弹幕渲染、滤镜 | 已核实 |
| 15 | [Widget 与 Share](15-widget-share.md) | WidgetKit、Share 扩展、App Group、深链 | 已核实 |
| 16 | [测试体系](16-testing.md) | Core/App 两层测试、mock 基础设施、覆盖映射、已知缺口与实测结果 | 已核实 |
| 17 | [书源兼容性矩阵](17-book-source-compatibility.md) | 规则能力/书源字段的支持、部分支持、不支持矩阵与回归样本 | 已核实 |

## 与 docs/ 其他文档的关系

- `docs/roadmap.md`、`docs/gap-analysis.md`、`docs/migration-map.md`、`docs/aegis/` 是**规划与历史记录**，保留原始口径，不迁入本目录。
- `docs/testing.md` 是环境搭建与测试运行手册；`16-testing.md` 只描述测试架构与当前覆盖，两者互补。
- 本目录文档只保留**当前态口径**；过程记录留在 roadmap/aegis 原处。
