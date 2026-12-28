# Keyboard Shortcuts (№9) Implementation Plan

> **历史资料 · Archived design**
> 版本、议题、PR 编号和任务清单来自上游历史记录，示例命令仅供回溯。Mac Manager 现行流程见[贡献指南](../../../CONTRIBUTING.md)和[发布指南](../../RELEASING.md)。

**Goal:** ⌘R scan, ⌘K clean (when results), ⌘1–9 sidebar jump.

**Architecture:** Pure `SidebarItem` digit mapping + `AppState` shortcut nonces. `moduleIsSelected` environment + shared view modifier. Commands in `MacCleanApp`.

**Tech Stack:** Swift 6, SwiftUI, XCTest
