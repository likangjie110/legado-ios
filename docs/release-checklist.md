# 发布前检查清单 (Release Checklist)

> 适用:legado-ios 首个公开发布(或 TestFlight)前。
> 状态:📋 待执行(按顺序执行,每项完成后打勾)

## 1. 真机验证(6.2 · 必须有设备)

| # | 验证项 | 通过标准 | 备注 |
|---|---|---|---|
| 1 | 音量键翻页 | 非编辑态阅读时音量键可翻页(设置开启) | 需真机(模拟器无音量键) |
| 2 | 横竖屏锁定 | 阅读器锁定方向设置生效,支持锁定当前方向 | 真机旋转测试 |
| 3 | Cloudflare 真实挑战 | 访问 CF 站点→「验证中」→自动通过或出现「手动完成」提示 | mock 测试已过,真机待验 |
| 4 | 书源登录 Cookie 桥接 | 真实登录页(含验证码)登录后,书源请求自动带 Cookie | 关注 HttpOnly/跨域/期限 |
| 5 | 后台 TTS/音频锁屏控制 | 锁屏控制条、耳机键、后台播放 | AVFoundation 后台模式 |
| 6 | 音频书真实源播放 | 导入 bookSourceType=1 书源,搜索→详情→播放 | content rule 链路 |
| 7 | 视频书真实源播放+弹幕 | 导入 bookSourceType=4 书源,弹幕显示 | 类型映射 4→3 验证 |
| 8 | 壁纸/主题真机观感 | 深浅色切换、壁纸模糊、非透明页面表现 | List/Form 背景待优化项 |

## 2. 签名与构建(需开发者账号)

| # | 项 | 当前状态 | 待办 |
|---|---|---|---|
| 1 | Bundle ID | `io.legado.app` + widget/share 后缀 | 确认唯一、可注册 |
| 2 | App Group | `group.io.legado.app`(entitlements 已有) | 确认与签名证书匹配 |
| 3 | DEVELOPMENT_TEAM | 未配置(project.yml 无) | `xcodegen` 前配置或 Xcode 选择团队 |
| 4 | 签名方式 | 未配置 | 发布: App Store 证书;TestFlight: 开发证书 |
| 5 | 版本号 | CFBundleShortVersionString 1.0 / Build 1 | 发布前 bump |
| 6 | 隐私权限文案 | 相册(Add)+ 局域网(NSLocalNetworkUsageDescription)| 核对 Info.plist 完整 |
| 7 | 合规 | 免责声明已内置(首启隐私协议+About) | 复查 App Store 审核条款(尤其媒体源用户生成内容) |

> ⚠️ 首次/CI 构建需联网获取 SnapshotTesting 及其传递依赖（已固化在 `XcodePackages/Package.resolved`，由 `xcodegen generate` 写入生成工程的 workspace；联网不满足会导致 snapshot 相关依赖解析失败）。

## 3. 内容与合规

- ✅ 首启「隐私与免责声明」:App 不提供内容、媒体内容版权归原作者(2026-08-25 补充)
- ✅ About 页免责声明
- ⚠️ 媒体书源(音频/视频)内容来源多为第三方,发布说明中建议明确「仅供学习研究」
- ⚠️ HTML 渲染/WebView 安全:已禁用 JS 注入依赖,检查书源导入的 JSON 是否有 XSS 面(低风险)

## 4. 最终验证门禁(全绿才可发)

- [ ] `swift test` 498+ 全绿
- [ ] `xcodebuild build` BUILD SUCCEEDED(3 个 target:App/Widget/Share)
- [ ] UI 全量 34 用例通过(含 en 校对 testEnglishUICoverage)
- [ ] Reviewer 复审通过(当前批次:确认无 P0/P1)
- [ ] 真机清单(第 1 节)逐项通过

## 5. 已知遗留(不阻塞发布,建议跟踪)

2026-11-01 已关闭：弹幕同轨重叠避让（`DanmakuLaneAllocator`）、音频书未解析章下载占位 URL（逐章解析真实地址）、RSS 子资源黑白名单（`WKContentRuleList`）。

仍保留：
- 歌词逐行同步（当前平铺展示，未做逐行高亮）
- 替换 JS「超时不中断线程」（有界占用，已知实现限制）
- feed 多章模式朗读高亮（单章模式高亮与「朗读时自动翻页」开关已提供）
- 壁纸 sheet 呈现页背景仍不透明
- 控制中心磁贴（iOS 无对应 API，价值低，不移植）
- 真机专项见第 1 节（耳机键 / 来电中断 / 后台 TTS / 真实书源）
