# Mac Manager 安全与隐私

## 报告问题

如果问题可能导致数据丢失、越权访问、泄露凭据或错误安装更新，请先查看[仓库安全页](https://github.com/wenkesong-li/MacManager/security)。页面提供私密报告入口时，可通过该入口联系维护者。若入口不可用，请使用已核实的私下联系方式，避免在公开合并请求或评论中披露敏感细节。

报告中请提供 Mac Manager 版本、macOS 版本、处理器架构、安装方式、相关权限，以及使用虚构数据复现的最小步骤。不要附带真实剪贴板、屏幕录制、服务密码、密钥、完整日志或个人文件目录。

## 数据与授权

| 场景 | 使用前请确认 |
| --- | --- |
| 清理与卸载 | 检查最终列表和完整路径。移入废纸篓的项目在清空前通常可以恢复，清空废纸篓、文件粉碎等操作可能不可逆。 |
| 截图、录屏与剪贴板 | 仅在使用相应功能时授权，留意画面里的通知、声音和输入内容。重启会清空内存中的临时剪贴板历史。 |
| 菜单栏、辅助功能与访达扩展 | 在系统设置中核对应用身份和权限范围。启用访达菜单后，请在执行文件操作前确认选中项。 |
| 环境控制 | 启动前核对程序路径、配置、端口和登录自启选项。独立服务仅管理由 Mac Manager 自己启动的进程。Homebrew 服务的运行和登录设置由 Homebrew 管理。 |
| 保持唤醒 | 合盖控制涉及系统电源设置和独立后台服务。请在系统授权窗口中核对请求来源。 |
| Skill 管理 | 安装前检查仓库、版本、安装位置和包含的脚本。第三方 Skill 由对应仓库提供。 |

## 哪些功能会联网

- **应用自身更新**。配置了签名更新源的直接安装版使用 Sparkle。默认每天检查一次，自动下载并安装默认关闭，两项可在「设置 → 关于与更新」分别更改。检查会发送常规连接信息和版本标识。更新包地址来自签名清单。未配置签名更新的版本可通过 GitHub 发布页检查版本。
- **其他应用更新**。查询可能访问应用提供的更新地址、Homebrew 软件目录和 App Store 查询接口。应用标识符可用于匹配商店记录。
- **Skill 管理**。查看社区项目、检查更新、安装或更新时可能访问 GitHub 仓库、API 和原始文件地址。
- **恶意软件特征库**。配置 abuse.ch 的 Auth-Key 后手动更新时，客户端向 MalwareBazaar 发送认证信息和查询参数，下载特征数据进行本地匹配。该查询不上传本地文件路径或文件哈希。签名文件命中特征时，macOS 可能联系 Apple 检查签名证书是否已被吊销。
- **本地服务**。启动托管的 MinIO、Nacos 后会检查本机监听端口和回环地址上的就绪接口。服务自身的连接取决于它们各自的配置。

**Certificate checks.** When a signed file matches a MalwareBazaar entry, macOS may contact Apple to check whether its signing certificate was revoked. This request originates in system trust services.

## 核验安装包

从 [Mac Manager Releases](https://github.com/wenkesong-li/MacManager/releases/latest) 获取指定版本。对照该版本的资产摘要和签名说明。不同版本的签名方式可能不同。只有在对应发布记录明确说明 Apple 公证且验证通过时，才能按公证版本处理。

以下命令检查安装后的应用。可将路径替换为挂载映像中的 `Mac Manager.app`。

```bash
app="/Applications/Mac Manager.app"
plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist"
plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist"
codesign --verify --deep --strict --verbose=2 "$app"
codesign -dv --verbose=4 "$app"
spctl --assess --type execute --verbose=4 "$app"
```

主程序标识符应为 `com.wenkesongli.MacManager`。代码签名完整性、系统信任和 Sparkle 更新签名分别检查不同内容。本地签名版本可能通过完整性检查，同时被系统安全策略拦截。若来源、摘要或身份与预期不符，请停止安装并核实来源。

在与安装版本匹配的源码目录执行下面的检查。

```bash
bash scripts/check-network-surface.sh "/Applications/Mac Manager.app"
```

[检查脚本](scripts/check-network-surface.py)会核对应用组件、Sparkle 组件、网络接口、静态地址和内置更新配置。静态检查无法覆盖动态解析的地址、外部服务及 macOS 自身的联网活动。可结合[更新指南](docs/IN_APP_UPDATES.md)和[验证清单](docs/TESTING.md)复核。
