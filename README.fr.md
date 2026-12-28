<p align="center"><img src="assets/app_icon.png" alt="" width="100"></p>
<h1 align="center">Mac Manager</h1>

<p align="center"><a href="README.md">简体中文</a> · <a href="README.en.md">English</a> · <a href="https://github.com/wenkesong-li/MacManager/releases/latest">GitHub Releases</a></p>

Mac Manager regroupe les outils de maintenance et de développement dans la barre des menus de macOS. Cliquez sur **M** pour consulter la charge du processeur, la mémoire et l’espace libre. Double-cliquez pour ouvrir la fenêtre principale ou faites un clic droit pour accéder aux outils.

![Tableau de bord de Mac Manager avec des données d’exemple](assets/demo.png)

## Installation

Sur un Mac avec puce Apple sous macOS 14 ou ultérieur, ouvrez le [DMG](https://github.com/wenkesong-li/MacManager/releases/latest), puis faites glisser **Mac Manager** vers **Applications**. Accordez les autorisations au moment d’utiliser chaque outil, par exemple l’enregistrement de l’écran pour les captures.

Le paquet 1.38.22 porte une signature locale et n’a pas été notarié par Apple. macOS peut en bloquer l’ouverture. Lisez les notes de la version avant l’installation.

## Au quotidien

- **Nettoyage.** Lancez une analyse, examinez les chemins et les tailles, puis sélectionnez les éléments à déplacer dans la Corbeille.
- **Capture.** Délimitez une zone, annotez une image, extrayez du texte ou passez à l’enregistrement vidéo. Pour une capture sans fichier, choisissez la copie dans le presse-papiers et désactivez l’enregistrement sur disque.
- **Bureau.** Épinglez vos raccourcis, activez l’historique du presse-papiers à la demande et empêchez la mise en veille pendant une tâche. Le gestionnaire de fichiers propose plusieurs volets et des outils de compression.

## Services locaux

Dans **Developer Tools → Environment Control**, lancez une analyse rapide et vérifiez le chemin de l’installation. Vous pouvez gérer MySQL, Redis et Nginx. Le code source de la version **1.38.23** ajoute le lancement direct de MinIO et de Nacos 3.3.1 avec Oracle JDK 17 pour Nacos. Le DMG 1.38.22 ne propose pas encore ces deux commandes.

![Liste des services et options d’ouverture de session dans un environnement de démonstration](assets/environment.png)

Pour démarrer un service à l’ouverture de session, activez aussi le lancement de Mac Manager dans les réglages. Seuls les processus autonomes lancés par l’application peuvent être arrêtés ou redémarrés depuis celle-ci. Les onglets voisins permettent de mettre à jour plusieurs Skills et de repérer les anciens paquets de compilation en conservant la version la plus récente de chaque groupe.

## Vérifiez l'absence de télémétrie vous-même

Les recherches de mises à jour et de Skills peuvent contacter leurs sources en ligne. Après le démarrage de MinIO ou de Nacos, l’application vérifie leur disponibilité sur l’interface locale.

Le téléchargement des signatures MalwareBazaar est facultatif. Si une empreinte correspond à un fichier signé, macOS peut demander à Apple par OCSP si le certificat de signature a été révoqué.

Lancez Mac Manager et exécutez cette commande pour voir les connexions ouvertes par les processus du paquet. Un relevé ponctuel ne montre pas les connexions déjà fermées.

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
    echo "Mac Manager est fermé."
  fi
)
```

Depuis la racine du dépôt, vérifiez aussi les API réseau et les URL intégrées à l’application et aux composants de mise à jour (`Sparkle.framework`, `Autoupdate`, `Updater.app`, `Downloader.xpc`, `Installer.xpc`).

```bash
bash scripts/check-network-surface.sh "/Applications/Mac Manager.app"
```

---

[Confidentialité et sécurité](SECURITY.md) · [BSD-3-Clause](LICENSE)
