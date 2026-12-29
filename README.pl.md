# Mac Manager

<details>
<summary>Polski · Languages (21)</summary>

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [Русский](README.ru.md) · [Türkçe](README.tr.md) · [فارسی](README.fa.md) · [العربية](README.ar.md) · [हिन्दी](README.hi.md) · [Bahasa Indonesia](README.id.md) · [Nederlands](README.nl.md) · **Polski** · [Svenska](README.sv.md) · [ไทย](README.th.md) · [Tiếng Việt](README.vi.md)

</details>

[Wersja 3.0.0](https://github.com/wenkesong-li/MacManager/releases/tag/v3.0.0) · [Pobierz obraz DMG dla Maca z układem Apple](https://github.com/wenkesong-li/MacManager/releases/download/v3.0.0/MacManager-3.0.0.dmg) · macOS 14 lub nowszy · [Wszystkie wydania](https://github.com/wenkesong-li/MacManager/releases) · [Podręcznik po chińsku](docs/USER_GUIDE.zh-CN.md)

Autor [文可颂](https://github.com/wenkesong-li) · [Repozytoria autora](https://github.com/wenkesong-li?tab=repositories) · [Repozytorium projektu](https://github.com/wenkesong-li/MacManager)

Sprawdź na pasku menu, ile wolnego miejsca zostało na dysku. Na stronie głównej zobaczysz, które foldery zajmują najwięcej miejsca i które aplikacje zużywają najwięcej pamięci. Zdjęcie do edycji możesz otworzyć bezpośrednio z Findera.

![Strona główna z użyciem dysku, procesora, pamięci i sieci oraz listą często używanych narzędzi](assets/locales/pl.jpg)

## Instalacja i pierwsze uruchomienie

1. Pobierz obraz dysku dla Maca z układem Apple. Aplikację podpisano lokalnie. Nie przeszła notaryzacji Apple.
2. Otwórz plik DMG i przeciągnij **Mac Manager.app** do folderu **Aplikacje**. Wysuń obraz dysku i uruchom Mac Manager z folderu **Aplikacje**.
3. Kliknij [**M** na pasku menu](assets/menu_bar.png), aby sprawdzić stan systemu i skorzystać z szybkich czynności. Kliknij dwukrotnie, aby otworzyć okno główne, lub kliknij prawym przyciskiem, aby wyświetlić menu narzędzi.
4. Naciśnij **⌘F**, aby wyszukać funkcję. W **Katalogu narzędzi** możesz zmienić ich kolejność i ukryć te, których rzadko używasz. Przyznawaj tylko uprawnienia potrzebne do danej czynności.

Jeśli korzystasz z wersji 1.38.28, wybierz **Ustawienia → Informacje i uaktualnienia → Sprawdź uaktualnienia**. Aplikacja dobierze odpowiedni podpisany pakiet uaktualnienia. Jeśli masz już wcześniejszą kompilację oznaczoną numerem 3.0.0, zastąp ją aplikacją z nowego obrazu DMG.

## Co można otworzyć ze strony głównej

| Kliknij | Co zobaczysz |
| --- | --- |
| Grafikę dysku lub informację o pojemności | Widok **Użycie dysku** z podziałem na foldery. Po włączeniu animacji możesz też przeciągnąć wskaźnik po grafice i zebrać trzy gwiazdki. |
| **CPU** lub **Pamięć** | Listę procesów posortowaną według użycia procesora lub pamięci. Kliknij przycisk wykresu, aby zobaczyć ostatnie zmiany. |
| **Sieć** lub ikonę baterii | Odpowiednio listę zachowanych sieci Wi-Fi lub ustawienia blokowania usypiania Maca. |
| Ołówek obok napisu **Mój Mac** | Pole do zmiany nazwy widocznej na stronie głównej i w panelu M. Nazwa komputera pozostanie bez zmian. |

[Przypięte narzędzia](assets/home-tools.png) są zawsze na początku listy. Dalej mogą pojawić się maksymalnie trzy sugestie innych narzędzi otwartych co najmniej trzy razy w ciągu ostatnich 14 dni. Kliknij narzędzie prawym przyciskiem i wybierz **Usuń i nie sugeruj ponownie**, aby trwale ukryć sugestię. Wyłącz **Automatyczne sugestie** i kliknij **Gotowe**, aby usunąć lokalne statystyki użycia. Przypięte i ukryte narzędzia zachowają swoje ustawienia.

## Język i wygląd

Mac Manager uwzględnia kolejność preferowanych języków w macOS. W sekcji **Ustawienia → Interfejs → Język interfejsu** możesz wybrać jeden z 21 języków lub wrócić do opcji **Systemowe**. Nowe tłumaczenia, w tym polskie, obejmują głównie okno główne i najczęściej używane czynności. Część tekstów jest nadal wyświetlana po angielsku.

Kliknij [paletę w panelu M](assets/tray-theme.png), aby wybrać motyw **Noc polarna**, **Lodowiec** lub **Świt**. Możesz włączyć jasny lub ciemny wygląd albo korzystać z ustawień systemowych. Ikona słońca lub księżyca obok palety pozwala szybko przełączać tryby.

## Obrazy i pliki

- [Zaznacz obszar ekranu](assets/capture.png), aby dodać adnotację, rozpoznać tekst, przetłumaczyć go lub rozpocząć nagrywanie. Tłumaczenie wymaga systemu macOS 15 lub nowszego i odpowiednich pakietów językowych.
- Przeglądaj zdjęcia za pomocą klawiszy strzałek. Naciśnij **⌘E**, aby [edytować obraz w tym samym oknie](assets/viewer-edit.png). Zachowaj kopię, aby pozostawić oryginał bez zmian.
- [Przeglądaj foldery obok siebie](assets/finder.png), rozpakowuj archiwa lub przeszukuj historię schowka z bieżącej sesji. Sprawdź zawartość Kosza przed jego opróżnieniem.

## Lokalne środowiska programistyczne

Wybierz **Programowanie → Środowiska i wdrożenia → Szybkie skanowanie**. Jeśli brakuje któregoś programu, dodaj folder instalacyjny. Przed uruchomieniem usługi sprawdź wersję oraz ścieżkę do pliku wykonywalnego.

![Usługi lokalne z wersją, ścieżką instalacji i stanem](assets/environment.png)

- [Porównaj zainstalowane wersje](assets/versions.png) JDK, Node.js i Pythona z dostępnymi wydaniami. Zmiana wersji domyślnej dotyczy nowych sesji terminala.
- W [panelu usług](assets/environment-panel.png) możesz zarządzać obsługiwanymi instalacjami MySQL, Redis, Nginx, MinIO i Nacos. Lokalny silnik Docker pozwala również uruchomić MySQL, PostgreSQL i Redis w kontenerach.
- Przed [zmianą portów](assets/service-ports.png) zatrzymaj zarządzaną instancję. Po zmianach sprawdź ustawienia połączenia i uruchamiania usługi po zalogowaniu.
- Przed zbiorczym uaktualnieniem sprawdź źródło każdego modułu Skill. Przejrzyj [pamięć podręczną AI i starsze kompilacje](assets/ai-builds.png) według projektów. Zanim przeniesiesz pliki do Kosza, sprawdź je w Finderze.

Zakończenie pracy Mac Manager zatrzymuje samodzielne usługi uruchomione bezpośrednio przez tę aplikację i czyści tymczasową historię schowka. Homebrew zarządza własnymi usługami niezależnie.

## Dokumentacja i warunki korzystania

[Kompilacja przy użyciu Swift 6](README.en.md#build-from-source) · [Podpisane uaktualnienia](docs/IN_APP_UPDATES.md) · [Bezpieczeństwo](SECURITY.md)

Nowe autorskie materiały wprowadzone w Mac Manager 3.0 są przeznaczone wyłącznie do użytku niekomercyjnego. Dotychczasowy kod i materiały innych autorów zachowują swoje pierwotne licencje. Szczegóły zawiera [plik licencji](LICENSE).
