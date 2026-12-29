# Mac Manager

<details>
<summary>English · Languages (21)</summary>

[简体中文](README.md) · **English** · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [Русский](README.ru.md) · [Türkçe](README.tr.md) · [فارسی](README.fa.md) · [العربية](README.ar.md) · [हिन्दी](README.hi.md) · [Bahasa Indonesia](README.id.md) · [Nederlands](README.nl.md) · [Polski](README.pl.md) · [Svenska](README.sv.md) · [ไทย](README.th.md) · [Tiếng Việt](README.vi.md)

</details>

[3.0.0](https://github.com/wenkesong-li/MacManager/releases/tag/v3.0.0) · [DMG · Apple Silicon](https://github.com/wenkesong-li/MacManager/releases/download/v3.0.0/MacManager-3.0.0.dmg) · macOS 14+ · Swift 6 · [Releases](https://github.com/wenkesong-li/MacManager/releases) · [Guide in Chinese](docs/USER_GUIDE.zh-CN.md)

Author [文可颂](https://github.com/wenkesong-li) · [Author’s repositories](https://github.com/wenkesong-li?tab=repositories) · [Project repository](https://github.com/wenkesong-li/MacManager)

Use the menu bar to check free space or start a local service. Open the main window to compare installed versions, review cleanup candidates by project or annotate a screenshot.

![Overview with disk space, CPU and memory usage](assets/locales/en.jpg)

## First launch

> This build is signed locally and has not been notarized by Apple.

1. Check the version, architecture and signing notes in **Releases**. Drag **Mac Manager.app** to **Applications**.
2. Click [**M**](assets/menu_bar.png) for system metrics and pinned actions. Double-click to open the main window or right-click for the tools menu.
3. Use **Library** to reorder or hide tools. In **Settings**, choose one of three themes, set shortcuts and grant permissions only as needed.

**Update in the app** · If you installed 1.38.28 from a DMG, go to **Settings → About & updates → Check for Updates**. Mac Manager verifies the update signature and uses a smaller delta download when available, falling back to the full package if needed.

## Make the workspace yours

- Open the palette in the M panel to choose a theme and light, dark or system appearance. In Settings, select a language or let the Mac choose among 21 supported languages. Some tool details still use English.
- Click the disk to explore storage. Click CPU or memory to sort processes by usage. Edit the name on Home to change it in the M panel too.
- Home suggests up to three tools you opened at least three times in 14 days. Right-click to dismiss a suggestion. Turning off suggestions clears local counts and keeps your pins.

<img src="assets/tray-theme.png" width="340" alt="Make the workspace yours">

## Where to find a tool

| Workspace | What you can do |
| --- | --- |
| **Care** | Inspect caches, logs, Trash and malware scan results. Review processes and login items under Performance. |
| **Apps & Privacy** | Review apps and extensions before removal, check for updates and inspect app permissions. |
| **Files** | Find duplicates and large files, browse folders side by side, manage archives and add Finder actions. |
| **Everyday tools** | [Select a region](assets/capture.png) for annotation, OCR, translation or recording. [Crop or rotate images](assets/viewer.png) and search clipboard history. |
| **Keep Awake** | [Set a timer](assets/awake.png). Background operation with the lid closed requires power and an approved helper. |

## Local development

Open **Developer → Environments → Quick scan**. Add an installation folder if anything is missing. Check the version and executable path before starting a service.

![Detected services with version, path and running state](assets/environment.png)

- [Start or restart](assets/service-start.png) compatible MySQL, Redis, Nginx, MinIO and Nacos installations. Enable Mac Manager at login before scheduling apps or standalone services.
- Stop managed instances before [changing ports](assets/service-ports.png). Review password options by service and reconfirm login startup after configuration changes.
- Compare installed JDK, Node.js and Python versions with [published releases](assets/versions.png). Install supported builds. Changing the default affects new terminals only.
- Install packages via Homebrew or deploy supported MySQL, PostgreSQL and Redis containers with a local Docker engine.
- Check Skill sources before bulk updates. In [AI Cache & Builds](assets/ai-builds.png), inspect older builds by project and version in Finder before moving them to Trash.

> Quitting stops standalone services launched directly by Mac Manager. Homebrew manages its own services. Stop active builds and back up important files before permanent deletion.

## Build from source

On Apple silicon, use Git, Swift 6 and Python 3. Omit `--app-only` to build a DMG. Signed updates require [additional configuration](docs/IN_APP_UPDATES.md).

```bash
git clone https://github.com/wenkesong-li/MacManager.git
cd MacManager
BUILD_ARCHS="--arch arm64" bash scripts/build-dmg.sh --app-only
open ".build/dmg/Mac Manager.app"
```

<details>
<summary>Verify no telemetry yourself</summary>

Version catalogs and package installers may contact upstream servers. The checks below cover the installed app bundle.

Network requests include app updates, skill downloads, checks for other software updates and optional malware definitions. Mac Manager probes local loopback addresses to check readiness for managed MinIO and Nacos services. When a signed file matches a MalwareBazaar entry, macOS may ask Apple whether the signing certificate was revoked (OCSP).

From the source directory for your installed version, check the app bundle, including Sparkle.framework, Autoupdate, Updater.app, Downloader.xpc and Installer.xpc. The second command lists current connections for executables inside the application bundle. External development services are outside that check. A single snapshot cannot establish past activity.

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

## Terms of use

New original material introduced in Mac Manager 3.0 is for non-commercial use only. Third-party and pre-existing code retain their original licenses. [LICENSE](LICENSE) · [Security](SECURITY.md)
