# Mac Manager

<details>
<summary>Türkçe · Languages (21)</summary>

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [Русский](README.ru.md) · **Türkçe** · [فارسی](README.fa.md) · [العربية](README.ar.md) · [हिन्दी](README.hi.md) · [Bahasa Indonesia](README.id.md) · [Nederlands](README.nl.md) · [Polski](README.pl.md) · [Svenska](README.sv.md) · [ไทย](README.th.md) · [Tiếng Việt](README.vi.md)

</details>

[3.0.0](https://github.com/wenkesong-li/MacManager/releases/tag/v3.0.0) · [DMG · Apple Silicon](https://github.com/wenkesong-li/MacManager/releases/download/v3.0.0/MacManager-3.0.0.dmg) · macOS 14+ · Swift 6 · [Sürümler](https://github.com/wenkesong-li/MacManager/releases) · [Çince kılavuz](docs/USER_GUIDE.zh-CN.md)

Geliştirici [文可颂](https://github.com/wenkesong-li) · [Geliştiricinin depoları](https://github.com/wenkesong-li?tab=repositories) · [Proje deposu](https://github.com/wenkesong-li/MacManager)

Menü çubuğundan boş alanı kontrol edin veya yerel bir servis başlatın. Ana pencerede yüklü sürümleri karşılaştırabilir ve eski derlemeleri projeye göre düzenleyebilirsiniz.

![Boş alan, CPU ve bellek kullanımı](assets/locales/tr.jpg)

## İlk çalıştırma

> Paket yerel olarak imzalanmıştır. Apple noter onayı yoktur.

1. Bu kılavuz 3.0.0 kaynak kodunu anlatır. Sürümü, işlemci mimarisini ve imza notlarını kontrol edip **Mac Manager.app** dosyasını **Uygulamalar** klasörüne sürükleyin.
2. [**M**](assets/menu_bar.png) simgesine tıklayınca sistem durumu ve sabitlenen kısayollar, çift tıklayınca ana pencere, sağ tıklayınca araç menüsü açılır.
3. Araçları kitaplıkta sıralayın veya gizleyin. Ayarlar’dan üç tema arasından seçim yapın, kısayolları düzenleyin ve yalnızca gereken izinleri verin.

**Uygulama içinden güncelleme** · 1.38.28 sürümünü DMG dosyasından yüklediyseniz **Ayarlar → Hakkında ve güncellemeler → Güncellemeleri Kontrol Et** yolunu izleyin. Mac Manager mümkünse yalnızca değişiklikleri, gerekirse paketin tamamını indirir ve yüklemeden önce imzayı doğrular.

## Çalışma alanınızı kişiselleştirin

- M panelindeki paletten temayı ve açık, koyu veya sistem görünümünü seçin. Uygulama Mac’in dil sırasını izler. Ayarlarda 21 dil arasından seçim yapabilirsiniz. Bazı ayrıntılar İngilizce kalır.
- Depolamayı incelemek için diske, işlemleri kullanıma göre sıralamak için CPU veya belleğe tıklayın. Ana sayfada değiştirdiğiniz ad M paneline de yansır.
- Ana sayfa, 14 gün içinde en az üç kez açtığınız en fazla üç aracı önerir. Bir öneriyi sağ tıklayarak kaldırın. Önerileri kapatmak yerel sayaçları siler ve sabitlenmiş araçları korur.

<img src="assets/tray-theme.png" width="340" alt="Çalışma alanınızı kişiselleştirin">

## Araçları bulma

| Bölüm | İşlemler |
| --- | --- |
| **Temizlik** | Önbellekleri, günlükleri, Çöp Sepeti’ni ve zararlı yazılım taramasını inceleyin. Performans bölümünden işlemleri ve giriş öğelerini kontrol edin. |
| **Uygulamalar ve gizlilik** | Kaldırmadan önce uygulama ve uzantıları inceleyin, güncelleme arayın ve izinleri gözden geçirin. |
| **Dosyalar** | Yinelenen ve büyük dosyaları bulun, klasörleri yan yana açın, arşivleri yönetin ve Finder’a eylemler ekleyin. |
| **Günlük araçlar** | [Alan seçerek](assets/capture.png) işaretleme, metin tanıma, çeviri veya kayıt yapın. [Görüntüleri kırpın ve döndürün](assets/viewer.png), pano geçmişinde arama yapın. |
| **Uyanık tutma** | [Zamanlayıcı ayarlayın](assets/awake.png). Kapak kapalıyken çalışmak için güç adaptörünü bağlayın ve yardımcı araca izin verin. |

## Yerel geliştirme ortamı

**Developer → Environments → Quick scan** yolunu izleyin. Eksik araçlar için kurulum klasörünü ekleyin. Başlatmadan önce sürümü ve çalıştırılabilir dosyanın yolunu kontrol edin.

![Algılanan servislerin sürümleri ve durumları](assets/environment.png)

- Uyumlu MySQL, Redis, Nginx, MinIO ve Nacos kurulumlarını [başlatın veya yeniden başlatın](assets/service-start.png). Uygulamaların ve bağımsız servislerin oturum açıldığında başlaması için önce Mac Manager’ın otomatik açılmasını etkinleştirin.
- [Bağlantı noktalarını değiştirmeden](assets/service-ports.png) önce yönetilen servisi durdurun. Parola seçenekleri servise göre değişir. Ayarları değiştirdikten sonra otomatik başlatmayı kontrol edin.
- Yüklü JDK, Node.js ve Python sürümlerini [yayımlanmış sürümlerle](assets/versions.png) karşılaştırıp desteklenenleri kurun. Varsayılan sürüm değişikliği yalnızca yeni terminallerde geçerlidir.
- Homebrew ile paket kurun veya yerel Docker üzerinden desteklenen MySQL, PostgreSQL ve Redis kapsayıcılarını dağıtın.
- Toplu güncellemeden önce Skill kaynaklarını doğrulayın. [AI Cache & Builds](assets/ai-builds.png) bölümünde eski derlemeleri Çöp Sepeti’ne taşımadan önce proje ve sürüme göre Finder’da inceleyin.

> Mac Manager kapandığında doğrudan başlattığı bağımsız servisler durur. Homebrew kendi servislerini yönetir. Kalıcı silme öncesinde derlemeleri durdurun ve önemli dosyaları yedekleyin.

## Kaynak koddan derleme

Apple çipli Mac için Git, Swift 6 ve Python 3 gerekir. DMG oluşturmak için `--app-only` seçeneğini kaldırın. İmzalı güncellemeler [ek yapılandırma](docs/IN_APP_UPDATES.md) gerektirir.

```bash
git clone https://github.com/wenkesong-li/MacManager.git
cd MacManager
BUILD_ARCHS="--arch arm64" bash scripts/build-dmg.sh --app-only
open ".build/dmg/Mac Manager.app"
```

<details>
<summary>Telemetri olmadığını kendiniz doğrulayın</summary>

Sürüm sorguları ve paket kurulumları sağlayıcıların sunucularına bağlanabilir. Aşağıdaki komutlar kurulu uygulama paketini denetler.

Güncelleme denetimleri, beceri indirme işlemleri ve isteğe bağlı MalwareBazaar veritabanı güncellemeleri ağ bağlantısı kullanabilir. İmzalı bir dosya veritabanındaki bir kayıtla eşleşirse macOS, Apple’ın OCSP servisi üzerinden dosyanın imzalama sertifikasının iptal edilip edilmediğini kontrol edebilir. MinIO ve Nacos’un kullanıma hazır olup olmadığı yerel olarak denetlenir.

Mac Manager açıkken Terminal’de aşağıdaki komutu çalıştırın. Komut, uygulama paketindeki işlemlerin o anda açık olan ağ bağlantılarını gösterir. Daha önce kapanmış bağlantılar listelenmez.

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

Yüklü uygulamanın ağ işlevlerini ve kodda yer alan adresleri incelemek için depo kök dizininde aşağıdaki komutu çalıştırın. Denetim `Sparkle.framework`, `Autoupdate`, `Updater.app`, `Downloader.xpc`, `Installer.xpc` bileşenlerini de kapsar.

```bash
bash scripts/check-network-surface.sh "/Applications/Mac Manager.app"
```

</details>

## Kullanım koşulları

Mac Manager 3.0 ile yeni sunulan özgün içerikler yalnızca ticari olmayan amaçlarla kullanılabilir. Üçüncü taraf kodu ve önceden var olan kod, özgün lisanslarını korur. [LICENSE](LICENSE) · [Gizlilik ve güvenlik](SECURITY.md)
