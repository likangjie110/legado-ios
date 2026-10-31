# Architecture

## Product and build shape

legado-ios is a native iOS rewrite of the Android reader. The workspace has one SwiftPM product, `LegadoCore`, plus XcodeGen targets for the App, Widget, Share extension, UI tests, snapshots, and an iOS Core test bundle. `Package.swift` is the Core dependency and resource source of truth; `project.yml` is the Xcode target source of truth (`Package.swift:11-26`, `project.yml:22-35`, `project.yml:88-119`, `project.yml:138-181`).

The Core target imports Foundation, CoreText / CoreGraphics, JavaScriptCore, AVFoundation, Network, and WebKit, in addition to GRDB, SwiftSoup, Fuzi, and ZIPFoundation. The import inventory is visible under `Sources/LegadoCore/`. UIKit, SwiftUI, and AppKit are prohibited in Core; platform UI work belongs in App. Update this allow-list when dependencies change (`Sources/LegadoCore/Reader/PageLayoutEngine.swift:1-2`, `Sources/LegadoCore/WebBook/WebJsExecutor.swift:1-9`, `Sources/LegadoCore/WebServer/LegadoWebServer.swift:1-2`).

```mermaid
flowchart TD
  App[SwiftUI App] --> Core[LegadoCore]
  Widget[Widget extension] --> Core
  Core --> Infra[GRDB · SwiftSoup · Fuzi · ZIPFoundation]
  Share[Share extension] --> Inbox[ShareImportInbox source]
  CoreTests[SwiftPM Core tests] --> Core
  UITests[XCUITest] --> App
  SnapshotTests[Snapshot tests] --> App
```

The Share target compiles `Sources/LegadoCore/Data/ShareImportInbox.swift` directly; it does not depend on the whole `LegadoCore` product (`project.yml:112-136`). App and Widget link the Core product (`project.yml:73-75`, `project.yml:93-95`). The App Group is the persistence and file handoff seam for the App, Widget, and Share extension (`App/Legado.entitlements:5-7`, `Widget/LegadoWidget.entitlements:5-7`, `Share/LegadoShare.entitlements:5-7`).

## Dependency direction

- App and Widget may depend on Core. Core must not depend on SwiftUI, UIKit, or AppKit. The existing system-framework imports listed above support Core capabilities; new imports need a documented reason. Platform UI and font construction belongs in App adapters.
- Core feature domains depend on Core data, HTTP, parser, and rule abstractions. Feature code reads and writes persisted data through Repository types and the shared `AppDatabase` (`Sources/LegadoCore/Data/Database.swift:9-18`, `Sources/LegadoCore/Data/Repositories/BookRepository.swift:5`).
- `App/DI/Container.swift` is the composition root: it creates repositories and connects them to App-facing services (`App/DI/Container.swift:7-18`). App views call these interfaces; domain behavior stays in Core.
- Share accepts text or one URL and writes a task through the shared Foundation inbox implementation; the App consumes the task and owns database import (`Share/ShareViewController.swift:117`, `Sources/LegadoCore/Data/ShareImportInbox.swift:8`, `App/DI/Container.swift:236-240`).
- No cyclic package dependency is declared. `scripts/check_architecture.py` enforces the allowed target and import edges; update its rules and tests with any approved boundary change.

## Core domains

| Domain | Location | Responsibility |
|---|---|---|
| Data | `Sources/LegadoCore/Data/` | GRDB queue, schema migrations, records, repositories, App Group file coordination |
| Engine | `Sources/LegadoCore/Engine/` | Rule parsing, document adapters, JavaScript execution and budgets |
| WebBook | `Sources/LegadoCore/WebBook/` | Source rules, search/detail/TOC orchestration, import and compatibility |
| HTTP | `Sources/LegadoCore/Http/` | URLSession transport, response normalization, TLS policy |
| Parsers | `Sources/LegadoCore/Parsers/` | TXT/EPUB reading, decoding, content processing and chapter storage |
| Reader | `Sources/LegadoCore/Reader/` | Page ranges, reader state, navigation and pre-download policy |
| TTS / Media / RSS | `Sources/LegadoCore/Tts/`, `Media/`, `Rss/` | Speech, playback helpers, danmaku parsing, feed operations |
| Backup / WebServer | `Sources/LegadoCore/Backup/`, `WebServer/` | Import/export, WebDAV, progress sync, local HTTP/WebSocket server |

`AppDatabase` owns one `DatabaseQueue`; schema changes are registered as new migrations (`Sources/LegadoCore/Data/Database.swift:9-18`, `Sources/LegadoCore/Data/Migrations.swift:13-35`). `BookRepository` and peer repositories encapsulate GRDB operations so feature flows do not edit schema or issue SQL independently.

## Reader pagination seam

`PageLayoutEngine` uses CoreText to wrap text and returns `ReaderPage` ranges in Swift `Character` offsets (`Sources/LegadoCore/Reader/PageLayoutEngine.swift:71-101`). `ReaderPaginationFont` carries a `CTFont` and baseline line height; its CoreText system-font factory supports SwiftPM callers (`PageLayoutEngine.swift:4-21`). The App adapter maps the selected UIKit font design to CoreText and supplies `UIFont.systemFont.lineHeight`, preserving the previous iOS measurement inputs (`App/Views/Reader/ReaderPaginationFontAdapter.swift:1-32`). `ReaderView` calls that adapter when recalculating pages (`App/Views/Reader/ReaderView.swift:693`). The architecture check rejects UIKit, SwiftUI, and AppKit imports under `Sources/LegadoCore/` (`scripts/check_architecture.py:23-29`).

## Verification map

- Core package and tests: `Package.swift:1-52`; run `swift build` and `swift test`.
- App, Widget, Share and UI test targets: `project.yml:22-201`; generate with `xcodegen generate`, then build the Legado scheme.
- Core tests run via SwiftPM. The Xcode `LegadoCoreTests` bundle is not in the scheme because its link setup is unresolved (`project.yml:138-152`, `project.yml:187-200`).
- UI / snapshots require Xcode and a simulator. Preserve signing and App Group entitlements (`project.yml:73-86`, `project.yml:168-185`).
- Current test gaps and environment requirements live in `docs/client_doc/16-testing.md`; CI decisions live in `docs/CI.md`.
