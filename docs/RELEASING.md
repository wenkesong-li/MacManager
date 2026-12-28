# 发布 Mac Manager

[发布记录](https://github.com/wenkesong-li/MacManager/releases) · [签名更新](IN_APP_UPDATES.md) · [验证清单](TESTING.md)

Mac Manager 的本地安装、GitHub Release 和应用内更新是三个独立步骤。在本机生成 DMG 不会自动推送源码或发布新版本。对外公布版本前，先核对目标提交、公开附件及客户端实际读到的清单。

## 1. 确认源码和版本

从项目根目录执行下列只读检查。稳定版使用 `X.Y.Z`，对应标签为 `vX.Y.Z`。请将 [VERSION](../VERSION) 与 [MCConstants.appVersion](../Sources/MacCleanKit/Constants.swift) 同步修改，并确认本次发布所需文件已包含在目标提交中。

```bash
git status --short --branch
git rev-parse HEAD
bash scripts/check-version-sync.sh
```

按[验证清单](TESTING.md)执行与改动有关的验证。发布说明写明新增功能、行为变化、兼容条件、处理器架构、签名方式、数据影响和已知限制。更新前应提醒用户保存进行中的任务和临时剪贴板记录。

## 2. 选择签名和构建方式

| 路径 | 适用场景 | 需要核对 |
| --- | --- | --- |
| 本地代码签名 | 同一台 Mac 的开发和验证 | 使用指定身份或本机已配置的钥匙串。没有配置时脚本使用临时签名。其他机器可能拒绝运行。 |
| Apple Developer ID 与公证 | 具备对应证书和公证凭据的分发构建 | 完成公证及票据验证后，才在说明中标注已公证。 |
| Sparkle Ed25519 | 需要应用内更新的版本 | 校验更新清单和附件。还需核对应用的代码签名及其与旧版的兼容性。 |

在已配置签名的维护者环境中，以下命令生成 Apple Silicon 安装包，并写入项目的公开更新配置。完整构建需要 macOS、Swift 6 工具链、Python 3 和项目依赖。默认脚本还支持双架构构建，实际支持范围以生成的二进制和实机验证为准。

```bash
source scripts/macmanager-channel.sh
BUILD_ARCHS="--arch arm64" bash scripts/build-dmg.sh
```

启用 Apple 公证时，请预先配置 `APPLE_DEVELOPER_ID` 和钥匙串中的 `NOTARY_PROFILE`，将上面的构建命令换为 `bash scripts/build-dmg.sh --notarize`，按需保留架构参数。不要把证书、私钥、应用专用密码或真实服务配置放进仓库和发布附件。

## 3. 检查分发包

使用默认暂存路径时，应用包在 `.build/dmg/Mac Manager.app`，安装包在 `.build/MacManager-X.Y.Z.dmg`。

```bash
version="$(tr -d '[:space:]' < VERSION)"
app=".build/dmg/Mac Manager.app"
dmg=".build/MacManager-$version.dmg"
plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist"
plutil -extract CFBundleVersion raw "$app/Contents/Info.plist"
lipo -archs "$app/Contents/MacOS/MacManager"
codesign --verify --deep --strict --verbose=2 "$app"
bash scripts/check-network-surface.sh "$app"
hdiutil verify "$dmg"
shasum -a 256 "$dmg"
```

还要只读挂载实际 DMG，核对其中的应用、内嵌更新源、签名和版本，再推出映像。若发布说明声明已公证，请额外运行 `xcrun stapler validate "$dmg"`。使用自定义 `DMG_STAGING_ROOT` 时，以本次脚本输出的应用路径为准。

## 4. 准备签名清单与补丁

用本次最终发布说明和之前发布的原始 DMG 生成更新。下例以 1.38.22 为旧版，执行前替换为本次要支持的基线和本机文件路径。

```bash
bash scripts/prepare-signed-update.sh \
  /path/to/release-notes.md \
  /path/to/MacManager-1.38.22.dmg
```

可传入零到三个旧版 DMG。使用对应 Release 的原始附件并核对摘要，重新编译旧代码会改变字节。脚本末行给出 `.build/signed-update.*/release` 目录，包含完整 DMG、`appcast.xml` 和请求的 `.delta`。发布前确认每个旧版都有对应补丁，且补丁可将旧版副本还原为完整应用。验证步骤见[更新指南](IN_APP_UPDATES.md)。

## 5. 发布与回读

1. 确认仓库为 `wenkesong-li/MacManager`，目标源码已推送。发布前检查同名标签、已有 Release 和可能运行的自动化任务。
2. 将 Release 草稿绑定到已核对的提交，填入最终说明。仅上传步骤 4 输出目录中的文件。不要把旧版基线、钥匙串、日志、构建缓存或调试截图上传。
3. 核对草稿的提交和说明、附件名称、大小和 SHA-256。全部匹配后再将稳定版公开并设为 Latest。预览版使用独立渠道。
4. 回读公开标签、Release 和下载地址。下载公开清单并与本地签名文件逐字节比较，再从受支持的旧版执行应用内更新。

```bash
repo=wenkesong-li/MacManager
version="$(tr -d '[:space:]' < VERSION)"
git ls-remote --refs origin refs/heads/main "refs/tags/v$version"
gh release view "v$version" --repo "$repo" --json tagName,isDraft,isPrerelease,url,assets
gh api "repos/$repo/releases/latest" --jq '.tag_name'
```

## GitHub Actions 分发路径

[Release](../.github/workflows/release.yml) 和 [Publish curated update feed](../.github/workflows/publish-update-feed.yml) 是单独的发布路径。部署前检查仓库内工作流、分支和环境保护规则、证书、公证凭据、公开更新变量及签名密钥。可用 [Verify signing secrets](../.github/workflows/verify-signing.yml) 检查签名环境。

不要对同一版本并行执行本地发布和标签触发的自动发布。再次执行发布任务前先核对已有标签和附件，避免替换已分发的文件。更新清单工作流使用已发布的完整 DMG，无法自行恢复本地生成的增量包。需要保留补丁时，按[更新指南](IN_APP_UPDATES.md)重新生成整套签名清单并验证。
