# Mac Manager

<details>
<summary>Deutsch · Languages (21)</summary>

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · **Deutsch** · [Español](README.es.md) · [Français](README.fr.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [Русский](README.ru.md) · [Türkçe](README.tr.md) · [فارسی](README.fa.md) · [العربية](README.ar.md) · [हिन्दी](README.hi.md) · [Bahasa Indonesia](README.id.md) · [Nederlands](README.nl.md) · [Polski](README.pl.md) · [Svenska](README.sv.md) · [ไทย](README.th.md) · [Tiếng Việt](README.vi.md)

</details>

[3.0.0](https://github.com/wenkesong-li/MacManager/releases/tag/v3.0.0) · [DMG · Apple Silicon](https://github.com/wenkesong-li/MacManager/releases/download/v3.0.0/MacManager-3.0.0.dmg) · macOS 14+ · Swift 6 · [Versionen](https://github.com/wenkesong-li/MacManager/releases) · [Anleitung auf Chinesisch](docs/USER_GUIDE.zh-CN.md)

Autor [文可颂](https://github.com/wenkesong-li) · [Repositorys des Autors](https://github.com/wenkesong-li?tab=repositories) · [Projektarchiv](https://github.com/wenkesong-li/MacManager)

Prüfe den freien Speicherplatz oder starte einen Dienst direkt in der Menüleiste. Im Hauptfenster kannst du installierte Versionen vergleichen und alte Builds nach Projekt sortieren.

![Übersicht mit freiem Speicherplatz, CPU- und RAM-Auslastung](assets/locales/de.jpg)

## Erste Schritte

> Dieses Paket ist lokal signiert und wurde von Apple nicht notarisiert.

1. Diese Anleitung beschreibt den Quellstand 3.0.0. Prüfe Version, Prozessorarchitektur und Signaturhinweise. Ziehe **Mac Manager.app** in den Ordner **Programme**.
2. Ein Klick auf [**M**](assets/menu_bar.png) zeigt Systemwerte und Favoriten, ein Doppelklick öffnet das Hauptfenster und ein Rechtsklick das Werkzeugmenü.
3. In der Werkzeugübersicht kannst du Einträge verschieben oder ausblenden. Wähle in den Einstellungen ein Design und Tastenkürzel. Erteile nur benötigte Rechte.

**In der App aktualisieren** · Wenn du 1.38.28 von einer DMG installiert hast, wähle **Einstellungen → Info und Updates → Nach Updates suchen**. Mac Manager lädt nach Möglichkeit nur die Änderungen herunter, bei Bedarf das ganze Paket. Die Signatur wird vor der Installation geprüft.

## Arbeitsbereich anpassen

- Über die Palette im M-Menü wählst du das Design und die helle, dunkle oder automatische Darstellung. Die App folgt der Sprachreihenfolge deines Mac. In den Einstellungen stehen 21 Sprachen zur Wahl. Einige Details bleiben auf Englisch.
- Klicke auf das Laufwerk, um den Speicher zu untersuchen. CPU und Arbeitsspeicher öffnen die entsprechend sortierte Prozessliste. Der Name auf der Startseite erscheint auch im M-Menü.
- Bis zu drei Werkzeuge erscheinen nach mindestens drei Aufrufen in 14 Tagen. Per Rechtsklick lässt sich ein Vorschlag ausblenden. Beim Abschalten der Vorschläge werden die lokalen Zähler gelöscht. Angeheftete Werkzeuge bleiben erhalten.

<img src="assets/tray-theme.png" width="340" alt="Arbeitsbereich anpassen">

## Werkzeuge finden

| Bereich | Funktionen |
| --- | --- |
| **Bereinigung** | Caches, Protokolle, Papierkorb und Malware-Funde prüfen. Unter Leistung siehst du Prozesse und Anmeldeobjekte. |
| **Apps und Datenschutz** | Apps und Erweiterungen vor dem Entfernen prüfen, Updates suchen und Zugriffsrechte einsehen. |
| **Dateien** | Duplikate und große Dateien suchen, Ordner nebeneinander öffnen, Archive verwalten und Finder-Aktionen einrichten. |
| **Alltag** | [Einen Bereich auswählen](assets/capture.png), markieren, Text erkennen, übersetzen oder aufnehmen. [Bilder zuschneiden und drehen](assets/viewer.png) und die Zwischenablage durchsuchen. |
| **Ruhezustand** | [Timer einstellen](assets/awake.png). Für den Betrieb bei geschlossenem Deckel sind Netzstrom und ein genehmigtes Hilfsprogramm erforderlich. |

## Lokale Entwicklungsumgebung

Öffne **Developer → Environments → Quick scan**. Ergänze bei Bedarf den Installationsordner. Prüfe vor dem Start die Version und den Pfad der ausführbaren Datei.

![Erkannte Dienste mit Version und Status](assets/environment.png)

- Kompatible Installationen von MySQL, Redis, Nginx, MinIO und Nacos lassen sich [starten und neu starten](assets/service-start.png). Aktiviere zuerst den Anmeldestart von Mac Manager, dann den der Apps und eigenständigen Dienste.
- Stoppe den verwalteten Dienst, bevor du [Ports änderst](assets/service-ports.png). Passwortoptionen hängen vom Dienst ab. Prüfe nach Änderungen erneut den Autostart.
- Vergleiche JDK, Node.js und Python mit den [veröffentlichten Versionen](assets/versions.png) und installiere verfügbare Pakete. Die Standardversion gilt nur für neue Terminals.
- Installiere Pakete über Homebrew oder richte unterstützte MySQL-, PostgreSQL- und Redis-Container mit lokalem Docker ein.
- Prüfe vor Sammelupdates die Quellen der Skills. Unter [AI Cache & Builds](assets/ai-builds.png) kannst du ältere Builds nach Projekt und Version im Finder prüfen, bevor du sie in den Papierkorb legst.

> Beim Beenden stoppt Mac Manager die direkt gestarteten eigenständigen Dienste. Homebrew verwaltet seine Dienste selbst. Stoppe laufende Builds und sichere wichtige Dateien vor dem endgültigen Löschen.

## Aus dem Quellcode bauen

Für Apple Silicon brauchst du Git, Swift 6 und Python 3. Lass `--app-only` weg, um ein DMG zu erstellen. Signierte Updates erfordern [weitere Einstellungen](docs/IN_APP_UPDATES.md).

```bash
git clone https://github.com/wenkesong-li/MacManager.git
cd MacManager
BUILD_ARCHS="--arch arm64" bash scripts/build-dmg.sh --app-only
open ".build/dmg/Mac Manager.app"
```

<details>
<summary>Telemetriefreiheit selbst überprüfen</summary>

Versionsabfragen und Paketinstallationen können Anbieter kontaktieren. Die folgenden Befehle prüfen das installierte App-Paket.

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

</details>

## Nutzungsbedingungen

Die mit Mac Manager 3.0 neu bereitgestellten eigenen Inhalte dürfen ausschließlich nicht kommerziell genutzt werden. Für Code Dritter und bestehenden Code gelten weiterhin die ursprünglichen Lizenzen. [LICENSE](LICENSE) · [Datenschutz und Sicherheit](SECURITY.md)
