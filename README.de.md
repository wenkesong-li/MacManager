<p align="center"><img src="assets/app_icon.png" width="96" alt="Mac Manager"></p>
<h1 align="center">Mac Manager</h1>

[简体中文](README.md) · [English](README.en.md) · [Download](https://github.com/wenkesong-li/MacManager/releases/latest) · [Lizenz](LICENSE)

Mit Mac Manager siehst du die Systemauslastung direkt in der Menüleiste. Im Hauptfenster kannst du den Speicherplatz prüfen, Aufnahmen bearbeiten und lokale Entwicklungsdienste starten.

![Startansicht von Mac Manager mit CPU, Arbeitsspeicher, Festplatte und häufig verwendeten Werkzeugen](assets/demo.png)

*Die Abbildungen zeigen die chinesische Oberfläche mit Beispieldaten.*

## Installation

1. Lade die DMG-Datei aus den [GitHub-Releases](https://github.com/wenkesong-li/MacManager/releases/latest) herunter. Die veröffentlichte Version 1.38.22 benötigt einen Mac mit Apple-Chip und macOS 14 oder neuer.
2. Öffne das Image und ziehe **Mac Manager** in den Ordner **Programme**. Die App ist lokal signiert und wurde nicht von Apple notarisiert. macOS kann deshalb eine Warnung anzeigen.
3. Öffne die App. Erteile Berechtigungen passend zur Funktion, etwa für die Bildschirmaufnahme, wenn du ein Video aufzeichnen möchtest.

## Das M in der Menüleiste

- **Einmal klicken** zeigt CPU, Arbeitsspeicher, freien Speicherplatz und Papierkorb. Über **Bearbeiten** wählst du die Schnellzugriffe aus und ordnest sie per Drag-and-drop an.
- **Doppelklicken** öffnet das Hauptfenster.
- **Rechtsklicken** zeigt die Werkzeugliste.

Wähle für eine Aufnahme zuerst einen Bereich aus. Standardmäßig entsteht ein Bildschirmfoto. Für ein Video wechselst du zur Bildschirmaufnahme und wartest den Countdown ab. Im [Aufnahmefenster](assets/capture.png) kannst du die gespeicherten Dateien ansehen und löschen.

## Lokale Dienste verwalten

Öffne in den Entwicklerwerkzeugen die Umgebungsverwaltung und starte den Schnellscan. Die Liste zeigt die erkannten Dienste mit Version, Pfad und Status. Prüfe vor dem Start, welche Installation du ausgewählt hast.

![Lokale Dienste in der Umgebungsverwaltung](assets/environment.png)

Der **Quellstand 1.38.23** unterstützt neben MySQL, Redis und Nginx auch den direkten Start von MinIO und Nacos 3.3.1. Im veröffentlichten DMG 1.38.22 fehlen die Startfunktionen für diese beiden Dienste.

- Für die direkte Steuerung werden passende Installationen unter `~/Developer/Tools` oder `~/Documents/development tools` geprüft. MinIO liest `minio/config/minio.env`. Nacos verwendet Oracle JDK 17 und `nacos/conf/application.properties`.
- Aktiviere für den automatischen Start zuerst „Beim Anmelden starten“ für Mac Manager und dann den Schalter am Dienst. Bei Konflikten prüfe, ob schon ein anderer Dienst denselben Port belegt.
- Direkt gestartete Instanzen kannst du stoppen und neu starten. Beim Beenden von Mac Manager werden sie beendet. Für extern gestartete Instanzen verwendest du das jeweilige Startprogramm.

Unter [KI-Cache und Build-Dateien](assets/ai-builds.png) kannst du ältere Installationspakete prüfen und in den Papierkorb verschieben. Die neueste Version jeder Gruppe bleibt erhalten. Prüfe die Auswahl, bevor du den Papierkorb leerst. Die Skill-Verwaltung kann alle installierten Skills auf Updates prüfen und ausgewählte Skills gemeinsam aktualisieren.

## Aus dem Quellcode bauen

Für 1.38.23 benötigst du auf einem Mac mit Apple-Chip die Swift-6-Toolchain, Python 3 und Git. Die folgenden Befehle starten die App direkt im Projektordner. Eine installierte Version bleibt unverändert.

```bash
git clone https://github.com/wenkesong-li/MacManager.git
cd MacManager
BUILD_ARCHS="--arch arm64" bash scripts/build-dmg.sh --app-only
open ".build/dmg/Mac Manager.app"
```

## Telemetriefreiheit selbst überprüfen

Versionsprüfungen, Skill-Downloads und die optionale Aktualisierung der MalwareBazaar-Datenbank können Netzwerkzugriffe auslösen. Bei einem Treffer für eine signierte Datei kann macOS über Apples OCSP-Dienst prüfen, ob das Signaturzertifikat widerrufen wurde. Für MinIO und Nacos prüft Mac Manager die Betriebsbereitschaft lokal.

Öffne Mac Manager und führe diesen Befehl im Terminal aus. Er zeigt die aktuellen Netzwerkverbindungen der Prozesse aus dem App-Paket. Eine Momentaufnahme erfasst keine bereits beendeten Verbindungen.

```bash
(
  app=$(cd "/Applications/Mac Manager.app" && pwd -P) || exit 1
  pids=$(ps -ww -axo pid=,comm= | awk -v root="$app/" '
    { pid=$1; sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "")
      if (index($0, root) == 1) print pid }' | paste -sd, -)
  if [ -n "$pids" ]; then
    lsof -nP -a -p "$pids" -i
  fi
)
```

Im Stammverzeichnis des Quellcodes kannst du zusätzlich die Netzwerkfunktionen und festen URLs im installierten App-Paket prüfen. Die Prüfung umfasst auch `Sparkle.framework`, `Autoupdate`, `Updater.app`, `Downloader.xpc`, `Installer.xpc`.

```bash
bash scripts/check-network-surface.sh "/Applications/Mac Manager.app"
```

[Datenschutz und Sicherheit](SECURITY.md) · [BSD-3-Clause](LICENSE)
