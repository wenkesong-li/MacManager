# 参与 Mac Manager 开发

[项目首页](https://github.com/wenkesong-li/MacManager#readme) · [合并请求](https://github.com/wenkesong-li/MacManager/pulls) · [安全反馈](SECURITY.md) · [验证清单](docs/TESTING.md)

欢迎改进功能、修复问题、补充操作说明和更新示例图。请用虚构数据说明使用场景、原有行为和预期结果。可能涉及数据丢失、越权或泄露凭据的问题，请先按[安全反馈说明](SECURITY.md)私下报告。

在 3.0 首次提供且权利人有权许可的原创内容仅限非商业使用。旧版内容与第三方组件保留各自原有许可，具体范围见 [LICENSE](LICENSE)。引入代码、字体、图标、模型或样例前，请核实使用及分发权，说明来源、适用许可与需要保留的声明。

## 本地准备

需要 macOS 14 或更高版本、支持 Swift 6 的工具链及 Python 3。运行 XCTest 和验证通用构建建议使用完整 Xcode。第一次解析依赖需要获取 GRDB 和 Sparkle，请保留 [Package.resolved](Package.resolved) 中锁定的依赖版本，变更依赖时一起复核许可。

```bash
git clone https://github.com/wenkesong-li/MacManager.git
cd MacManager
git switch -c feature/local-change
swift build
bash scripts/check-version-sync.sh
```

只想体验软件时，请到 [Releases](https://github.com/wenkesong-li/MacManager/releases/latest) 查看最新安装包、支持的芯片和签名说明。需要验证菜单栏、访达扩展或权限时，请在独立测试账户中构建完整应用。

```bash
LOCAL_SIGNING_IDENTITY=- SPARKLE_FEED_URL= SPARKLE_PUBLIC_ED_KEY= \
  BUILD_ARCHS="--arch $(uname -m)" bash scripts/build-dmg.sh --app-only
app="$(cat .build/last-app-path)"
codesign --verify --deep --strict "$app"
bash scripts/check-network-surface.sh "$app"
```

这条命令只生成当前架构的临时签名应用，显式关闭稳定更新渠道。它不安装应用，也不生成 DMG。应用标识符与正式版相同，签名可能不同。请在独立测试环境检查登录项、文件关联、辅助功能、访达扩展和电源助手。重启现有应用会清空临时剪贴板历史，并可能中断由它托管的服务。

## 从哪里改起

| 目标 | 文件或目录 |
| --- | --- |
| 查找主程序、依赖和可执行文件名 | [Package.swift](Package.swift) |
| 工作区、工具目录与深链接 | [SidebarItem.swift](Sources/MacCleanKit/SidebarItem.swift)、[SidebarLayout.swift](Sources/MacClean/Views/Sidebar/SidebarLayout.swift)、[WorkspaceDock.swift](Sources/MacClean/Views/Sidebar/WorkspaceDock.swift)、[ContentView.swift](Sources/MacClean/App/ContentView.swift) |
| 主题、控件与键盘焦点 | [ManagerTheme.swift](Sources/MacCleanKit/ManagerTheme.swift)、[共用视图](Sources/MacClean/Views/Shared)、[设置](Sources/MacClean/Views/Settings) |
| 页面交互与菜单栏 | [Views](Sources/MacClean/Views)、[ManagerStatus.swift](Sources/MacClean/Services/ManagerStatus.swift) |
| 截图、录屏、OCR 与图片预览 | [采集模块](Sources/MacClean/Modules/Captures)、[预览与文件关联](Sources/MacClean/Views/Captures) |
| 访达增强与系统右键菜单 | [访达窗口](Sources/MacClean/Views/Finder)、[访达扩展](Extensions/MacManagerFinder) |
| 开发资源、应用部署、服务与终端版本 | [Modules/DiskHogs](Sources/MacClean/Modules/DiskHogs)、[版本目录](Sources/MacClean/Modules/DiskHogs/VersionCatalog.swift)、[终端配置](Sources/MacClean/Modules/DiskHogs/ToolchainProfile.swift) |
| Skill 管理、AI 缓存与构建 | [Skills](Sources/MacClean/Modules/Skills)、[AIBuildInventory.swift](Sources/MacClean/Modules/DiskHogs/AIBuildInventory.swift) |
| 合盖控制与电源助手 | [KeepAwake.swift](Sources/MacClean/Services/KeepAwake.swift)、[MacManagerLid](Sources/MacManagerLid)、[LidBridge](Sources/LidBridge) |
| 清理目标、复核与执行 | [SafetyGuard.swift](Sources/MacCleanKit/SafetyGuard.swift)、[CleaningEngine.swift](Sources/MacClean/Core/Cleaner/CleaningEngine.swift) |
| 应用自身的更新和安装时序 | [SelfUpdateController.swift](Sources/MacClean/Services/SelfUpdateController.swift)、[更新指南](docs/IN_APP_UPDATES.md) |
| 站点和产品说明 | [website](website)、[README.md](README.md) |

源码中的 `MacClean` 和 `MacCleanKit` 是 Swift 模块名。对外使用 **Mac Manager**，仓库与主可执行文件使用 `MacManager`。菜单名称以界面显示为准。更改标题时保留已有路由、快捷键注册顺序和用户保存的工具布局。可用 `macmanager://module/settings` 验证深链接。项目标识符、偏好设置和签名关系到升级兼容性，修改前请说明迁移方案。

## 实现约定

- SwiftUI 状态在主线程更新。把文件遍历、进程查询和网络等待移出视图刷新路径，让长任务可取消。
- 交互改动兼顾冰川、极夜和晨曦的浅色与深色模式。检查小窗口、键盘焦点、可访问名称和减少动效设置。筛选器可复用 [ToolFilter](Sources/MacClean/Views/Shared/ToolFilter.swift)。
- 把可独立验证的判断逻辑放进 `MacCleanKit`，将文件读取、时间和应用查询作为参数传入。可参考 [PlistJunkFilter.swift](Sources/MacCleanKit/PlistJunkFilter.swift)。
- 新的清理入口沿用现有保护、复核和确认流程。界面要说明哪些内容会进入废纸篓、哪些操作无法恢复。
- 开发服务区分受管进程、外部实例和包管理器服务。扫描时不要执行找到的程序，不要用进程名批量停止服务。把发现版本、安装软件和切换新终端默认版本分成独立操作。
- 更改服务配置前校验文件归属与最新状态。改密时保持原有身份验证、进程归属和回环地址检查，避免把密码、令牌或完整响应写入命令行、日志和错误提示。
- 新增网络访问时说明触发条件、目标、发送字段与停止方式。同步检查[网络审计脚本](scripts/check-network-surface.py)，不要将凭据和个人信息写入输出。
- 制作示例图时使用演示目录和样例数据，检查用户名、路径、剪贴板、服务配置和屏幕通知。优先使用可复现的真实界面。

## 提交前

1. 对照[验证清单](docs/TESTING.md)记录通过的项目、环境限制和未覆盖的风险。
2. 检查 `git diff --check` 和实际变更。提交说明用简短的动词短语，排除本机偏好、签名文件、测试数据和构建产物。
3. 在[合并请求](https://github.com/wenkesong-li/MacManager/pulls)中写明变更范围、复现方法和验证结果。仅在有助于复核时附脱敏截图。普通改动无需创建发布标签。
4. 发布维护者按[发布指南](docs/RELEASING.md)核对版本、签名和更新渠道。

新增依赖时同步核对[打包许可脚本](scripts/package-licenses.sh)和[应用内许可页](Sources/MacClean/Views/Settings/LicenseReader.swift)，保留适用的版权、许可与署名文件。
