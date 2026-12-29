# Mac Manager

<details>
<summary>Italiano · Languages (21)</summary>

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md) · **Italiano** · [Português (Brasil)](README.pt-BR.md) · [Русский](README.ru.md) · [Türkçe](README.tr.md) · [فارسی](README.fa.md) · [العربية](README.ar.md) · [हिन्दी](README.hi.md) · [Bahasa Indonesia](README.id.md) · [Nederlands](README.nl.md) · [Polski](README.pl.md) · [Svenska](README.sv.md) · [ไทย](README.th.md) · [Tiếng Việt](README.vi.md)

</details>

[3.0.0](https://github.com/wenkesong-li/MacManager/releases/tag/v3.0.0) · [DMG · Apple Silicon](https://github.com/wenkesong-li/MacManager/releases/download/v3.0.0/MacManager-3.0.0.dmg) · macOS 14+ · Swift 6 · [Versioni](https://github.com/wenkesong-li/MacManager/releases) · [Guida in cinese](docs/USER_GUIDE.zh-CN.md)

Autore [文可颂](https://github.com/wenkesong-li) · [Repository dell’autore](https://github.com/wenkesong-li?tab=repositories) · [Repository del progetto](https://github.com/wenkesong-li/MacManager)

Controlla lo spazio libero o avvia un servizio dalla barra dei menu. Nella finestra principale puoi confrontare le versioni installate e organizzare le build per progetto.

![Spazio libero e utilizzo di CPU e memoria](assets/locales/it.jpg)

## Primo avvio

> Il pacchetto ha una firma locale e non è stato autenticato da Apple.

1. La guida descrive i sorgenti 3.0.0. Verifica versione, architettura e note sulla firma prima di trascinare **Mac Manager.app** in **Applicazioni**.
2. Fai clic su [**M**](assets/menu_bar.png) per vedere lo stato del sistema e i comandi preferiti. Il doppio clic apre la finestra principale, il clic destro mostra gli strumenti.
3. Nella libreria puoi riordinare o nascondere gli strumenti. In Impostazioni scegli uno dei tre temi, configura le scorciatoie e concedi solo i permessi necessari.

**Aggiornare dall’app** · Se hai installato la versione 1.38.28 da un DMG, scegli **Impostazioni → Informazioni e aggiornamenti → Controlla aggiornamenti**. Mac Manager scarica solo le modifiche, se disponibili, o il pacchetto completo se necessario. Prima di installarlo ne verifica la firma.

## Personalizza lo spazio di lavoro

- Apri la tavolozza nel pannello M per scegliere tema e aspetto chiaro, scuro o di sistema. L’app segue le lingue preferite del Mac. Nelle impostazioni puoi scegliere fra 21 lingue. Alcuni dettagli rimangono in inglese.
- Fai clic sul disco per esplorare lo spazio, oppure su CPU e memoria per ordinare i processi. Il nome modificato nella schermata iniziale appare anche nel pannello M.
- La schermata iniziale suggerisce fino a tre strumenti aperti almeno tre volte in 14 giorni. Il clic destro rimuove un suggerimento. Disattivando i suggerimenti cancelli i conteggi locali e conservi gli strumenti fissati.

<img src="assets/tray-theme.png" width="340" alt="Personalizza lo spazio di lavoro">

## Dove trovare gli strumenti

| Sezione | Operazioni |
| --- | --- |
| **Pulizia** | Controlla cache, registri, Cestino e risultati della scansione antimalware. In Prestazioni trovi processi ed elementi di login. |
| **App e privacy** | Esamina app ed estensioni prima di rimuoverle, cerca aggiornamenti e controlla i permessi. |
| **File** | Trova duplicati e file grandi, affianca cartelle, gestisci archivi e aggiungi azioni al Finder. |
| **Strumenti quotidiani** | [Seleziona un’area](assets/capture.png) per annotare, riconoscere testo, tradurre o registrare. [Ritaglia o ruota immagini](assets/viewer.png) e cerca nella cronologia degli appunti. |
| **Sospensione** | [Imposta un timer](assets/awake.png). Per continuare a lavorare a schermo chiuso, collega l’alimentatore e autorizza il programma ausiliario. |

## Ambiente di sviluppo locale

Apri **Developer → Environments → Quick scan**. Se manca uno strumento aggiungi la cartella di installazione. Controlla versione e percorso dell’eseguibile prima dell’avvio.

![Servizi rilevati con versione e stato](assets/environment.png)

- [Avvia o riavvia](assets/service-start.png) le installazioni compatibili di MySQL, Redis, Nginx, MinIO e Nacos. Abilita prima l’avvio di Mac Manager al login, poi quello delle app o dei servizi autonomi.
- Arresta il servizio gestito prima di [modificare le porte](assets/service-ports.png). Le opzioni per le password variano in base al servizio. Dopo le modifiche verifica di nuovo l’avvio al login.
- Confronta JDK, Node.js e Python installati con le [versioni pubblicate](assets/versions.png) e installa quelle supportate. La versione predefinita si applica solo ai nuovi terminali.
- Installa pacchetti tramite Homebrew o distribuisci i container MySQL, PostgreSQL e Redis supportati con Docker in locale.
- Verifica le fonti delle Skill prima degli aggiornamenti in blocco. In [AI Cache & Builds](assets/ai-builds.png), esamina nel Finder le vecchie build per progetto e versione prima di spostarle nel Cestino.

> Quando esci da Mac Manager si arrestano i servizi autonomi avviati direttamente dall’app. Homebrew gestisce i propri servizi. Interrompi le compilazioni e salva una copia dei file importanti prima della cancellazione definitiva.

## Compilazione dai sorgenti

Su un Mac con chip Apple servono Git, Swift 6 e Python 3. Ometti `--app-only` per creare un DMG. Gli aggiornamenti firmati richiedono una [configurazione aggiuntiva](docs/IN_APP_UPDATES.md).

```bash
git clone https://github.com/wenkesong-li/MacManager.git
cd MacManager
BUILD_ARCHS="--arch arm64" bash scripts/build-dmg.sh --app-only
open ".build/dmg/Mac Manager.app"
```

<details>
<summary>Verifica tu stesso l'assenza di telemetria</summary>

Il catalogo delle versioni e i programmi di installazione possono contattare i fornitori. I comandi seguenti esaminano il pacchetto installato.

Le ricerche di aggiornamenti e di Skill possono contattare le rispettive fonti online. Dopo l’avvio di MinIO o Nacos, l’app verifica che il servizio risponda sull’interfaccia locale.

Il download delle firme di MalwareBazaar è facoltativo. Se viene rilevata una corrispondenza con un file firmato, macOS può chiedere ad Apple tramite OCSP se il certificato di firma è stato revocato.

Con l’app aperta, esegui questo comando per vedere le connessioni dei processi del pacchetto. Il risultato mostra solo le connessioni aperte in quel momento.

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
    echo "Mac Manager non è in esecuzione."
  fi
)
```

Dalla radice del repository, controlla anche le API di rete e gli URL inclusi nell’app e nei componenti di aggiornamento (`Sparkle.framework`, `Autoupdate`, `Updater.app`, `Downloader.xpc`, `Installer.xpc`).

```bash
bash scripts/check-network-surface.sh "/Applications/Mac Manager.app"
```

</details>

## Condizioni d’uso

I nuovi contenuti originali introdotti in Mac Manager 3.0 sono riservati all’uso non commerciale. Il codice di terzi e quello preesistente mantengono le licenze originali. [LICENSE](LICENSE) · [Sicurezza e privacy](SECURITY.md)
