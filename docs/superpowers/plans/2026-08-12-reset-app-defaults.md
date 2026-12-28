# Reset App to Defaults (№52) Implementation Plan

> **历史资料 · Archived design**
> 版本、议题、PR 编号和任务清单来自上游历史记录，示例命令仅供回溯。Mac Manager 现行流程见[贡献指南](../../../CONTRIBUTING.md)和[发布指南](../../RELEASING.md)。

**Goal:** Real “Reset to Defaults” in the Uninstaller: trash caches/prefs/saved state, keep the app.

**Architecture:** Pure `AppResetPolicy` in MacCleanKit; `AppReset.plan` in MacClean (mirrors `AppUninstaller`); UninstallerView confirmation + `CleanActions.executeUserClean`.

**Tech Stack:** Swift 6, SwiftUI, XCTest, SafetyGuard, CleaningEngine

## Global Constraints

- One feature per PR (CONTRIBUTING).
- Business logic in MacCleanKit; I/O stays in MacClean.
- File deletion only via SafetyGuard + CleaningEngine (`.trash`, never `.dryRun`).
- No force unwraps in production code.
- New strings via `L10n.tr(zh, en, ru)`.
- Do not modify `SafetyGuard` protected-path lists.

## Files

| File | Role |
|---|---|
| `Sources/MacCleanKit/AppResetPolicy.swift` | Pure classify / filter |
| `Sources/MacClean/Views/Applications/AppReset.swift` | Plan from selection |
| `Sources/MacClean/Views/Applications/UninstallerView.swift` | Button + alert + action |
| `Tests/MacCleanKitTests/AppResetPolicyTests.swift` | Classification + adversarial |
| `Tests/MacCleanTests/AppResetTests.swift` | Plan never includes bundle / user data |

## Tasks

- [x] Spec written
- [x] RED: AppResetPolicyTests
- [x] GREEN: AppResetPolicy
- [x] RED: AppResetTests
- [x] GREEN: AppReset.plan
- [x] Wire UninstallerView
- [x] `swift test` full suite (684 passed, 3 skipped, 0 failures)
- [ ] PR
