# Mac Manager

Check Mac performance from the menu bar, run local development services, and manage screenshots, files and app updates. Built with Swift 6 and SwiftUI for macOS 14 or later.

[Download](https://github.com/wenkesong-li/MacManager/releases/latest) · [简体中文](README.md) · [Illustrated guide in Chinese](docs/USER_GUIDE.zh-CN.md) · [Release history](https://github.com/wenkesong-li/MacManager/releases)

![Mac Manager dashboard with CPU, memory, storage, network and quick actions](assets/demo.png)

## Get started

1. Download the DMG from [Releases](https://github.com/wenkesong-li/MacManager/releases/latest). Drag **Mac Manager.app** into Applications and launch it.
2. Click **M** in the menu bar for system metrics and shortcuts. Double-click it for the main window, or right-click it for a list of tools.
3. Open Settings to review the permissions used by each feature, configure shortcuts and choose whether to run in the background at login.

The v1.38.22 DMG is for Apple Silicon. It is locally signed and has not been notarized by Apple. The screenshots show the 1.38.23 interface with sample projects and files. For direct MinIO and Nacos control, use version 1.38.23 or later. If the release has yet to appear, build from source below.

## Run a local development stack

Open **Developer Tools → Environment Control** and choose **Quick scan**. Review each service’s version, location and running state before starting it.

![Local services with versions, paths, ports and controls](assets/environment.png)

- Start, stop or restart supported Homebrew services and compatible standalone installations of MySQL, Redis, Nginx, MinIO and Nacos. Open the MinIO or Nacos console once the service is ready.
- To switch from another manager, stop the service there and check its login settings first. Mac Manager controls standalone processes it starts and stops them when you quit. Homebrew manages its own services.
- Enable Mac Manager at login before enabling automatic startup for a standalone service or app. Pin frequently used apps and enable the dedicated menu bar icon for quick access.
- Review developer tools, installers and caches. Check all installed skills for updates, inspect their sources and update selected skills.

See the [directory layout and service prerequisites](docs/USER_GUIDE.zh-CN.md#本地服务).

## Reclaim build space

In **AI Cache & Builds**, choose the folders to scan and review candidates by project and version. The example keeps Studio 3.1.0 and identifies two older packages. Stop active builds and eject mounted images before confirming. Items moved to the Trash continue to use disk space until permanently removed.

![Older Studio installers alongside the version to keep](assets/ai-builds.png)

## Desktop tools

| ![Capture and recording controls](assets/capture.png) | ![Keep-awake timer and power options](assets/awake.png) |
| --- | --- |
| **Screen capture** — Select a region, add annotations, sample colors, pixelate sensitive areas, extract text or start a recording. | **Keep awake** — Set a timer for a build or download and choose whether to let the display sleep. |

- Search clipboard history for the current session and paste as plain text.
- Browse files in a separate window, configure Finder context actions or create password-protected ZIP archives.
- Inspect disk usage, review duplicate files and app leftovers, and check for software updates.

## Build from source

On an Apple Silicon Mac with a Swift 6 toolchain, Python 3 and Git, run the following commands. The app stays in the checkout until you move it.

```bash
git clone https://github.com/wenkesong-li/MacManager.git
cd MacManager
BUILD_ARCHS="--arch arm64" bash scripts/build-dmg.sh --app-only
open ".build/dmg/Mac Manager.app"
```

Omit `--app-only` to create a DMG. See [in-app updates](docs/IN_APP_UPDATES.md) for feed and signing requirements.

<details>
<summary>Network activity and verification commands</summary>

### Verify no telemetry yourself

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

## Project resources

[Contributing](CONTRIBUTING.md) · [Verification](docs/TESTING.md) · [Releases](docs/RELEASING.md) · [Security](SECURITY.md) · [BSD 3-Clause license](LICENSE)

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md) · [Italiano](README.it.md) · [Português](README.pt-BR.md) · [Русский](README.ru.md) · [Türkçe](README.tr.md) · [فارسی](README.fa.md)
