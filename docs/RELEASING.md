# 发布 Mac Manager

[发布记录](https://github.com/wenkesong-li/MacManager/releases) · [签名更新](IN_APP_UPDATES.md) · [验证清单](TESTING.md)

Mac Manager 的本地安装、GitHub Release 和应用内更新是三个独立步骤。在本机生成 DMG 不会自动推送源码或发布新版本。对外公布版本前，先核对目标提交、公开附件及客户端实际读到的清单。

**先选择一条发布路径。** 需要随 Release 提供签名增量包时，按下方本地流程操作。使用 GitHub Actions 公证构建时，请先阅读[自动发布注意事项](#github-actions-分发路径)。当前工作流会删除已存在的同版 Release 及标签再重新创建，同版补附件请勿重跑该工作流。

## 1. 确认源码和版本

从项目根目录执行下列只读检查。稳定版使用 `X.Y.Z`，对应标签为 `vX.Y.Z`。请将 [VERSION](../VERSION) 与 [MCConstants.appVersion](../Sources/MacCleanKit/Constants.swift) 同步修改，并确认本次发布所需文件已包含在目标提交中。

```bash
git status --short --branch
git rev-parse HEAD
bash scripts/check-version-sync.sh
```

按[验证清单](TESTING.md)执行与改动有关的验证。发布说明写明新增功能、行为变化、兼容条件、实际处理器架构、签名方式、支持的增量起始版本、数据影响和已知限制。更新前应提醒用户保存进行中的任务和临时剪贴板记录，检查受管开发服务。

3.0 首次提供且权利人有权许可的原创代码、设计和文档仅限非商业使用，旧版及第三方内容沿用各自原有许可。分发时附上完整 [LICENSE](../LICENSE) 与适用声明，说明自行作出的修改。检查说明、截图、附件和说明里的链接，排除个人路径、主机信息、令牌、私有仓库与测试账号。

## 2. 选择签名和构建方式

| 路径 | 适用场景 | 需要核对 |
| --- | --- | --- |
| 本地代码签名 | 同一台 Mac 的开发和验证 | 使用指定身份或本机已配置的钥匙串。没有配置时脚本使用临时签名。其他机器可能拒绝运行。 |
| Apple Developer ID 与公证 | 具备对应证书和公证凭据的分发构建 | 完成公证及票据验证后，才在说明中标注已公证。 |
| Sparkle Ed25519 | 需要应用内更新的版本 | 校验更新清单和附件。还需核对应用的代码签名及其与旧版的兼容性。 |

在已配置签名的维护者环境中，以下命令生成 Apple Silicon 安装包，并写入项目的公开更新配置。完整构建需要 macOS、Swift 6 工具链、Python 3 和项目依赖。默认脚本还支持双架构构建，实际支持范围以生成的二进制和实机验证为准。

```bash
(
  set -eu
  source scripts/macmanager-channel.sh
  export VERSION="$(tr -d '[:space:]' < VERSION)"
  export BUILD_NUMBER="$VERSION"
  BUILD_ARCHS="--arch arm64" bash scripts/build-dmg.sh
)
```

上例沿用展示版本号作为本地构建号，执行前请核对它高于当前渠道最后一个 `CFBundleVersion`。构建脚本会使用已配置的本机签名身份，缺少该配置时默认使用临时签名。普通构建仅签署应用及内部组件。启用 Apple 公证时，请预先配置 `APPLE_DEVELOPER_ID` 和钥匙串中的 `NOTARY_PROFILE`，在构建命令末尾加 `--notarize`，按需保留架构参数。脚本会分别处理应用和 DMG 的公证及票据。

构建包含主程序、菜单栏助手、访达增强入口和电源助手四个 SwiftPM 可执行产品。[访达扩展](../scripts/build-finder-extension.sh)单独构建，[OCR 编译脚本](../scripts/compile-ocr.swift)使用仓库内的 Core ML 模型。[许可打包脚本](../scripts/package-licenses.sh)核对锁定依赖并复制项目、GRDB、Sparkle 和 PaddleOCR 的许可或声明。更换依赖时先复核随包文件。不要在签名完成后修改包内内容。

## 3. 检查分发包

使用默认暂存路径时，应用包在 `.build/dmg/Mac Manager.app`，安装包在 `.build/MacManager-X.Y.Z.dmg`。

```bash
version="$(tr -d '[:space:]' < VERSION)"
app=".build/dmg/Mac Manager.app"
dmg=".build/MacManager-$version.dmg"
plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist"
plutil -extract CFBundleVersion raw "$app/Contents/Info.plist"
plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist"
plutil -extract SUFeedURL raw "$app/Contents/Info.plist"
plutil -extract SUPublicEDKey raw "$app/Contents/Info.plist"
lipo -archs "$app/Contents/MacOS/MacManager"
cmp LICENSE "$app/Contents/Resources/LICENSE"
for file in Licenses/GRDB.swift.txt Licenses/Sparkle.txt Licenses/Versions.json \
            PaddleOCR/LICENSE PaddleOCR/NOTICE PaddleOCR/ppocrv5_dict.txt
do
  test -s "$app/Contents/Resources/$file" || printf 'Missing %s\n' "$file"
done
codesign --verify --deep --strict --verbose=2 "$app"
bash scripts/check-network-surface.sh "$app"
hdiutil verify "$dmg"
shasum -a 256 "$dmg"
```

所有命令应成功且没有缺失文件。完整包的标识符应为 `com.wenkesongli.MacManager`，更新源及公钥应与目标渠道一致。未配置 Sparkle 的独立构建应缺少 `SUFeedURL` 和 `SUPublicEDKey`，不能作为该签名渠道的安装基线。

再只读挂载实际 DMG，核对其中的应用、内嵌更新源、签名和版本，完成后推出映像。若发布说明声明已公证，请额外运行 `xcrun stapler validate "$dmg"` 并核对挂载应用的票据。使用自定义 `DMG_STAGING_ROOT` 时，以本次脚本输出的应用路径为准。`.build/last-app-path` 由 `--app-only` 分支写入，不能据此判断完整 DMG 中的应用路径。

## 4. 准备签名清单与补丁

用本次最终发布说明和之前发布的原始 DMG 生成更新。以下仅演示 3.0.0 以 1.38.28 为基线时的调用。请先核对既有 Release、摘要、构建号和实际架构，再替换为本次支持的基线和本机文件路径。

```bash
bash scripts/prepare-signed-update.sh \
  /path/to/release-notes.md \
  /path/to/MacManager-1.38.28.dmg
```

可传入零到三个旧版 DMG。使用对应 Release 的原始附件并核对摘要，重新编译旧代码会改变字节。脚本末行给出 `.build/signed-update.*/release` 目录，包含完整 DMG、`appcast.xml` 和请求的 `.delta`。发布前确认每个旧版都有对应补丁，且补丁可将旧版副本还原为完整应用。验证步骤见[更新指南](IN_APP_UPDATES.md)。

## 5. 发布与回读

1. 确认仓库为 `wenkesong-li/MacManager`，目标源码已推送。发布前检查同名标签、已有 Release 和可能运行的自动化任务。
2. 将 Release 草稿绑定到已核对的提交，填入最终说明。仅上传步骤 4 输出目录中的文件。不要把旧版基线、钥匙串、证书、私钥、日志、构建缓存或调试截图上传。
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

1. 核对仓库分支和环境保护、证书、公证凭据、公开更新变量及签名密钥。可用 [Verify signing secrets](../.github/workflows/verify-signing.yml) 检查签名环境。不要公开密钥值、完整签名输出或 CI 环境转储。
2. [Release](../.github/workflows/release.yml) 由推送 `v*` 标签或手动调度触发。稳定标签须匹配 `VERSION`，含连字符的预发布标签走预发布分支。工作流以 `github.run_number` 设置 `BUILD_NUMBER`。切换本地和 CI 路径前，检查客户端已装构建号、目标构建号以及增量脚本的匹配规则。
3. 如已存在相同版本，发布工作流会在创建新 Release 前删除旧 Release 和标签。缺失单个附件或更新说明需要调整时，先检查现有资产并保留原始签名字节。不要通过重新触发 Release 来修复。
4. 配置稳定更新源时，工作流会尝试暂时沿用上一版清单。核对正式发布说明后，通过 [Publish curated update feed](../.github/workflows/publish-update-feed.yml) 单独发布当前完整包清单。它不会保留本地生成的增量引用。需要补丁的版本请按[更新指南](IN_APP_UPDATES.md)维护整套文件。
