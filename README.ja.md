# Mac Manager

<details>
<summary>日本語 · Languages (21)</summary>

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-Hant.md) · **日本語** · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [Русский](README.ru.md) · [Türkçe](README.tr.md) · [فارسی](README.fa.md) · [العربية](README.ar.md) · [हिन्दी](README.hi.md) · [Bahasa Indonesia](README.id.md) · [Nederlands](README.nl.md) · [Polski](README.pl.md) · [Svenska](README.sv.md) · [ไทย](README.th.md) · [Tiếng Việt](README.vi.md)

</details>

[3.0.0](https://github.com/wenkesong-li/MacManager/releases/tag/v3.0.0) · [DMG · Apple Silicon](https://github.com/wenkesong-li/MacManager/releases/download/v3.0.0/MacManager-3.0.0.dmg) · macOS 14+ · Swift 6 · [配布版](https://github.com/wenkesong-li/MacManager/releases) · [中国語の図解ガイド](docs/USER_GUIDE.zh-CN.md)

作者 [文可颂](https://github.com/wenkesong-li) · [作者のリポジトリ](https://github.com/wenkesong-li?tab=repositories) · [プロジェクトのリポジトリ](https://github.com/wenkesong-li/MacManager)

メニューバーから空き容量を確認し、ローカルサービスを起動できます。メインウインドウでは開発ツールのバージョンを比較したり、プロジェクトごとにビルド成果物を整理したりできます。

![ディスクの空き容量と CPU、メモリの使用状況](assets/locales/ja.jpg)

## 最初の設定

> このパッケージはローカル署名済みです。Apple の公証は受けていません。

1. このガイドは 3.0.0 のソースに対応しています。バージョン、対応 CPU、署名の説明を確認し、**Mac Manager.app** を「アプリケーション」にドラッグします。
2. メニューバーの [**M**](assets/menu_bar.png) をクリックするとシステムの状態とショートカット、ダブルクリックでメインウインドウ、右クリックでツール一覧が開きます。
3. ツール一覧で項目を並べ替えたり非表示にしたりできます。設定で 3 種類のテーマとショートカットを選び、使う機能に必要な権限だけを許可してください。

**アプリ内でアップデート**　DMG から 1.38.28 をインストールした場合は、「設定」→「このアプリについてとアップデート」→「アップデートを確認」を選びます。対応する差分があれば差分のみを、必要に応じてパッケージ全体をダウンロードし、署名を検証してからインストールします。

## 使いやすく設定する

- M パネルのパレットでテーマと外観を選択できます。初期設定では Mac の優先言語を順番に確認します。設定画面で 21 言語から指定することもできます。一部の説明は英語で表示されます。
- ディスクをクリックすると使用状況が開きます。CPU やメモリをクリックすると使用量順にプロセスが並びます。ホームで変更した名前は M パネルにも反映されます。
- 過去 14 日間に 3 回以上開いたツールを最大 3 件提案します。右クリックで候補から除外できます。提案をオフにすると端末内の集計は消去され、固定したツールは残ります。

<img src="assets/tray-theme.png" width="340" alt="使いやすく設定する">

## 目的別の操作

| 項目 | 主な操作 |
| --- | --- |
| **クリーニング** | キャッシュ、ログ、ゴミ箱、マルウェアの検査結果を確認。パフォーマンス画面ではプロセスとログイン項目を管理できます。 |
| **アプリとプライバシー** | アプリと拡張機能を削除前に確認し、アップデートやアクセス権を調べます。 |
| **ファイル** | 重複ファイルや大きなファイルを検索。フォルダの並列表示、圧縮と展開、Finder の右クリック操作にも対応します。 |
| **日常のツール** | [範囲を選択](assets/capture.png)して注釈、文字認識、翻訳、録画を利用できます。[画像の切り抜きや回転](assets/viewer.png)、クリップボード履歴の検索も可能です。 |
| **スリープ防止** | [タイマーを設定](assets/awake.png)できます。ふたを閉じて動作を続けるには電源接続とヘルパーの承認が必要です。 |

## ローカル開発環境

**Developer → Environments → Quick scan** を開きます。見つからない場合はインストール先を追加し、起動前にバージョンと実行ファイルのパスを確認してください。

![検出したサービスのバージョンと稼働状況](assets/environment.png)

- 対応する MySQL、Redis、Nginx、MinIO、Nacos を[起動・再起動](assets/service-start.png)できます。アプリや単独のサービスをログイン時に起動するには、先に Mac Manager 自体の自動起動を有効にします。
- [ポート変更](assets/service-ports.png)の前に対象の管理サービスを停止します。パスワードの設定方法はサービスごとに異なります。設定変更後は自動起動も再確認してください。
- [バージョン一覧](assets/versions.png)で JDK、Node.js、Python の導入済みバージョンと公式版を比較し、対応版をインストールします。既定値の変更は新しいターミナルにのみ反映されます。
- Homebrew でパッケージを導入するか、ローカルの Docker で対応する MySQL、PostgreSQL、Redis コンテナを作成します。
- Skill の一括更新前に配布元を確認します。[AI キャッシュとビルド](assets/ai-builds.png)では古い成果物をプロジェクトとバージョン別に整理し、ゴミ箱に入れる前に Finder で確認できます。

> Mac Manager を終了すると、直接起動した単独のサービスも停止します。Homebrew のサービスは個別の設定に従います。完全に削除する前にビルドを止め、重要なファイルをバックアップしてください。

## ソースからビルド

Apple シリコン搭載 Mac で Git、Swift 6、Python 3 を用意します。DMG を作成するには `--app-only` を外します。署名付き更新には[追加設定](docs/IN_APP_UPDATES.md)が必要です。

```bash
git clone https://github.com/wenkesong-li/MacManager.git
cd MacManager
BUILD_ARCHS="--arch arm64" bash scripts/build-dmg.sh --app-only
open ".build/dmg/Mac Manager.app"
```

<details>
<summary>テレメトリがないことを自分で確認する</summary>

バージョンの照会やパッケージの導入時には配布元に接続する場合があります。以下はインストール済みのアプリバンドルを調べる手順です。

アップデートの確認や Skill の検索では配布元に接続します。MinIO と Nacos の起動後には、ローカルのループバックアドレスでサービスの応答を確認します。

MalwareBazaar の定義ファイルのダウンロードは任意です。署名付きファイルに一致した場合、macOS が OCSP を使って署名証明書が失効しているかどうかを Apple に問い合わせることがあります。

アプリを起動した状態で次のコマンドを実行すると、アプリ内の各プロセスがその時点で開いているネットワーク接続を確認できます。すでに終了した接続は表示されません。

```bash
(
  app=$(cd "/Applications/Mac Manager.app" && pwd -P) || exit 1
  pids=$(ps -ww -axo pid=,comm= | awk -v prefix="$app/" '
    { pid=$1; sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "")
      if (index($0, prefix) == 1) print pid }' | paste -sd, -)
  if [ -n "$pids" ]; then
    ps -p "$pids" -o pid=,comm=
    lsof -nP -a -p "$pids" -i
  else
    echo "Mac Manager は起動していません。"
  fi
)
```

リポジトリのルートで次のコマンドを実行すると、アプリ本体と更新用コンポーネント（`Sparkle.framework`, `Autoupdate`, `Updater.app`, `Downloader.xpc`, `Installer.xpc`）に含まれるネットワーク API と URL を検査できます。

```bash
bash scripts/check-network-surface.sh "/Applications/Mac Manager.app"
```

</details>

## 利用条件

Mac Manager 3.0 で新たに提供する独自のコンテンツは非商用利用に限ります。第三者のコードと既存のコードには、引き続き元のライセンスが適用されます。 [LICENSE](LICENSE) · [セキュリティとプライバシー](SECURITY.md)
