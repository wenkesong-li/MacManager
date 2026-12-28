<p align="center"><img src="assets/app_icon.png" width="96" alt="Mac Manager"></p>
<h1 align="center">Mac Manager</h1>

[简体中文](README.md) · [English](README.en.md) · [İndir](https://github.com/wenkesong-li/MacManager/releases/latest) · [Lisans](LICENSE)

Mac Manager ile menü çubuğundan sistem kaynaklarını izleyebilirsiniz. Ana pencerede diskte yer açabilir, ekran görüntüsü alabilir ve yerel geliştirme servislerini başlatabilirsiniz.

![Mac Manager ana ekranında sistem kullanımı ve sık kullanılan araçlar](assets/demo.png)

*Görsellerde Çince arayüz ve örnek veriler kullanılmıştır.*

## Kurulum

1. DMG dosyasını [GitHub sürümleri sayfasından](https://github.com/wenkesong-li/MacManager/releases/latest) indirin. Yayımlanan 1.38.22 sürümü için Apple çipli bir Mac ve macOS 14 veya üzeri gerekir.
2. Disk görüntüsünü açıp **Mac Manager** uygulamasını **Uygulamalar** klasörüne sürükleyin. Uygulama yerel olarak imzalanmıştır ve Apple’ın noter onayından geçmemiştir. macOS ilk açılışta uyarı gösterebilir.
3. Kullandığınız özelliklerin gerektirdiği izinleri verin. Örneğin video kaydı için ekran kaydı izni gerekir.

## Menü çubuğundaki M simgesi

- **Tek tıklamayla** işlemci ve bellek kullanımını, boş disk alanını ve Çöp Sepeti’nin boyutunu görebilirsiniz. Düzenleme modunda hızlı işlemleri seçip sürükleyerek sıralayabilirsiniz.
- **Çift tıklamayla** ana pencereyi açabilirsiniz.
- **Sağ tıklamayla** araç listesine ulaşabilirsiniz.

Önce ekranın bir bölümünü seçin. Varsayılan seçenek ekran görüntüsüdür. Video çekmek için ekran kaydına geçip geri sayımın bitmesini bekleyin. Kaydettiğiniz dosyaları [ekran görüntüleri ve kayıtlar bölümünde](assets/capture.png) görüntüleyebilir veya silebilirsiniz.

## Yerel servisler

Geliştirici araçlarından ortam yönetimini açın ve hızlı taramayı başlatın. Aynı servisin birden fazla kurulumu varsa başlatmadan önce sürümü, dosya yolunu ve çalışma durumunu kontrol edin.

![Ortam yönetiminde bulunan servisler, sürümleri ve durumları](assets/environment.png)

**1.38.23 kaynak kodunda** MySQL, Redis ve Nginx desteğine ek olarak MinIO ve Nacos 3.3.1’i doğrudan başlatma özelliği bulunur. Yayımlanan 1.38.22 DMG dosyasında bu iki servisi doğrudan başlatma özelliği henüz yoktur.

- Mac Manager uygun kurulumları `~/Developer/Tools` ve `~/Documents/development tools` altında arar. MinIO, `minio/config/minio.env` dosyasını kullanır. Nacos için Oracle JDK 17 ve `nacos/conf/application.properties` gerekir.
- Oturum açtığınızda servislerin çalışması için önce Mac Manager’ın otomatik başlatılmasını etkinleştirin. Ardından istediğiniz servisin otomatik başlatma seçeneğini açın. Bir servis başlamıyorsa bağlantı noktasını başka bir işlemin kullanıp kullanmadığını kontrol edin.
- Doğrudan başlattığınız servisleri durdurabilir veya yeniden başlatabilirsiniz. Mac Manager’dan çıktığınızda bu servisler durur. Başka bir araçla başlattığınız servisleri o araçla yönetin.

[Yapay zekâ önbelleği ve derlemeler](assets/ai-builds.png) bölümünde eski kurulum paketlerini inceleyip Çöp Sepeti’ne taşıyabilirsiniz. Her grubun en yeni sürümü korunur. Çöp Sepeti’ni boşaltmadan önce içeriğini kontrol edin. Skill yönetiminde tüm yüklü beceriler için güncellemeleri denetleyebilir ve seçtiklerinizi tek seferde güncelleyebilirsiniz.

## Kaynak koddan derleme

Apple çipli bir Mac’te 1.38.23 sürümünü derlemek için Swift 6 araç zinciri, Python 3 ve Git gerekir. Aşağıdaki komutlar uygulamayı doğrudan proje klasöründen başlatır. Yüklü sürüm değişmez.

```bash
git clone https://github.com/wenkesong-li/MacManager.git
cd MacManager
BUILD_ARCHS="--arch arm64" bash scripts/build-dmg.sh --app-only
open ".build/dmg/Mac Manager.app"
```

## Telemetri olmadığını kendiniz doğrulayın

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

[Gizlilik ve güvenlik](SECURITY.md) · [BSD-3-Clause](LICENSE)
