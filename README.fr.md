# Mac Manager

<details>
<summary>Français · Languages (21)</summary>

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · **Français** · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [Русский](README.ru.md) · [Türkçe](README.tr.md) · [فارسی](README.fa.md) · [العربية](README.ar.md) · [हिन्दी](README.hi.md) · [Bahasa Indonesia](README.id.md) · [Nederlands](README.nl.md) · [Polski](README.pl.md) · [Svenska](README.sv.md) · [ไทย](README.th.md) · [Tiếng Việt](README.vi.md)

</details>

[3.0.0](https://github.com/wenkesong-li/MacManager/releases/tag/v3.0.0) · [DMG · Apple Silicon](https://github.com/wenkesong-li/MacManager/releases/download/v3.0.0/MacManager-3.0.0.dmg) · macOS 14+ · Swift 6 · [Versions](https://github.com/wenkesong-li/MacManager/releases) · [Guide en chinois](docs/USER_GUIDE.zh-CN.md)

Auteur [文可颂](https://github.com/wenkesong-li) · [Dépôts de l’auteur](https://github.com/wenkesong-li?tab=repositories) · [Dépôt du projet](https://github.com/wenkesong-li/MacManager)

Consultez l’espace libre ou lancez un service depuis la barre des menus. Dans la fenêtre principale, comparez les versions installées et triez les anciennes compilations par projet.

![Espace disponible, charge du processeur et mémoire utilisée](assets/locales/fr.jpg)

## Premiers pas

> Ce paquet porte une signature locale et n’a pas été notarié par Apple.

1. Ce guide décrit les sources 3.0.0. Vérifiez la version, l’architecture et les indications de signature avant de glisser **Mac Manager.app** dans **Applications**.
2. Cliquez sur [**M**](assets/menu_bar.png) pour afficher les indicateurs système et les raccourcis favoris. Un double-clic ouvre la fenêtre principale, un clic droit affiche les outils.
3. Réorganisez ou masquez les outils dans la bibliothèque. Dans Paramètres, choisissez un des trois thèmes, configurez les raccourcis et accordez uniquement les autorisations nécessaires.

**Mettre à jour dans l’app** · Si vous avez installé la version 1.38.28 à partir du DMG, choisissez **Paramètres → À propos et mises à jour → Vérifier les mises à jour**. Mac Manager télécharge uniquement les modifications si possible, ou le paquet complet si nécessaire, puis vérifie la signature avant l’installation.

## Personnaliser votre espace

- Dans le panneau M, ouvrez la palette pour choisir le thème et l’apparence claire, sombre ou automatique. L’app suit les langues préférées du Mac. Les réglages proposent 21 langues. Certains détails restent en anglais.
- Cliquez sur le disque pour explorer son contenu ou sur le processeur et la mémoire pour trier les processus. Le nom modifié sur l’accueil apparaît aussi dans le panneau M.
- L’accueil suggère jusqu’à trois outils ouverts au moins trois fois en 14 jours. Un clic droit retire une suggestion. Désactiver les suggestions efface les compteurs locaux et conserve les favoris.

<img src="assets/tray-theme.png" width="340" alt="Personnaliser votre espace">

## Repères dans l’interface

| Rubrique | Actions |
| --- | --- |
| **Nettoyage** | Examinez les caches, les journaux, la corbeille et les résultats de détection de logiciels malveillants. Consultez les processus et les éléments d’ouverture dans Performances. |
| **Apps et confidentialité** | Vérifiez les apps et les extensions avant de les supprimer, recherchez les mises à jour et consultez les autorisations. |
| **Fichiers** | Repérez les doublons et les fichiers volumineux, affichez des dossiers côte à côte, gérez les archives et ajoutez des actions au Finder. |
| **Outils du quotidien** | [Sélectionnez une zone](assets/capture.png) pour annoter, reconnaître du texte, traduire ou enregistrer. [Recadrez ou faites pivoter les images](assets/viewer.png) et recherchez dans le presse-papiers. |
| **Suspension de la veille** | [Réglez une minuterie](assets/awake.png). Pour travailler écran rabattu, branchez le Mac au secteur et autorisez l’utilitaire auxiliaire. |

## Environnement de développement local

Ouvrez **Developer → Environments → Quick scan**. Ajoutez le dossier d’installation si un outil manque. Vérifiez la version et le chemin de l’exécutable avant le démarrage.

![Services détectés avec leur version et leur état](assets/environment.png)

- [Démarrez ou redémarrez](assets/service-start.png) les installations compatibles de MySQL, Redis, Nginx, MinIO et Nacos. Activez l’ouverture de Mac Manager à la connexion avant d’automatiser celle des apps ou des services autonomes.
- Arrêtez le service géré avant de [modifier les ports](assets/service-ports.png). Les options de mot de passe varient selon le service. Après toute modification, vérifiez le démarrage à la connexion.
- Comparez les versions installées de JDK, Node.js et Python aux [versions publiées](assets/versions.png) et installez celles disponibles. Le choix par défaut ne concerne que les nouveaux terminaux.
- Installez des paquets via Homebrew ou déployez des conteneurs MySQL, PostgreSQL et Redis compatibles avec Docker en local.
- Vérifiez la provenance des Skills avant une mise à jour groupée. Dans [AI Cache & Builds](assets/ai-builds.png), examinez les anciens fichiers par projet et version dans le Finder avant de les placer dans la corbeille.

> Quitter Mac Manager arrête les services autonomes lancés directement par l’app. Homebrew gère ses propres services. Arrêtez les compilations et sauvegardez les fichiers importants avant toute suppression définitive.

## Compiler les sources

Sur un Mac avec puce Apple, utilisez Git, Swift 6 et Python 3. Retirez `--app-only` pour créer un DMG. Les mises à jour signées nécessitent une [configuration supplémentaire](docs/IN_APP_UPDATES.md).

```bash
git clone https://github.com/wenkesong-li/MacManager.git
cd MacManager
BUILD_ARCHS="--arch arm64" bash scripts/build-dmg.sh --app-only
open ".build/dmg/Mac Manager.app"
```

<details>
<summary>Vérifiez l'absence de télémétrie vous-même</summary>

Le catalogue des versions et les programmes d’installation peuvent contacter les fournisseurs. Les commandes suivantes examinent le paquet installé.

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

</details>

## Conditions d’utilisation

L’utilisation des nouveaux contenus originaux de Mac Manager 3.0 est réservée à des fins non commerciales. Le code tiers et le code préexistant conservent leurs licences d’origine. [LICENSE](LICENSE) · [Confidentialité et sécurité](SECURITY.md)
