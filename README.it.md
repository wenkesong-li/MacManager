<p align="center"><img src="assets/app_icon.png" alt="" width="100"></p>
<h1 align="center">Mac Manager</h1>

<p align="center"><a href="README.md">简体中文</a> · <a href="README.en.md">English</a> · <a href="https://github.com/wenkesong-li/MacManager/releases/latest">GitHub Releases</a></p>

Mac Manager raccoglie nella barra dei menu di macOS gli strumenti per la manutenzione del Mac e lo sviluppo. Fai clic su **M** per controllare CPU, memoria e spazio disponibile. Fai doppio clic per aprire la finestra principale o clic con il tasto destro per vedere l’elenco degli strumenti.

![Pannello principale di Mac Manager con dati di esempio](assets/demo.png)

## Installazione

Su un Mac con chip Apple e macOS 14 o successivo, apri il [DMG](https://github.com/wenkesong-li/MacManager/releases/latest) e trascina **Mac Manager** nella cartella **Applicazioni**. Concedi i permessi quando usi le singole funzioni, ad esempio la registrazione dello schermo per le istantanee.

Il pacchetto 1.38.22 ha una firma locale e non è stato autenticato da Apple. macOS potrebbe impedirne l’apertura. Consulta le note di rilascio prima di installarlo.

## Strumenti di uso quotidiano

- **Pulizia.** Avvia l’analisi, controlla percorsi e dimensioni e seleziona gli elementi da spostare nel Cestino.
- **Schermo.** Seleziona un’area per aggiungere annotazioni, estrarre il testo o registrare un video. Per copiare un’istantanea negli appunti senza creare un file, attiva la copia e disattiva il salvataggio su disco.
- **Scrivania.** Fissa le azioni preferite, attiva la cronologia degli appunti quando serve e tieni il Mac sveglio finché termina un lavoro. Puoi anche aprire cartelle in più pannelli e comprimere file.

## Servizi locali

In **Developer Tools → Environment Control** avvia una scansione rapida e verifica i percorsi di installazione. Puoi gestire MySQL, Redis e Nginx. Il codice sorgente **1.38.23** aggiunge l’avvio diretto di MinIO e Nacos 3.3.1. Per Nacos viene usato Oracle JDK 17. Queste due opzioni non sono ancora disponibili nel DMG 1.38.22.

![Servizi locali e opzioni di avvio al login in un ambiente di esempio](assets/environment.png)

Per avviare un servizio al login, abilita anche l’apertura di Mac Manager al login. L’app può arrestare e riavviare solo le istanze autonome avviate dall’app stessa. Nelle schede adiacenti puoi aggiornare più Skill e rivedere i vecchi pacchetti di compilazione, mantenendo la versione più recente di ogni gruppo.

## Verifica tu stesso l'assenza di telemetria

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

---

[Sicurezza e privacy](SECURITY.md) · [BSD-3-Clause](LICENSE)
