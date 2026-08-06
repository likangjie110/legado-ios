# legado-ios

把 **legado-E**（Android 阅读 App，Kotlin）改造为 iOS 原生阅读 App 的新项目。**重写为主、复用为辅**：书源 JS 规则生态与 Vue3 Web 管理界面可复用，Android 技术栈按 iOS 生态重写。

> 本仓库由 legado-E 派生，遵循 **GPL-3.0**（见 LICENSE）。

## 技术选型（已确认）

- Swift 5.9+ / **SwiftUI**（iOS 16+）
- **GRDB**（SQLite 封装，数据层，等价 Android Room）
- **JavaScriptCore**（书源 JS 引擎，等价 Android Rhino）— P1 引入
- URLSession / Kingfisher / AVFoundation 等按阶段引入

## 结构

```
├── Package.swift              # SwiftPM：LegadoCore（数据层，可独立 swift test）
├── Sources/LegadoCore/
│   ├── Data/                  # GRDB：Database、Migrations、Records/、Repositories/
│   │   ├── Records/           # 21 个实体 Record（对齐 Room schema v89）
│   │   └── Repositories/      # 数据访问层（对齐 Android 21 个 DAO）
│   └── Resources/schema-v1.sql# 建表 SQL（由 Android 89.json 自动生成）
├── App/                       # SwiftUI 壳（需 Xcode 构建）
├── project.yml                # XcodeGen 定义（生成 Legado.xcodeproj）
├── Tests/LegadoCoreTests/     # 数据层单测
└── docs/migration-map.md      # Android → iOS 映射明细
```

## 构建与验证

**数据层（无需 Xcode，macOS 直接跑）**：

```bash
swift build          # 编译 LegadoCore
swift test           # 数据层单测（迁移/CRUD/级联/位掩码/Cache）
```

**App（需安装 Xcode 16+）**：

```bash
brew install xcodegen
xcodegen generate                 # 由 project.yml 生成 Legado.xcodeproj
xcodebuild -scheme Legado -destination 'generic/platform=iOS Simulator' build
```

## 迁移路线（P0–P6）

| 阶段 | 内容 | 状态 |
|---|---|---|
| P0 | 项目骨架 + 数据层（GRDB schema/records/repositories + 单测） | ✅ |
| P1 | 规则引擎 analyzeRule + JavaScriptCore 书源 JS 引擎 + java 桥 | ✅ |
| P2 | 书源搜索 / 发现 / 书籍详情（AnalyzeUrl + WebBook） | ✅ |
| P3 | 阅读器 + 文本解析（TXT/EPUB/分页）+ 书架数据流接线 | ✅ |
| P4 | TTS（AVSpeech 队列 + HTTP TTS + 后台播放）+ 书源管理 UI | ✅ |
| P5 | 备份（含 Android zip 兼容）/WebDAV/下载/局域网 Web 服务器（Vue3 前端）/音视频漫画 | ✅ |
| P6 | Widget / App 图标 / 深链 / TestFlight 准备（docs/release.md） | ✅（发布需账号签名） |

详见计划文档与 `docs/migration-map.md`。
