# Mac Manager 应用内更新

[最新发布](https://github.com/wenkesong-li/MacManager/releases/latest) · [打包与发布](RELEASING.md) · [安全与隐私](../SECURITY.md)

## 检查版本

打开「设置 → 关于与更新 → 检查更新」更新 Mac Manager 本身。在窄窗口中可从设置页标题下拉菜单选择「关于与更新」。更新其他 Mac 应用请用「应用中心 → 版本更新」，开发工具的安装与切换请用「开发空间」中的「全部版本」。

| 安装类型 | 更新方式 |
| --- | --- |
| 写入有效清单地址和公钥的直接安装版 | Sparkle 检查版本、展示更新说明、验证下载并安装。优先使用适配当前版本的增量包，必要时回退到完整包。 |
| 未内置更新配置的直接安装版 | 查询 GitHub 的最新正式 Release，从发布页获取完整 DMG。首次使用签名更新前，先安装带有正确更新配置的版本。 |
| 检测到 Homebrew 安装记录 | 查询 Cask 版本，按界面提示通过 Homebrew 升级。即使包内有签名更新设置，也不会使用 Sparkle 安装。 |

签名更新默认每天检查一次。「自动下载并安装更新」默认关闭，启用「自动检查更新」后才可调整。首次启用 Sparkle 时，若尚未保存 Sparkle 检查选项，会迁移原有设置。[检测安装渠道的代码](../Sources/MacCleanKit/UpdateChecker.swift)会检查两个常见的 `Caskroom/mac-manager` 路径。若显示的渠道与预期不一致，请先核对实际安装来源及正在运行的副本。

安装前请保存编辑结果，结束录屏，另存仍需使用的剪贴板记录。重启 Mac Manager 会清空应用内临时历史，包括置顶记录。受管开发服务可能中断，请先核对正在进行的数据库写入和服务任务。更新完成后请在「开发空间 → 环境与部署」逐项查看运行状态，登录自启与本次应用重启是两种不同的触发条件。

![Mac Manager 关于与更新页面](../assets/about-updates.png)

### 3.0.0 安装与故障排查

| 现象 | 建议操作 |
| --- | --- |
| 从 1.38.28 升级 | 用「检查更新」获取签名增量包。若当前副本无法应用补丁，允许更新器下载完整包。无需手动运行 `.delta` 文件。 |
| 提示当前已是 3.0.0，但缺少正式版功能 | 同版本预览构建不会被识别为新版本。保存工作，退出应用，用[正式版 DMG](https://github.com/wenkesong-li/MacManager/releases/download/v3.0.0/MacManager-3.0.0.dmg) 覆盖「应用程序」中的副本。 |
| 无法连接更新源 | 在浏览器中检查[最新发布](https://github.com/wenkesong-li/MacManager/releases/latest)是否可访问，确认网络和代理后再检查。 |
| 下载校验或签名验证失败 | 停止安装。核对软件仓库、版本与对应发布页的校验值。保留可运行的副本，勿关闭签名验证。 |
| 更新完成后服务未启动 | 先确认端口和运行状态，再从「环境与部署」启动本次需要的服务。 |

「帮助」菜单提供使用指南、发行说明、软件仓库和作者主页。「设置 → 关于与更新」可打开[作者仓库](https://github.com/wenkesong-li?tab=repositories)和[软件仓库](https://github.com/wenkesong-li/MacManager)。使用指南会按当前界面语言打开，简体中文打开详细手册，其他语言打开对应的快速入门。

## 配置与信任边界

本项目在 [macmanager-channel.sh](../scripts/macmanager-channel.sh) 中维护 GitHub 稳定渠道的公开配置。

| 项目 | 含义 |
| --- | --- |
| `SPARKLE_FEED_URL` | `https://github.com/wenkesong-li/MacManager/releases/latest/download/appcast.xml` |
| `SPARKLE_PUBLIC_ED_KEY` | Base64 编码的 Ed25519 公钥，解码后为 32 字节。 |
| `SPARKLE_KEY_ACCOUNT` | 维护者钥匙串中用于签名的账号名。仅签名环境需要对应的私钥。 |
| `UPDATE_CHANNEL_NAME` | 设置页面显示的渠道名称。信任关系由内置地址、公钥和验证选项决定。 |
| `BUILD_NUMBER` | 写入 `CFBundleVersion` 的构建号，需在同一渠道内递增。手动打包默认使用版本号的数字部分，当前 Release 工作流使用运行编号。 |

使用本项目本地签名钥匙串且没有显式传入更新变量时，[构建脚本](../scripts/build-dmg.sh)会自动载入项目渠道。其他构建可在打包前显式加载该文件。两个更新变量最终均未配置时，[配置脚本](../scripts/configure-updates.py)跳过 Sparkle 设置，直接安装版走发布页路径。缺少其中一项或内容无效会导致打包失败。

客户端使用程序包中写入的 HTTPS 地址，要求更新清单和下载包均有签名，在解包前验证签名，不允许签名失败后自动降级。Sparkle 的系统画像和更新说明 JavaScript 已关闭。应用代码签名、Apple 公证和 Sparkle 签名各自独立，核验方式见[发布指南](RELEASING.md)。

签名私钥保存在维护者钥匙串或受保护的 CI 环境中。不要将私钥复制到命令参数、源码、配置模板、日志、应用包或发布附件。测试渠道使用单独的密钥与清单地址。

## 生成与验证增量包

[prepare-signed-update.sh](../scripts/prepare-signed-update.sh) 是本地稳定版的入口。准备好当前版本的完整 DMG 后，将最终说明和零到三个旧版本的原始 DMG 传入脚本。脚本固定加载稳定渠道，使用 Sparkle 2.10.1 生成签名更新，处理 GitHub 附件名称，核对每个请求的起始版本，最后输出可上传的目录。测试渠道请在隔离目录使用 [generate-update-feed.sh](../scripts/generate-update-feed.sh) 和独立的下载前缀、密钥与应用构建。

**生成前核对构建号。** 本地稳定版脚本要求清单的 `sparkle:version` 等于 `VERSION`，且每个 `sparkle:deltaFrom` 等于旧 DMG 文件名中的版本号。请只读挂载对应 DMG，检查实际 `CFBundleVersion` 和架构。若旧版本使用了其他构建号规则，先核实兼容性。无法生成可信增量时可发布仅含完整包的签名清单，勿改名冒充其他基线。

假设目标为 3.0.0，基线为 1.38.28，且两份构建号分别等于展示版本号，输出目录应有以下三个文件。实际支持的起始版本以已签名清单为准。

```text
MacManager-3.0.0.dmg
MacManager-3.0.0-1.38.28.delta
appcast.xml
```

清单的完整包和增量包链接应指向同一个版本的发布目录。检查每个 `sparkle:deltaFrom`、版本、地址、长度和签名。需要复核时，在包含签名工具和维护者钥匙串的机器上，将下列路径替换为生成脚本输出的实际路径。

```bash
source scripts/macmanager-channel.sh
release_dir="/path/to/signed-update/release"
version="$(tr -d '[:space:]' < VERSION)"
prefix="https://github.com/wenkesong-li/MacManager/releases/download/v$version/"
xcrun swift scripts/verify-update-feed.swift \
  "$release_dir/appcast.xml" "$release_dir" "$SPARKLE_PUBLIC_ED_KEY" "$prefix"
.build/artifacts/sparkle/Sparkle/bin/sign_update \
  --account "$SPARKLE_KEY_ACCOUNT" --verify "$release_dir/appcast.xml"
```

第一条验证命令核对清单引用的包，第二条验证清单本身。还应在临时目录中使用 `BinaryDelta apply` 从旧版副本还原新应用，检查还原结果的签名、文件内容、符号链接和版本。不要将补丁直接应用到日常使用的程序上。

发布后从公开地址重新下载清单，比较它与本地签名文件的内容。签名后不要手工修改 XML、说明或附件。若更新说明发生变化，需重新生成和验证清单，并保留增量包的引用。

## 维护 GitHub Actions 的更新清单

[Publish curated update feed](../.github/workflows/publish-update-feed.yml) 面向已经公开且标为最新稳定版的 Release。配置仓库变量 `SPARKLE_FEED_URL` 和 `SPARKLE_PUBLIC_ED_KEY`，在受保护的 `sparkle-release` 环境设置 `SPARKLE_PRIVATE_KEY`。维护者应核对允许发布的分支、审批人和工作流版本。不要为同一密钥另建范围更宽的副本。

[Release 工作流](../.github/workflows/release.yml)在条件满足时会先带上上一份已签名清单，直到维护者发布新清单。此时下载页可能已经显示新版，应用内检查仍显示旧版。上一版没有可用清单时，稳定地址可能暂时返回 404。

单独运行清单工作流时，它读取最终发布说明，下载对应的完整 DMG，验证 SHA-256、大小、应用标识符、显示版本、内置公钥和更新配置，再生成签名清单。该任务只处理当前 DMG。若当前清单含增量包，直接覆盖将丢失增量引用，请使用带旧版基线的本地流程。

[发布脚本](../scripts/publish-update-feed.py)在上传和切换前复核发布快照。候选清单上传后会回读比对。已有清单会先改名为 `appcast-previous-<id>.xml`，候选再改名为 `appcast.xml`。两次改名之间可能短暂无法访问。若任务中断，请先读回附件状态。

```bash
gh release view "v$(tr -d '[:space:]' < VERSION)" \
  --repo wenkesong-li/MacManager --json tagName,isDraft,assets
```

核对正式、候选和上一份清单各自的资产 ID、摘要、签名和目标版本。仅当正式文件缺失且上一份签名文件已核实时，才将上一份改回正式文件名。保留最近可用的签名版本，不要通过重发整个 Release 来修复单个附件。只读挂载检查中断时，先确认并卸载映像，再清理临时目录。

## 安装与文件操作的协调

[AppOperationActivity](../Sources/MacCleanKit/AppOperationActivity.swift) 跟踪清理、维护、粉碎、恢复等操作。准备安装时暂停接收新任务，等现有任务完成。外层任务持有操作令牌时不要在内层重复申请，以免更新等待和任务等待相互阻塞。

[SelfUpdateController](../Sources/MacClean/Services/SelfUpdateController.swift) 协调手动安装和退出时安装。安装前会暂停菜单栏助手的自动拉起，等待助手退出。助手未及时退出时保留更新并提供重试。取消准备会恢复操作队列与监视器，正在进行的文件操作继续执行。交给 Sparkle 安装后无法再通过等待界面撤销。

有待安装更新时，AppKit 当前退出请求可能先被取消，准备完成后再由应用发起退出。若初次请求由系统注销、关机或重新启动引起，应核实系统操作是否仍需重新发起。

## 验证实际安装结果

```bash
app="/Applications/Mac Manager.app"
plutil -extract CFBundleVersion raw "$app/Contents/Info.plist"
plutil -extract SUFeedURL raw "$app/Contents/Info.plist"
defaults read com.wenkesongli.MacManager signedUpdateDownload
codesign --verify --deep --strict "$app"
```

下载回执里的 `build` 必须与重启后的实际构建号匹配，才能据此判断 `delta` 和 `bytes`。匹配且下载长度有效时，「设置 → 关于与更新」会显示「本次更新」的类型与大小。完整包回退会覆盖原来的补丁下载记录。首次手动安装或还未通过 Sparkle 下载过更新时，回执可能不存在。

最后检查实际进程路径、访达扩展、菜单栏偏好、图片文件关联及受管服务。对外反馈时仅提供版本、安装渠道、增量或完整包、失败阶段及脱敏错误摘要，无需附整个偏好文件或签名日志。
