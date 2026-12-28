# 参与 Mac Manager 开发

[项目首页](https://github.com/wenkesong-li/MacManager#readme) · [合并请求](https://github.com/wenkesong-li/MacManager/pulls) · [安全反馈](SECURITY.md) · [验证清单](docs/TESTING.md)

欢迎改进功能、修复问题、补充操作说明和更新示例图。先在合并请求中描述遇到的场景、原有行为和预期结果。涉及个人文件、账号信息或安全问题时，请先阅读[安全反馈说明](SECURITY.md)。

## 本地准备

需要 macOS 14 或更高版本、支持 Swift 6 的工具链及 Python 3。运行 XCTest 和检查签名建议使用完整 Xcode。第一次解析依赖需要获取 GRDB 和 Sparkle。

```bash
git clone https://github.com/wenkesong-li/MacManager.git
cd MacManager
git switch -c feature/local-change
swift build
bash scripts/check-version-sync.sh
```

只想体验软件时，请到 [Releases](https://github.com/wenkesong-li/MacManager/releases/latest) 查看最新安装包、支持的芯片和签名说明。需要验证菜单栏、访达扩展或权限时，请在独立测试账户中构建完整应用。

```bash
BUILD_ARCHS="--arch $(uname -m)" bash scripts/build-dmg.sh --app-only
app="$(cat .build/last-app-path)"
codesign --verify --deep --strict "$app"
bash scripts/check-network-surface.sh "$app"
```

构建产物的应用标识符与正式版相同。不要在同一账户中将它当作隔离实例启动。替换现有程序会结束当前会话，临时剪贴板历史和托管中的独立服务都会受到影响。

## 从哪里改起

| 目标 | 文件或目录 |
| --- | --- |
| 查找主程序、依赖和可执行文件名 | [Package.swift](Package.swift) |
| 侧栏分组、快捷入口与深链接 | [SidebarItem.swift](Sources/MacCleanKit/SidebarItem.swift)、[ContentView.swift](Sources/MacClean/App/ContentView.swift) |
| 页面交互与菜单栏 | [Views](Sources/MacClean/Views)、[ManagerStatus.swift](Sources/MacClean/Services/ManagerStatus.swift) |
| 开发工具、环境控制和构建清理 | [Modules/DiskHogs](Sources/MacClean/Modules/DiskHogs) |
| 清理目标、复核与执行 | [SafetyGuard.swift](Sources/MacCleanKit/SafetyGuard.swift)、[CleaningEngine.swift](Sources/MacClean/Core/Cleaner/CleaningEngine.swift) |
| 应用自身的更新和安装时序 | [SelfUpdateController.swift](Sources/MacClean/Services/SelfUpdateController.swift)、[更新指南](docs/IN_APP_UPDATES.md) |
| 站点和产品说明 | [website](website)、[README.md](README.md) |

源码中的 `MacClean` 和 `MacCleanKit` 是 Swift 模块名。对外使用 **Mac Manager**，仓库与可执行文件使用 `MacManager`。示例链接使用 `macmanager://module/settings`。项目标识符、偏好设置和签名关系到升级兼容性，修改前请说明迁移方案。

## 实现约定

- SwiftUI 状态在主线程更新。把文件遍历、进程查询和网络等待移出视图刷新路径，让长任务可取消。
- 把可独立验证的判断逻辑放进 `MacCleanKit`，将文件读取、时间和应用查询作为参数传入。可参考 [PlistJunkFilter.swift](Sources/MacCleanKit/PlistJunkFilter.swift)。
- 新的清理入口沿用现有保护、复核和确认流程。界面要说明哪些内容会进入废纸篓、哪些操作无法恢复。
- 开发服务要区分本应用托管的进程和外部进程。扫描时不要执行找到的程序，不要用进程名批量停止服务。
- 新增网络访问时说明触发条件、目标、发送字段与停止方式。同步检查[网络审计脚本](scripts/check-network-surface.py)，不要将凭据和个人信息写入输出。
- 制作示例图时使用演示目录和样例数据，检查用户名、路径、剪贴板、服务配置和屏幕通知。优先使用可复现的真实界面。

## 提交前

1. 对照[验证清单](docs/TESTING.md)记录通过的项目、环境限制和未覆盖的风险。
2. 检查 `git diff --check` 和实际变更。提交说明用简短的动词短语，排除本机偏好、签名文件、测试数据和构建产物。
3. 在[合并请求](https://github.com/wenkesong-li/MacManager/pulls)中写明变更范围、复现方法、验证结果及界面截图。普通改动无需创建发布标签。
4. 发布维护者按[发布指南](docs/RELEASING.md)核对版本、签名和更新渠道。

项目当前没有赞助或会员渠道。提交修复、补充可复现步骤和校对文档都可以帮助其他使用者。
