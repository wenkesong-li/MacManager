# Mac Manager

<details>
<summary>简体中文 · Languages (21)</summary>

**简体中文** · [English](README.en.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [Русский](README.ru.md) · [Türkçe](README.tr.md) · [فارسی](README.fa.md) · [العربية](README.ar.md) · [हिन्दी](README.hi.md) · [Bahasa Indonesia](README.id.md) · [Nederlands](README.nl.md) · [Polski](README.pl.md) · [Svenska](README.sv.md) · [ไทย](README.th.md) · [Tiếng Việt](README.vi.md)

</details>

[3.0.0](https://github.com/wenkesong-li/MacManager/releases/tag/v3.0.0) · macOS 14+ · Swift 6 · [使用指南](docs/USER_GUIDE.zh-CN.md) · [下载与版本记录](https://github.com/wenkesong-li/MacManager/releases) · [English](README.en.md) · [多语言指南](docs/LANGUAGES.md)

作者 [文可颂](https://github.com/wenkesong-li) · [作者仓库](https://github.com/wenkesong-li?tab=repositories) · [软件仓库](https://github.com/wenkesong-li/MacManager)

Mac Manager 把常用工具放进 Mac 菜单栏。单击 **M** 看内存和磁盘余量，从访达打开图片直接编辑，或在构建项目时让 Mac 保持唤醒。需要切换 JDK、启动数据库或清理旧安装包时，打开「开发空间」。

[![Mac Manager 3.0 首页，显示磁盘、处理器、内存、网络、废纸篓与常用工具](assets/demo.png)](docs/USER_GUIDE.zh-CN.md#菜单栏与首页)

## 安装与首次使用

本文对应 [VERSION](VERSION) 中的 **3.0.0**，示例图使用演示项目和文件。[下载 3.0.0 安装包](https://github.com/wenkesong-li/MacManager/releases/download/v3.0.0/MacManager-3.0.0.dmg) · [中文更新说明](docs/releases/v3.0.0.zh-CN.md)。此安装包适用于 Apple Silicon，采用本地代码签名，未经 Apple 公证。

**在线更新**　在「设置 → 关于与更新」点「检查更新」。从 DMG 安装的 1.38.28 正式版会优先下载匹配的签名增量包，必要时使用完整包。若已安装早期的同版本 3.0.0，请使用完整 DMG 覆盖安装。

1. 打开 DMG，将 **Mac Manager.app** 拖入「应用程序」，推出磁盘映像后从「应用程序」启动。
2. 双击菜单栏 **M** 打开主窗口，按 **⌘F** 搜索工具。打开「工具目录」即可拖动排序或隐藏不常用的入口。
3. 在「设置」中选择极夜、冰川或晨曦主题，搭配深色或浅色模式。按需配置[快捷键](docs/USER_GUIDE.zh-CN.md#快捷键)和[系统权限](docs/USER_GUIDE.zh-CN.md#权限与更新)。

点首页昵称旁的铅笔改名，M 面板会同步显示。首页会根据最近 14 天打开工具的次数，在固定项后推荐最多 3 个工具。右键移除后不再推荐，在「全部工具」里可以关闭推荐并清除使用统计。

点击首页磁盘图形或容量可打开「空间分布」，点 CPU 或内存会按相应占用排列进程。按住大图拖动可以收集三颗星，松手后回弹。M 面板顶部的调色盘用于切换主题，旁边的太阳或月亮按钮可以直接切换明暗。

界面默认按电脑的首选语言顺序匹配 21 种界面语言。在「设置 → 界面 → 界面语言」可以手动指定或改回「跟随系统」。新增语言优先覆盖导航、首页、常用工具和更新操作，部分说明仍会显示英文或原文。

## 从菜单栏开始

| [系统状态与快捷功能](docs/USER_GUIDE.zh-CN.md#菜单栏与首页) | [保持唤醒](docs/USER_GUIDE.zh-CN.md#保持唤醒) | [环境控制](docs/USER_GUIDE.zh-CN.md#本地服务) |
| --- | --- | --- |
| <img src="assets/menu_bar.png" width="280" alt="M 面板的三项仪表、网络速率和快捷功能"> | <img src="assets/awake-panel.png" width="174" alt="咖啡杯面板的唤醒时长和电源选项"> | <img src="assets/environment-panel.png" width="280" alt="五个本地服务的版本、运行状态与开关"> |
| 单击 **M** 查看系统状态，点「编辑」增删快捷功能或拖动排序。右键查看工具列表。 | 点咖啡杯选择时长。开盖时可以让屏幕休眠，下载和编译继续运行。 | 在「环境与部署」开启「菜单栏入口」，直接启停受管服务或打开常用应用。 |

从菜单栏或工具快捷键启动时，工具可以在独立窗口中打开。窗口之间共享设置和后台服务。主窗口中也可以点工具页顶栏的「在独立窗口打开」。

## 看图、标注与文件操作

[![在图片预览中编辑图片，复用截图的箭头、文字、马赛克和裁剪工具](assets/viewer-edit.png)](docs/USER_GUIDE.zh-CN.md#图片预览)

- **[图片预览](assets/viewer.png)**　设为默认看图工具后，双击图片直接进入预览。用方向键切换图片，点「编辑」或按 **⌘E** 在当前窗口使用截图标注工具。点「完成」返回预览，再点「另存」保留副本。工具栏可直接「提取文字」或「翻译」。系统翻译需要 macOS 15 或更高版本及对应语言包。
- **[截图与录屏](docs/USER_GUIDE.zh-CN.md#截图和录屏)**　框选后默认截图，可输入文字、取色、打马赛克，也可以在选区上方切换到录屏。
- **[访达增强](assets/finder.png)**　用单栏、双栏或四栏浏览文件。在[右键管理](assets/right-click.png)中分别预览文件与文件夹菜单，自定义新建模板，按系统提示启用访达扩展。
- **[剪贴板与归档](docs/USER_GUIDE.zh-CN.md#文件与剪贴板)**　搜索本次会话中的复制记录，选择原样或纯文本粘贴。拖入文件或目录创建压缩包，或预览压缩包后选择要解压的文件。创建 ZIP 时可设置密码。

## 管理本地开发环境

打开 **开发空间 → 环境与部署 → 快速扫描**。找不到某个版本时，可在「安装目录」补充路径。启动服务前先检查程序、配置与数据目录。

![环境与部署中的本地服务列表，显示版本、安装路径和运行状态](assets/environment.png)

| 操作 | 使用方法 |
| --- | --- |
| [安装与切换版本](docs/USER_GUIDE.zh-CN.md#部署软件与版本切换) | 对照官网版本和已安装列表，通过 Homebrew 或 mise 安装受支持的版本。切换默认版本前可预览终端配置。切换 MySQL 客户端不会迁移数据库。 |
| [运行本地服务](docs/USER_GUIDE.zh-CN.md#本地服务) | 管理受支持的 MySQL、Redis、MinIO、Nacos 和 Nginx 实例。已有 Docker 引擎时还可部署 MySQL、PostgreSQL 或 Redis 容器。 |
| [配置端口与密码](docs/USER_GUIDE.zh-CN.md#服务端口与密码) | 停止对应的受管实例后修改端口。改密所需权限和运行状态因服务而异，确认应用前请核对目标实例。 |
| [管理 Skill](docs/USER_GUIDE.zh-CN.md#skill-管理) | 查看本机说明、安装位置与仓库来源。核实来源后批量更新，或从 GitHub 安装。 |
| [清理 AI 缓存与构建](docs/USER_GUIDE.zh-CN.md#清理旧版本) | 按项目查看构建目录和旧安装包，在访达中核对路径及保留版本，再将选中项目移到废纸篓。 |

**退出或升级前请保存工作。** 退出应用会清空临时剪贴板历史，并停止 Mac Manager 直接托管的独立服务。Homebrew 服务和 Docker 容器按各自配置运行。

## 系统维护与安全

在「清理与维护」检查缓存、日志和可疑软件。在「应用中心」管理应用、扩展和版本更新。需要释放空间时，先用「文件空间」定位大目录和重复文件，再[复核清理范围](docs/USER_GUIDE.zh-CN.md#系统与文件清理)。**清空废纸篓会永久删除其中的文件。**

在「隐私安全 → 已保存的 Wi-Fi」点「查看密码」，按提示在系统应用内验证身份和查看。Mac Manager 不读取或保存 Wi-Fi 密码。

查看[安全与隐私说明](SECURITY.md)，了解权限用途、安装包核验步骤和联网范围。获取软件版本目录、安装依赖或下载翻译语言包时，相关工具会访问发布方的服务。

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

## 从源码构建

在 Apple Silicon Mac 上准备 Git、Swift 6 工具链和 Python 3。克隆后先核对源码版本，在项目目录构建应用。

```bash
git clone https://github.com/wenkesong-li/MacManager.git
cd MacManager
cat VERSION
BUILD_ARCHS="--arch arm64" bash scripts/build-dmg.sh --app-only
```

应用生成在 `.build/dmg/Mac Manager.app`。去掉 `--app-only` 可生成 DMG。签名更新需要单独配置。

[参与贡献](CONTRIBUTING.md) · [验证清单](docs/TESTING.md) · [构建与发布](docs/RELEASING.md) · [应用内更新](docs/IN_APP_UPDATES.md)

## 使用许可

3.0 首次提供且权利人有权许可的原创代码、设计和文档**仅限非商业使用**。商业使用须事先取得相应权利人的书面授权。既有授权和第三方材料沿用各自原许可。分发时请保留完整的[许可与第三方声明](LICENSE)。
