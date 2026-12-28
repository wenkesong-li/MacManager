<p align="center"><img src="assets/app_icon.png" alt="" width="100"></p>
<h1 align="center">Mac Manager</h1>

<p align="center"><a href="README.md">简体中文</a> · <a href="README.en.md">English</a> · <a href="https://github.com/wenkesong-li/MacManager/releases/latest">GitHub Releases</a></p>

Mac Manager 將系統維護與開發環境管理工具整合到 macOS 選單列。按一下 **M** 即可查看 CPU、記憶體用量和磁碟可用空間。按兩下開啟主視窗，按右鍵則會顯示工具選單。

![顯示範例資料的 Mac Manager 首頁](assets/demo.png)

## 安裝

請在搭載 Apple 晶片、執行 macOS 14 或以上版本的 Mac 上開啟 [DMG](https://github.com/wenkesong-li/MacManager/releases/latest)，將 **Mac Manager** 拖到「應用程式」資料夾。使用各項功能時再授予所需權限，例如擷取螢幕畫面時允許螢幕錄製。

1.38.22 安裝包採用本機簽章，尚未通過 Apple 公證。macOS 可能會阻擋應用程式啟動，安裝前請先閱讀發行說明。

## 常用功能

- **清理磁碟**　掃描後逐項核對檔案路徑和大小，勾選要移到垃圾桶的項目。
- **截圖與錄影**　框選範圍後即可加入標註、辨識文字，或切換為錄影。若只想將截圖放到剪貼板，請開啟複製功能並關閉檔案儲存。
- **桌面工具**　自訂常用捷徑、啟用剪貼板記錄，或在長時間執行工作時讓 Mac 保持喚醒。檔案管理器支援多欄並排瀏覽、壓縮與解壓縮。

## 管理本機服務

前往「**開發者管理 → 環境控制**」執行快速掃描，確認軟體安裝路徑後，即可管理 MySQL、Redis 和 Nginx。**1.38.23** 原始碼新增直接啟動 MinIO 和 Nacos 3.3.1 的功能，其中 Nacos 使用 Oracle JDK 17。已發行的 1.38.22 DMG 尚未包含這兩項啟動功能。

![示範環境中的本機服務清單與登入時自動啟動設定](assets/environment.png)

若要在登入時自動啟動服務，請一併開啟 Mac Manager 的登入時啟動選項。對於獨立安裝的服務，只有由 Mac Manager 啟動的程序才能在此停止或重新啟動。其他分頁支援批次更新 Skill，也能按群組保留最新版本，整理舊版建置檔案。

## 自行驗證無遙測

檢查更新或搜尋 Skill 時，應用程式可能會連線至發佈來源。啟動 MinIO 或 Nacos 後，應用程式會透過本機回送位址確認服務是否有回應。

您可自行決定是否下載 MalwareBazaar 病毒碼。若已簽署檔案的雜湊值符合病毒碼，macOS 可能會透過 OCSP 向 Apple 查詢簽署憑證是否已被撤銷。

開啟 Mac Manager 後執行以下指令，查看應用程式套件內各程序目前的網路連線。已關閉的連線不會列出。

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
    echo "找不到執行中的 Mac Manager 程序。"
  fi
)
```

在原始碼根目錄執行以下指令，可檢查應用程式與更新元件（`Sparkle.framework`, `Autoupdate`, `Updater.app`, `Downloader.xpc`, `Installer.xpc`）使用的網路 API 和內嵌網址。

```bash
bash scripts/check-network-surface.sh "/Applications/Mac Manager.app"
```

---

[隱私權與安全性](SECURITY.md) · [BSD-3-Clause](LICENSE)
