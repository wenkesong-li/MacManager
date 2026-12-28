# Mac Manager

**从菜单栏查看 Mac 状态，管理本地开发服务、截图和文件。** 使用 Swift 6 和 SwiftUI 构建，支持 macOS 14 及以上版本。

[下载 Mac Manager](https://github.com/wenkesong-li/MacManager/releases/latest)　·　[中文使用指南](docs/USER_GUIDE.zh-CN.md)　·　[English](README.en.md)　·　[版本记录](https://github.com/wenkesong-li/MacManager/releases)

[![Mac Manager 首页，查看 CPU、内存、磁盘、网络与常用工具](assets/demo.png)](docs/USER_GUIDE.zh-CN.md)

## 安装与首次使用

1. 在 [Releases](https://github.com/wenkesong-li/MacManager/releases/latest) 中下载对应版本的 `MacManager-版本号.dmg`，打开后将 **Mac Manager.app** 拖入「应用程序」。
2. 打开应用，单击菜单栏 **M** 查看系统状态，双击打开主窗口，右键查看功能列表。
3. 在「设置 → 权限检查」按需授权。在「设置 → 快捷键」中为常用操作分配按键。

> **版本提示**　截图取自 1.38.23 的本地环境。1.38.22 的安装包适用于 Apple Silicon，使用本地代码签名，未经 Apple 公证。直接管理 MinIO 和 Nacos 需要 1.38.23 或更新版本。如果发布页尚未提供该版本，可以按下方步骤从源码构建。

## 在一个窗口里管理开发环境

打开 **开发者管理 → 环境控制 → 快速扫描**。不必等待磁盘大小统计完成，就能在「本地服务」「应用启动」「语言与工具」之间切换。

![本地服务列表，显示 MySQL、Redis、MinIO、Nacos、Nginx 的版本、路径和启动开关](assets/environment.png)

| 想做什么 | 从这里开始 |
| --- | --- |
| 运行本地服务 | 对支持的安装选择「启动」。服务就绪后，可直接打开 MinIO 或 Nacos 控制台。 |
| 登录时自动启动 | 先启用 Mac Manager 的「登录时启动」，再为需要托管的本地服务或应用打开「登录自启」。 |
| 快速切换开发应用 | 在「应用启动」里点图钉，再打开右上角的「菜单栏入口」。 |
| 核对开发工具占用 | 在「开发工具」里查看版本、安装位置、安装包和缓存大小。 |
| 更新本机 Skill | 在「Skill 管理」中检查全部更新，核对来源后勾选更新，也可以从 GitHub 安装。 |

独立服务沿用本机的程序、配置和数据。Mac Manager 只会停止它自己托管的独立进程，退出应用时这些进程也会停止。Homebrew 服务有自己的运行方式。[查看支持的目录、配置和接管步骤](docs/USER_GUIDE.zh-CN.md#本地服务)

## 清理旧版本，保留最新构建

在 **开发者管理 → AI 缓存与构建** 选择扫描范围。下图中，Studio 的两个旧包可以清理，列表同时标明保留的 3.1.0 版本。点击「清理旧版」后仍可逐项取消勾选。

![示例项目的版本包、构建产物、AI 缓存和保留版本](assets/ai-builds.png)

扫描按目录和文件特征归类，无法判断代码由人还是 AI 编写。确认前先停止构建并推出正在挂载的磁盘映像。文件移入废纸篓后仍会占用磁盘空间。

## 桌面工具

| [![截图和录屏，支持区域捕捉和查看截图库](assets/capture.png)](docs/USER_GUIDE.zh-CN.md#截图和录屏) | [![保持唤醒的时间与电源选项](assets/awake.png)](docs/USER_GUIDE.zh-CN.md#保持唤醒) |
| --- | --- |
| **截图和录屏**　框选后标注、取色、打马赛克、识别文字，或切换到录屏。 | **保持唤醒**　为下载和构建设置时长，可让屏幕单独休眠。 |

- **剪贴板管理**　搜索本次会话的历史，直接粘贴或粘贴纯文本。
- **访达增强与右键管理**　在独立窗口浏览文件，按需启用访达扩展和右键快捷操作。
- **压缩与解压**　拖入文件或文件夹创建压缩包，也可创建带密码的 ZIP。
- **磁盘与应用管理**　用空间透视定位大目录，复核重复文件、应用残留和可用更新。

示例图来自 Mac Manager 的实际界面。项目、目录和文件列表使用演示数据，点击图片可查看细节。

## 从源码构建

需要 macOS、Swift 6 工具链、Python 3 和 Git。在 Apple Silicon Mac 上执行以下命令。构建结果保存在项目目录，不会替换已安装的应用。

```bash
git clone https://github.com/wenkesong-li/MacManager.git
cd MacManager
BUILD_ARCHS="--arch arm64" bash scripts/build-dmg.sh --app-only
open ".build/dmg/Mac Manager.app"
```

去掉 `--app-only` 可生成 DMG。要配置签名更新源，请参阅[应用内更新](docs/IN_APP_UPDATES.md)。

<details>
<summary>网络访问范围和检查命令</summary>

### 自行验证无遥测

应用的网络访问包括版本检查、Skill 和第三方软件更新，以及用户选择的恶意软件特征库下载。启动托管服务时，Mac Manager 通过本机回环地址检查服务是否就绪。使用 MalwareBazaar 数据时，如果命中有签名的文件，macOS 可能向 Apple 查询签名证书是否已被吊销（OCSP）。

在与安装版本对应的源码目录中运行第一条命令，可检查主程序、扩展及 Sparkle.framework、Autoupdate、Updater.app、Downloader.xpc、Installer.xpc。第二段命令只查看应用包内当前运行进程的网络连接，不包含它启动的外部开发服务。单次查询不能证明应用从未联网。

```bash
bash scripts/check-network-surface.sh "/Applications/Mac Manager.app"
```

```bash
(
APP=$(cd "/Applications/Mac Manager.app" && pwd -P) || exit 1
PIDS=$(ps -ww -axo pid=,comm= | awk -v bundle="$APP/" '
  { pid=$1
    sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "")
    if (index($0, bundle) == 1) print pid }' | paste -sd, -)
if [ -n "$PIDS" ]; then
  ps -p "$PIDS" -o pid=,comm=
  lsof -nP -a -p "$PIDS" -i
else
  echo "Mac Manager is not running"
fi
)
```

</details>

## 项目资料

[使用指南](docs/USER_GUIDE.zh-CN.md) · [参与贡献](CONTRIBUTING.md) · [验证清单](docs/TESTING.md) · [构建与发布](docs/RELEASING.md) · [安全说明](SECURITY.md) · [BSD 3-Clause 许可](LICENSE)

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md) · [Italiano](README.it.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md) · [Türkçe](README.tr.md) · [فارسی](README.fa.md)
