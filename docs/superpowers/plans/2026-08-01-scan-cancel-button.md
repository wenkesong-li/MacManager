# Scan Cancel Button (№3) Implementation Plan

> **历史资料 · Archived design**
> 版本、议题、PR 编号和任务清单来自上游历史记录，示例命令仅供回溯。Mac Manager 现行流程见[贡献指南](../../../CONTRIBUTING.md)和[发布指南](../../RELEASING.md)。

**Goal:** Cancel button on Smart Scan and Duplicates scanning UI; return to idle cleanly.

**Architecture:** `ScanCoordinator.cancel()` + watch-task cancel for Smart Scan; retained `scanTask` for Duplicates. Post-await cancel check in coordinator.

**Tech Stack:** Swift 6, SwiftUI, XCTest
