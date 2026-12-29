# Mac Manager

<details>
<summary>Bahasa Indonesia · Languages (21)</summary>

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [Русский](README.ru.md) · [Türkçe](README.tr.md) · [فارسی](README.fa.md) · [العربية](README.ar.md) · [हिन्दी](README.hi.md) · **Bahasa Indonesia** · [Nederlands](README.nl.md) · [Polski](README.pl.md) · [Svenska](README.sv.md) · [ไทย](README.th.md) · [Tiếng Việt](README.vi.md)

</details>

[Versi 3.0.0](https://github.com/wenkesong-li/MacManager/releases/tag/v3.0.0) · [Unduh DMG untuk Apple Silicon](https://github.com/wenkesong-li/MacManager/releases/download/v3.0.0/MacManager-3.0.0.dmg) · macOS 14 atau lebih baru · [Semua rilis](https://github.com/wenkesong-li/MacManager/releases) · [Panduan dalam bahasa Mandarin](docs/USER_GUIDE.zh-CN.md)

Pengembang [文可颂](https://github.com/wenkesong-li) · [Repositori pengembang](https://github.com/wenkesong-li?tab=repositories) · [Repositori proyek](https://github.com/wenkesong-li/MacManager)

Periksa sisa ruang disk dari bar menu, cari proses yang memakai banyak memori, atau buka gambar dari Finder untuk menambahkan anotasi. Di ruang pengembang, Anda dapat beralih versi JDK, menjalankan basis data, dan meninjau hasil build lama per proyek.

![Beranda menampilkan penggunaan disk, CPU, memori, jaringan, dan alat yang sering dipakai](assets/locales/id.jpg)

## Menginstal dan membuka app

Penginstal ditandatangani secara lokal dan belum dinotarisasi oleh Apple. Periksa sumber unduhan dan nilai SHA-256 di halaman rilis sebelum menginstal.

1. Buka DMG, seret **Mac Manager.app** ke folder **Aplikasi**, keluarkan image disk, lalu buka app dari folder tersebut.
2. Klik **M** di bar menu untuk memeriksa status Mac. Klik dua kali untuk membuka jendela utama atau klik kanan untuk membuka daftar alat. Tekan **⌘F** untuk mencari alat.
3. Secara default, app mengikuti urutan bahasa pilihan di macOS. Buka **Pengaturan → Antarmuka → Bahasa antarmuka** untuk memilih salah satu dari 21 bahasa atau kembali ke **Ikuti sistem**. Bahasa yang baru ditambahkan mencakup antarmuka utama. Teks yang belum diterjemahkan akan tampil dalam bahasa Inggris.

**Perbarui dari app** · Jika Anda menginstal versi 1.38.28 dari DMG, buka **Pengaturan → Tentang dan pembaruan → Periksa pembaruan**. Mac Manager hanya mengunduh perubahan jika tersedia atau paket lengkap jika diperlukan. Tanda tangan digital diperiksa sebelum penginstalan.

## Membuka alat dari Beranda

| Klik | Hasil |
| --- | --- |
| Gambar, nama, atau kapasitas disk | Lihat penggunaan ruang. Anda juga dapat menyeret penunjuk melewati tiga bintang, lalu melepaskannya agar gambar kembali ke posisi awal. |
| CPU atau memori | Lihat proses yang diurutkan menurut metrik pilihan Anda. Klik ikon grafik untuk melihat tren selama satu menit terakhir. |
| Jaringan atau baterai | Buka daftar Wi-Fi tersimpan atau [atur durasi agar Mac tetap terjaga](assets/awake.png). |

Klik ikon pensil di samping **Mac Saya** untuk mengubah nama yang muncul di Beranda dan panel M. Nama komputer di macOS tetap sama.

[Alat yang sering dipakai](assets/home-tools.png) menampilkan item yang Anda sematkan terlebih dahulu, diikuti hingga 3 saran alat yang dibuka setidaknya 3 kali dalam 14 hari terakhir. Klik kanan lalu pilih **Hapus dari daftar dan jangan sarankan lagi** untuk menyembunyikan item. Untuk menghapus statistik lokal, buka **Semua alat**, matikan **Saran otomatis**, lalu klik **Selesai**.

| Panel M | Tema dan tampilan |
| --- | --- |
| <img src="assets/menu_bar.png" width="310" alt="Metrik sistem dan pintasan di panel M"> | <img src="assets/tray-theme.png" width="310" alt="Pilihan tema serta mode terang dan gelap"> |

Klik ikon palet untuk memilih **Gletser**, **Malam kutub**, atau **Fajar**. Pilih **Ikuti sistem** untuk menyelaraskan tampilan dengan macOS. Anda juga dapat mengklik ikon matahari atau bulan untuk langsung beralih antara mode terang dan gelap.

## Mengolah gambar dan file

- [Seret untuk memilih area layar](assets/capture.png) yang ingin dijepret atau direkam. Saat melihat gambar, tekan **⌘E** untuk [memotong, memutar, atau menambahkan panah](assets/viewer-edit.png), lalu simpan salinan.
- Ekstrak teks langsung dari jendela pratinjau. [Terjemahan teks](assets/viewer-translate.png) memerlukan macOS 15 atau lebih baru dan paket bahasa yang sesuai.
- [Buka folder berdampingan](assets/finder.png) untuk membandingkan file. Periksa duplikat sebelum menghapusnya. Mengosongkan Tong Sampah akan menghapus isinya secara permanen.

## Mengelola lingkungan pengembangan

Buka **Ruang pengembang → Lingkungan dan penerapan → Pindai cepat**. Tambahkan folder instalasi jika ada alat yang belum terdeteksi. Periksa versi dan jalur file yang akan dijalankan sebelum memulai layanan.

![Layanan lokal beserta versi, jalur, dan statusnya](assets/environment.png)

- [Bandingkan versi](assets/versions.png) JDK, Node.js, dan Python yang terinstal dengan rilis resmi. Instal versi yang didukung melalui Homebrew atau mise. Buka jendela Terminal baru untuk memakai versi default yang baru dipilih.
- [Mulai atau mulai ulang](assets/service-start.png) instalasi MySQL, Redis, Nginx, MinIO, dan Nacos yang kompatibel. Hentikan layanan yang dikelola app sebelum [mengganti port](assets/service-ports.png). Setelah itu, periksa kembali koneksi dan pengaturan mulai saat masuk.
- Jika Docker sudah tersedia di Mac, Anda dapat menjalankan MySQL, PostgreSQL, atau Redis dalam kontainer. Periksa sumber tiap Skill sebelum memperbarui beberapa Skill sekaligus.
- Di [Cache AI dan hasil build](assets/ai-builds.png), tinjau hasil build lama menurut proyek dan versi. Periksa file di Finder sebelum memindahkannya ke Tong Sampah.

> Saat Anda keluar dari Mac Manager, layanan mandiri yang dijalankan langsung oleh app akan berhenti. Layanan yang dijalankan melalui Homebrew tetap dikelola oleh Homebrew.

## Ketentuan penggunaan dan dokumentasi

Materi orisinal yang baru ditambahkan di Mac Manager 3.0 hanya boleh digunakan untuk tujuan nonkomersial. Kode yang sudah ada dan komponen pihak ketiga tetap mengikuti lisensi masing-masing.

[Lisensi](LICENSE) · [Keamanan](SECURITY.md) · [Pembaruan bertanda tangan](docs/IN_APP_UPDATES.md) · [Catatan rilis dalam bahasa Mandarin](docs/releases/v3.0.0.zh-CN.md)
