# Mac Manager

<details>
<summary>Nederlands · Languages (21)</summary>

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [Русский](README.ru.md) · [Türkçe](README.tr.md) · [فارسی](README.fa.md) · [العربية](README.ar.md) · [हिन्दी](README.hi.md) · [Bahasa Indonesia](README.id.md) · **Nederlands** · [Polski](README.pl.md) · [Svenska](README.sv.md) · [ไทย](README.th.md) · [Tiếng Việt](README.vi.md)

</details>

[Versie 3.0.0](https://github.com/wenkesong-li/MacManager/releases/tag/v3.0.0) · [Download de DMG voor Apple silicon](https://github.com/wenkesong-li/MacManager/releases/download/v3.0.0/MacManager-3.0.0.dmg) · macOS 14 of nieuwer · [Alle versies](https://github.com/wenkesong-li/MacManager/releases) · [Handleiding in het Chinees](docs/USER_GUIDE.zh-CN.md)

Auteur [文可颂](https://github.com/wenkesong-li) · [Repository’s van de auteur](https://github.com/wenkesong-li?tab=repositories) · [Projectrepository](https://github.com/wenkesong-li/MacManager)

Bekijk vanuit de menubalk hoeveel ruimte er nog vrij is op je Mac. Klik door naar de grootste mappen, zoek uit welke apps veel geheugen gebruiken of start een lokale database. Voor het bewerken van een afbeelding kun je rechtstreeks vanuit de Finder aan de slag.

![Startpagina met schijfgebruik, CPU, geheugen, netwerk en veelgebruikte tools](assets/locales/nl.jpg)

## Installeren en starten

1. Download het schijfkopiebestand voor een Mac met Apple silicon. De app is lokaal ondertekend en niet door Apple genotariseerd.
2. Open de DMG en sleep **Mac Manager.app** naar **Apps**. Werp de schijfkopie uit in de Finder en start Mac Manager vanuit **Apps**.
3. Klik op [**M** in de menubalk](assets/menu_bar.png) voor de systeemstatus en snelle taken. Dubbelklik om het hoofdvenster te openen. Klik met de rechtermuisknop voor het menu met tools.
4. Druk op **⌘F** om een functie te zoeken. In **Alle tools** kun je de volgorde aanpassen en onderdelen verbergen. Geef een functie pas toegang tot je Mac als je die functie gebruikt.

Heb je versie 1.38.28? Kies **Instellingen → Info en updates → Zoek naar updates**. De app kiest het passende ondertekende updatepakket. Heb je al een eerdere build van 3.0.0, vervang de app dan met de volledige DMG.

## Van de startpagina naar de juiste functie

| Klik op | Wat je te zien krijgt |
| --- | --- |
| De schijfafbeelding of de opslagcapaciteit | **Schijfgebruik** laat zien welke mappen veel ruimte innemen. Sleep over de afbeelding om drie sterren te verzamelen als animaties aanstaan. |
| **CPU** of **Geheugen** | Een lijst met processen, gesorteerd op het gekozen verbruik. Met de grafiekknop bekijk je het recente verloop. |
| **Netwerk** of de batterij | Je bewaarde wifinetwerken of de instellingen om je Mac wakker te houden. |
| Het potlood naast **Mijn Mac** | Een naam die je op de startpagina en in het M-paneel ziet. De computernaam blijft gelijk. |

Je [vastgezette tools](assets/home-tools.png) staan vooraan. Als je een andere tool minstens drie keer in veertien dagen opent, kan Mac Manager die erachter zetten. Je ziet maximaal drie suggesties. Klik met de rechtermuisknop en kies **Verwijder en stel niet meer voor** om een suggestie blijvend te verbergen. Zet **Automatische suggesties** uit en klik op **Gereed** om de lokale gebruikstellers te wissen. Je vastgezette en verborgen tools blijven bewaard.

## Taal en weergave

Mac Manager volgt de volgorde van je voorkeurstalen in macOS. Onder **Instellingen → Interface → Interfacetaal** kun je zelf een van 21 talen kiezen of teruggaan naar **Systeem**. De nieuwe vertalingen, waaronder Nederlands, dekken vooral het hoofdvenster en veelgebruikte taken. Sommige teksten verschijnen nog in het Engels.

Klik op het [palet in het M-paneel](assets/tray-theme.png) voor **Poolnacht**, **Gletsjer** of **Dageraad**. Kies een lichte of donkere weergave of volg het systeem. Met de zon of maan naast het palet wissel je direct tussen licht en donker.

## Dagelijks gebruik

- [Selecteer een deel van het scherm](assets/capture.png) om iets te markeren, tekst te herkennen, te vertalen of een opname te maken. Vertalen vereist macOS 15 of nieuwer en de bijbehorende taalpakketten.
- Open een foto, blader met de pijltoetsen en druk op **⌘E** om [in hetzelfde venster te bewerken](assets/viewer-edit.png). Bewaar een kopie om het origineel te behouden.
- [Bekijk mappen naast elkaar](assets/finder.png), open een archief of zoek in de klembordgeschiedenis van deze sessie. Controleer de geselecteerde bestanden voordat je de prullenmand leegt.

## Lokale ontwikkeling

Kies **Ontwikkeling → Omgevingen en implementatie → Snelle scan**. Voeg zo nodig de installatiemap toe. Controleer de gevonden versie en het pad naar het uitvoerbare bestand voordat je een dienst start.

![Lokale diensten met versie, installatiepad en status](assets/environment.png)

- [Vergelijk versies](assets/versions.png) van de JDK, Node.js en Python met de beschikbare uitgaven. Wijzigingen van de standaardversie gelden voor nieuwe terminalsessies.
- Beheer ondersteunde installaties van MySQL, Redis, Nginx, MinIO en Nacos vanuit het [dienstenpaneel](assets/environment-panel.png). Met een lokale Docker-engine kun je ook containers voor MySQL, PostgreSQL en Redis opzetten.
- Stop de beheerde instantie voordat je [poorten wijzigt](assets/service-ports.png). Controleer daarna de verbindingsinstellingen en de optie om de dienst bij het inloggen te starten.
- Controleer de bron van elke Skill voordat je meerdere updates uitvoert. Bekijk [AI-caches en oude builds](assets/ai-builds.png) per project in de Finder voordat je ze naar de prullenmand verplaatst.

Als je Mac Manager afsluit, stoppen de zelfstandige diensten die de app zelf heeft gestart. Homebrew beheert zijn eigen diensten. De tijdelijke klembordgeschiedenis wordt bij het afsluiten gewist.

## Documentatie en gebruiksvoorwaarden

[Zelf bouwen met Swift 6](README.en.md#build-from-source) · [Ondertekende updates](docs/IN_APP_UPDATES.md) · [Beveiliging](SECURITY.md)

Nieuw oorspronkelijk materiaal uit Mac Manager 3.0 mag alleen voor niet-commerciële doeleinden worden gebruikt. Voor bestaande code en onderdelen van derden blijven de oorspronkelijke licenties gelden. Zie de [licentie en vermeldingen](LICENSE).
