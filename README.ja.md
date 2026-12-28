<p align="center"><img src="assets/app_icon.png" alt="" width="100"></p>
<h1 align="center">Mac Manager</h1>

<p align="center"><a href="README.md">简体中文</a> · <a href="README.en.md">English</a> · <a href="https://github.com/wenkesong-li/MacManager/releases/latest">GitHub Releases</a></p>

Mac Manager は、Mac のメンテナンスと開発環境の管理をメニューバーから行える macOS アプリです。**M** をクリックすると CPU、メモリ、ディスクの空き容量を確認できます。ダブルクリックでメインウインドウが、右クリックでツール一覧が開きます。

![サンプルデータを使った Mac Manager のホーム画面](assets/demo.png)

## インストール

Apple シリコン搭載の Mac と macOS 14 以降が必要です。[DMG](https://github.com/wenkesong-li/MacManager/releases/latest) を開き、**Mac Manager** を「アプリケーション」にドラッグしてください。スクリーンショットを撮るときに画面収録を許可するなど、機能を使う際に必要な権限を付与します。

配布版 1.38.22 はローカル署名を使用しており、Apple の公証を受けていません。macOS が起動をブロックする場合があります。インストール前にリリースノートをご確認ください。

## よく使う機能

- **ディスクの整理**　スキャン結果でファイルの場所とサイズを確認し、ゴミ箱に移す項目を選択します。
- **スクリーンショットと画面収録**　範囲を指定してから、注釈の追加、文字認識、録画への切り替えができます。画像をファイルに残さない場合は、クリップボードへのコピーをオンにし、ファイルへの保存をオフにします。
- **作業の効率化**　よく使う操作を固定したり、クリップボード履歴を有効にしたり、処理が終わるまでスリープを防いだりできます。複数のフォルダを並べてファイルを整理し、圧縮や展開もできます。

## ローカルサービスの管理

**Developer Tools → Environment Control** でクイックスキャンを実行し、インストール先を確認します。MySQL、Redis、Nginx を管理できます。ソース版 **1.38.23** では MinIO と Nacos 3.3.1 の直接起動にも対応しました。Nacos には Oracle JDK 17 を使用します。配布版 1.38.22 の DMG にはこの 2 つの起動機能は含まれていません。

![デモ環境で検出したローカルサービスとログイン時の起動設定](assets/environment.png)

ログイン時にサービスを自動起動するには、Mac Manager 自体もログイン時に開くよう設定してください。単体でインストールしたサービスを停止・再起動できるのは、Mac Manager から起動した場合に限ります。隣のタブでは、複数の Skill をまとめて更新したり、グループごとに最新版を残して古いビルドを整理したりできます。

## テレメトリがないことを自分で確認する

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

---

[セキュリティとプライバシー](SECURITY.md) · [BSD-3-Clause](LICENSE)
