# Mac Manager

<details>
<summary>Svenska · Languages (21)</summary>

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [Русский](README.ru.md) · [Türkçe](README.tr.md) · [فارسی](README.fa.md) · [العربية](README.ar.md) · [हिन्दी](README.hi.md) · [Bahasa Indonesia](README.id.md) · [Nederlands](README.nl.md) · [Polski](README.pl.md) · **Svenska** · [ไทย](README.th.md) · [Tiếng Việt](README.vi.md)

</details>

[Version 3.0.0](https://github.com/wenkesong-li/MacManager/releases/tag/v3.0.0) · [Hämta DMG för Apple-chip](https://github.com/wenkesong-li/MacManager/releases/download/v3.0.0/MacManager-3.0.0.dmg) · macOS 14 eller senare · [Alla versioner](https://github.com/wenkesong-li/MacManager/releases) · [Handbok på kinesiska](docs/USER_GUIDE.zh-CN.md)

Utvecklare [文可颂](https://github.com/wenkesong-li) · [Utvecklarens kodarkiv](https://github.com/wenkesong-li?tab=repositories) · [Projektets kodarkiv](https://github.com/wenkesong-li/MacManager)

Se hur mycket utrymme du har kvar på datorn direkt i menyraden. Från startsidan kan du ta reda på vilka mappar som tar mest plats och vilka appar som använder mest minne. Öppna en bild direkt från Finder för att beskära den eller lägga till en kommentar.

![Startsidan med skivanvändning, processor, minne, nätverk och vanliga verktyg](assets/locales/sv.jpg)

## Installera och komma igång

1. Hämta skivavbilden för en Mac med Apple-chip. Appen är signerad lokalt och har inte notariserats av Apple.
2. Öppna DMG-filen och dra **Mac Manager.app** till mappen **Program**. Mata ut skivavbilden och öppna Mac Manager från mappen **Program**.
3. Klicka på [**M** i menyraden](assets/menu_bar.png) för att se systemstatus och snabbåtgärder. Dubbelklicka för att öppna huvudfönstret eller högerklicka för att visa verktygsmenyn.
4. Tryck på **⌘F** för att söka efter en funktion. I **Alla verktyg** kan du ändra ordning och gömma verktyg du sällan använder. Ge bara de behörigheter du behöver för den aktuella uppgiften.

Om du har 1.38.28 väljer du **Inställningar → Om och uppdateringar → Leta efter uppdateringar**. Appen väljer ett signerat uppdateringspaket som passar din version. Om du redan har en tidigare utgåva med versionsnumret 3.0.0 behöver du ersätta appen med den från den nya skivavbilden.

## Utforska startsidan

| Klicka på | Vad som öppnas |
| --- | --- |
| Skivgrafiken eller utrymmessiffrorna | **Skivanvändning** visar hur utrymmet fördelas mellan mappar. När animeringar är på kan du även dra över bilden för att samla tre stjärnor. |
| **CPU** eller **Minne** | Processer ordnade efter processor- eller minnesanvändning. Klicka på diagramknappen för att se hur värdena har förändrats. |
| **Nätverk** eller batteriet | Sparade Wi-Fi-nätverk respektive inställningarna för att hålla datorn vaken. |
| Pennan bredvid **Min Mac** | Ett fält där du kan ändra visningsnamnet på startsidan och i M-panelen. Datorns namn ändras inte. |

[Dina fästa verktyg](assets/home-tools.png) visas först. Därefter kan du få upp till tre förslag på andra verktyg som du öppnat minst tre gånger de senaste 14 dagarna. Högerklicka och välj **Ta bort och föreslå inte igen** för att dölja ett förslag permanent. Stäng av **Automatiska förslag** och klicka på **Klar** för att radera den lokala användningsstatistiken. Dina val av fästa och dolda verktyg finns kvar.

## Välj språk och utseende

Mac Manager följer ordningen i listan över föredragna språk i macOS. Välj ett av 21 språk under **Inställningar → Gränssnitt → Gränssnittsspråk** eller välj **System** för att följa datorns inställning igen. De nya översättningarna, däribland svenska, omfattar främst huvudfönstret och vanliga åtgärder. Vissa texter visas på engelska.

Klicka på [paletten i M-panelen](assets/tray-theme.png) för att välja **Polarnatt**, **Glaciär** eller **Gryning**. Välj ljust eller mörkt utseende eller låt macOS styra. Med solen eller månen bredvid paletten växlar du direkt mellan ljust och mörkt.

## Arbeta med bilder och filer

- [Markera ett område på skärmen](assets/capture.png) för att göra anteckningar, läsa av text, översätta eller spela in. Översättning kräver macOS 15 eller senare och tillhörande språkpaket.
- Bläddra mellan bilder med piltangenterna. Tryck på **⌘E** för att [redigera i samma fönster](assets/viewer-edit.png). Spara en kopia för att behålla originalet.
- [Visa mappar sida vid sida](assets/finder.png), packa upp arkiv eller sök i urklippshistoriken för den aktuella sessionen. Kontrollera innehållet innan du tömmer papperskorgen.

## Lokal utveckling

Välj **Utveckling → Miljöer och driftsättning → Snabbskanning**. Lägg till installationsmappen om något saknas. Kontrollera versionen och sökvägen till programfilen innan du startar en tjänst.

![Lokala tjänster med version, installationssökväg och status](assets/environment.png)

- [Jämför versioner](assets/versions.png) av JDK, Node.js och Python med utgivna versioner. En ändring av standardversionen gäller för nya terminalsessioner.
- Hantera kompatibla installationer av MySQL, Redis, Nginx, MinIO och Nacos i [tjänstepanelen](assets/environment-panel.png). Med en lokal Docker-motor kan du också köra MySQL, PostgreSQL och Redis i containrar.
- Stoppa den hanterade instansen innan du [byter portar](assets/service-ports.png). Kontrollera sedan anslutningsinställningarna och om tjänsten ska starta vid inloggning.
- Kontrollera källan för varje Skill före en massuppdatering. Granska [AI-cache och äldre byggen](assets/ai-builds.png) per projekt i Finder innan du flyttar något till papperskorgen.

När du avslutar Mac Manager stoppas fristående tjänster som appen själv har startat. Homebrew hanterar sina egna tjänster. Den tillfälliga urklippshistoriken rensas när du avslutar appen.

## Dokumentation och användningsvillkor

[Bygg med Swift 6](README.en.md#build-from-source) · [Signerade uppdateringar](docs/IN_APP_UPDATES.md) · [Säkerhet](SECURITY.md)

Nytt originalmaterial i Mac Manager 3.0 får endast användas för icke-kommersiella ändamål. För befintlig kod och material från tredje part gäller respektive ursprunglig licens. Se [licens och upphovsrätt](LICENSE).
