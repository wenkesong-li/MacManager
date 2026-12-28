# Forget Saved Wi-Fi (№50) Implementation Plan

> **历史资料 · Archived design**
> 版本、议题、PR 编号和任务清单来自上游历史记录，示例命令仅供回溯。Mac Manager 现行流程见[贡献指南](../../../CONTRIBUTING.md)和[发布指南](../../RELEASING.md)。

**Goal:** Protection module to list preferred Wi-Fi networks and forget selected ones via `networksetup` + admin prompt.

**Architecture:** Pure parse/command builders in MacCleanKit; Process/osascript injected in MacClean; SwiftUI list + confirm.

**Tech Stack:** Swift 6, SwiftUI, XCTest, `networksetup`, `MaintenanceShell`

## Global Constraints

- One feature per PR (CONTRIBUTING).
- Business logic in MacCleanKit; I/O in MacClean with injected runners.
- SSIDs never concatenated unquoted into a shell string.
- No telemetry / network.
- `L10n.tr(zh, en, ru)` for new copy.

## Files

| File | Role |
|---|---|
| `Sources/MacCleanKit/PreferredWiFi.swift` | Model, parser, commands |
| `Tests/MacCleanKitTests/PreferredWiFiTests.swift` | Parser + quoting |
| `Sources/MacClean/Modules/WiFi/PreferredWiFiClient.swift` | Process + admin |
| `Sources/MacClean/Views/Protection/WiFiNetworksView.swift` | UI |
| `Sources/MacClean/Views/Sidebar/SidebarView.swift` | New item |
| `Sources/MacClean/App/ContentView.swift` | Route |
| `Tests/MacCleanTests/PreferredWiFiClientTests.swift` | Injected I/O |

## Tasks

- [x] RED/GREEN Kit parser + commands
- [x] RED/GREEN client
- [x] Sidebar + view
- [x] `swift test` (702 passed, 3 skipped, 0 failures)
- [ ] PR
