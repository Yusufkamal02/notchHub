# NotchHub

Aplikasi notch pribadi untuk macOS (menu bar, tanpa ikon Dock) dengan 13 modul: Dashboard, Rak (clipboard), Media, Pomodoro, Kalender, Tugas, Catatan, Progres Hari, Screen Time, Kesehatan, Cuaca, Pintasan, dan Pengaturan.

![Dashboard](docs/screenshots/dashboard.png)

| | |
|---|---|
| ![Kalender, tampilan minggu](docs/screenshots/calendar-week.png) | ![Acara baru](docs/screenshots/calendar-editor.png) |
| ![Tugas](docs/screenshots/tasks.png) | ![Detail pengingat](docs/screenshots/tasks-editor.png) |
| ![Media](docs/screenshots/media.png) | ![Pomodoro](docs/screenshots/pomodoro.png) |
| ![Cuaca](docs/screenshots/weather.png) | ![Screen Time](docs/screenshots/screentime.png) |

<sub>Gambar dibuat dengan `SNAP_README=1 build/NotchHub.app/Contents/MacOS/NotchHub --snapshot docs/screenshots` (data contoh, tidak menyentuh data asli).</sub>

## Build & jalankan

Proyek ini adalah **Swift Package**, jadi bisa di-build **tanpa Xcode** (cukup Command Line Tools):

```bash
cd ~/Developer/NotchHub
./build.sh run      # build release, bungkus jadi build/NotchHub.app, lalu jalankan
```

- `./build.sh` – hanya build → `build/NotchHub.app`
- `./build.sh debug` – build debug
- `./build.sh install` – build, salin ke `/Applications`, lalu jalankan dari sana (pakai ini juga untuk memperbarui versi yang terpasang)
- Supaya permanen, salin `build/NotchHub.app` ke `/Applications` lalu buka dari sana.
- Jika nanti Xcode terpasang: `open Package.swift` membuka proyek di Xcode (untuk mengedit). Tetap gunakan `./build.sh` untuk membuat `.app`, karena skrip itu yang memasang Info.plist, adapter Now Playing, dan tanda tangan.

Yang dilakukan `build.sh`:
1. `swift build` (arm64, macOS 14+).
2. Meng-compile `MediaRemoteAdapter.framework` dari `Vendor/mediaremote-adapter` dengan `clang` (tidak perlu CMake).
3. Menyusun `NotchHub.app` (Info.plist: `LSUIElement`, `NSAppleEventsUsageDescription`, tanpa sandbox).
4. Menandatangani app dengan identitas lokal **“NotchHub Local Signing”** yang disimpan di keychain khusus `.signing/` (bukan keychain login Anda). Karena tanda tangannya tetap sama, izin Aksesibilitas **tidak hilang** setiap kali build ulang. Jika folder `.signing/` dihapus, identitas baru dibuat dan izin perlu diberikan sekali lagi.

## Bagikan ke Mac lain (.dmg)

```bash
./build.sh dmg      # → build/NotchHub-<versi>.dmg (Apple silicon + Intel, macOS 14+)
```

DMG berisi NotchHub.app, pintasan ke folder Applications, dan `Cara Install.txt` ([docs/install.md](docs/install.md)). App ditandatangani ad-hoc, jadi saat pertama dibuka di Mac lain macOS akan menahannya; penerima cukup membuka **Pengaturan Sistem → Privasi & Keamanan → Tetap Buka** sekali. Untuk menghilangkan peringatan itu sepenuhnya perlu akun Apple Developer (Developer ID + notarisasi).

## Izin yang diperlukan

Setiap izin baru diminta saat modulnya pertama kali dibuka.

| Izin | Untuk | Cara memberi |
|---|---|---|
| **Aksesibilitas** | Rak: menempel (⌘V) ke app lain, mode Antrian | Pengaturan Sistem → Privasi & Keamanan → Aksesibilitas → aktifkan **NotchHub**, lalu buka ulang app |
| **Kalender** | Kalender, Progres Hari, Dashboard | Prompt muncul saat modul Kalender dibuka → **Izinkan Akses Penuh** |
| **Pengingat** | Tugas, Dashboard | Prompt saat modul Tugas dibuka → **Izinkan Akses Penuh** |
| **Otomasi → Catatan** | Catatan | Prompt saat modul Catatan dibuka → **OK** |
| **Otomasi → Music/Spotify** | Cadangan Media | Prompt bila diperlukan → **OK** |
| **Lokasi** (opsional) | Cuaca setempat | Prompt saat modul Cuaca dibuka. Bila ditolak, kota di Pengaturan yang dipakai (bawaan: Jakarta) |

Semua status izin bisa dilihat dan diatur di **Pengaturan** (ikon roda gigi).

## Cara pakai

- **Arahkan kursor** ke notch (atau klik) untuk membuka; **Esc**, tombol ⌃, atau klik di luar untuk menutup.
- Saat lagu diputar, notch tertutup menampilkan sampul kecil di kiri dan equalizer di kanan.
- Saat menyalin sesuatu, muncul toast: “+1 … · N di Rak”.

### Pintasan

| Pintasan | Fungsi |
|---|---|
| ⌥Space | Buka / tutup notch |
| ⌘⇧V | Tempel item Rak terpilih (sesuai mode), atau item terakhir |
| ⌃⌥V | Mulai mode Antrian |
| ⌃⌥P | Mulai / jeda Pomodoro |
| ⌃⌥T | Tambah tugas baru (Pengingat) |
| ⌃⌥W | Catat +1 gelas air |
| ⌃⌥1 … ⌃⌥4 | Buka Dashboard / Rak / Media / Kalender |
| Esc | Tutup notch |

### Rak
- Kolom kiri **File & Gambar** (filter Semua / Gambar / File), kolom kanan **Teks** dengan label otomatis (Email, Tautan, No. telepon, Alamat, NPWP, NIK, Angka, Teks).
- Klik kartu untuk memilih; angka biru = urutan tempel (berlaku untuk kedua kolom).
- **Seret kartu ke app mana pun** (Finder, Mail, WhatsApp, Word, browser, dll.). Kalau kartu yang diseret sedang terpilih, semua item terpilih ikut terseret. Notch memudar saat kursor keluar supaya tujuan di bawahnya bisa dijangkau.
- **Seret file ke notch** untuk menambahkannya ke Rak.
- Mode tempel:
  - **Berurutan**: setiap item ditempel bergantian, dengan Enter di antara item teks.
  - **Gabung teks**: semua teks terpilih digabung (satu per baris) jadi satu tempelan.
  - **Antrian**: setiap kali Anda menekan ⌘V sendiri, item berikutnya yang ditempel.
- Tombol biru: **Tempel terakhir** (bila tidak ada yang dipilih) atau **Tempel N terpilih**. **Hapus** hanya menghapus item terpilih dari Rak (file aslinya tidak disentuh).
- Item bertanda rahasia (misalnya dari pengelola kata sandi: `org.nspasteboard.ConcealedType` / `TransientType`) tidak disimpan.
- Data tersimpan di `~/Library/Application Support/NotchHub/` (maks. 100 item, termasuk thumbnail).

### Media
- Membaca Now Playing seluruh sistem melalui [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) (BSD-3): Apple Music, Spotify desktop, serta browser (YouTube Music web, Spotify web, dsb.) dan YouTube Music desktop.
- Kontrol: acak, sebelumnya, putar/jeda, berikutnya, ulang, AirPlay (membuka pengaturan Suara). Klik bilah progres untuk lompat.
- Lirik tersinkron dari [LRCLIB](https://lrclib.net), di-cache di `Lyrics/`. Kolom lirik mengisi seluruh sisa lebar notch; bila lirik tidak ditemukan, kolomnya disembunyikan dan sampul diperbesar.
- Bila adapter gagal, app beralih ke AppleScript untuk Music.app dan Spotify.app.

### Pomodoro
Timer fokus 25/5/15 (preset 15/25/45/60 menit atau atur sendiri), target fokus, titik sesi hari ini, dan grafik menit fokus 7 hari terakhir. Saat berjalan, notch tertutup menampilkan cincin + sisa waktu di kiri (sampul lagu pindah ke kanan bila musik juga diputar). Saat fase selesai: bunyi sekali + toast. Istirahat mulai otomatis. Melewati (skip) fase fokus tidak dihitung sebagai sesi.

### Kalender
Tampilan **Bulan** (grid + agenda) atau **Minggu** (7 kolom). Acara dengan tautan Zoom, Google Meet, Teams, Webex, atau FaceTime punya tombol **Gabung** (juga di Dashboard). Grid bulan (hari ini lingkaran merah, titik warna kalender) dan agenda hari terpilih dengan jam, judul, lokasi. Data dari app Kalender (iCloud/Google/Exchange yang sudah ditambahkan di Mac), diperbarui langsung. Toast "… mulai 5 menit lagi".
- **+ Acara baru** di agenda; klik acara untuk mengubah, klik kanan untuk menghapus.
- Editor: judul, lokasi, sepanjang hari, mulai/selesai, ulangi, kalender, notifikasi, URL, catatan. Acara berulang menanyakan "acara ini saja" atau "semua berikutnya".

### Tugas
Gaya Pengingat: kotak Hari Ini / Terjadwal / Semua / Prioritas, "Daftar Saya", dan tambah cepat. Modul dibuka di **Semua**, dan tiap baris diberi label berwarna: **Terlambat** (merah), **Hari ini** (biru), **Terjadwal** (ungu), **Prioritas** (oranye); tugas tanpa label adalah tugas biasa. Jumlah tiap jenis tampil di samping judul. Tenggat lewat berwarna merah. Semua perubahan langsung tersimpan ke app Pengingat dan tersinkron ke iPhone.
- **Tambah cepat** memahami tanggal/jam/ulangi dalam bahasa Indonesia atau Inggris: "Rapat tim besok jam 3 sore", "Bayar listrik tgl 20", "Gym setiap senin jam 6 pagi", "Call mom tomorrow at 7pm". Jadwal yang terbaca tampil sebagai label sebelum Enter.
- **Detail (ⓘ)**: tanggal, jam (otomatis diberi alarm → notifikasi dari app Pengingat), ulangi, daftar, prioritas rendah/sedang/tinggi, catatan, URL.
- **Centang** lingkaran untuk menyelesaikan. Item dicoret dan tetap terlihat sebentar (klik lagi untuk membatalkan), lalu pindah ke bagian **Selesai**. Tombol **Tampilkan selesai** menampilkan tugas yang selesai dalam 30 hari terakhir.
- **Hapus**: ikon tempat sampah saat kursor di atas baris, klik kanan → **Hapus**, atau pilih baris lalu tekan **⌫**.
- **Ubah nama**: klik dua kali (Enter simpan, Esc batal). Klik kanan juga berisi **Tenggat** dan **Tandai penting**.
- Catatan: tanda (flag) Pengingat tidak dibuka oleh EventKit, jadi kotak "Prioritas" memakai prioritas.

### Catatan
30 catatan terbaru dari Notes.app (tanpa "Baru Dihapus"), pencarian judul + isi di semua catatan, buat catatan baru, edit judul dan isi catatan langsung dari notch (tersimpan otomatis saat pindah catatan atau menutup notch), hapus ke "Baru Dihapus", dan tombol "Buka di Catatan". Catatan berlampiran hanya bisa dibaca supaya lampirannya aman. Diperbarui tiap 3 menit di latar belakang.

### Progres Hari
Persentase hari berjalan, progres jam kerja (bawaan 09.00–18.00), hitung mundur waktu tidur, garis waktu 24 jam berisi acara hari ini dengan garis merah "sekarang", dan tips istirahat mata yang berganti.

### Screen Time
Pencatat milik NotchHub sendiri: menghitung app paling depan setiap 5 detik. Tidak dihitung bila tidak ada input lebih dari 2 menit, atau layar terkunci/tidur. Grafik per jam (Produktivitas / Sosial & Hiburan / Lainnya), app teratas, dan perbandingan dengan rata-rata 7 hari. Data di `ScreenTime/`.

### Kesehatan
Membaca `iCloud Drive/NotchHub/health.json` yang dikirim iPhone (cincin Gerak/Latihan/Berdiri, langkah, tidur), plus penghitung air minum lokal. Panduan membuat Shortcut iPhone: [docs/health-shortcut.md](docs/health-shortcut.md) (juga bisa dibuka dari tombol di modul).

### Cuaca
Open-Meteo (gratis, tanpa API key). Kartu gradien ala Apple Weather, suhu, kondisi, tertinggi/terendah, 10 jam ke depan, kelembapan, peluang hujan, UV, dan suhu terasa. Diperbarui tiap 30 menit.

### Dashboard
Widget: acara berikutnya, Pomodoro, Now Playing, Progres Hari, Tugas (pengingat hari ini bisa langsung dicentang), Kesehatan, Cuaca. Klik widget untuk membuka modulnya.

### Pintasan
Daftar semua pintasan keyboard global (diambil dari pintasan yang benar-benar terdaftar) dan gestur di dalam notch.

### Pengaturan
Bahasa Indonesia/English, buka saat hover, buka saat login (app perlu ada di /Applications), tampilkan/sembunyikan modul di bilah tab, jam kerja, waktu tidur, kota cuaca, dan status semua izin.

## Struktur

```
Sources/NotchHub/
  App/       main.swift (menu bar, hotkey), Snapshot.swift (render offscreen untuk cek tampilan)
  Notch/     panel notch, bentuk, state, header & tab
  Modules/   Pomodoro, Kalender/Tugas (EventKit, editor, QuickParse), Catatan, Progres Hari, Screen Time,
             Kesehatan, Cuaca, Dashboard, Pintasan & Pengaturan
  Rak/       ClipboardStore, PasteService, DragSource, RakView
  Media/     NowPlayingService, LyricsService, MediaView
  Common/    tema, bahasa, pengaturan, hotkey Carbon
Vendor/mediaremote-adapter/   sumber adapter (lisensi BSD-3, lihat LICENSE di dalamnya)
docs/health-shortcut.md       panduan Shortcut iPhone untuk Kesehatan
Support/Info.plist
build.sh
```

Uji Pengingat sungguhan (membuat, mencentang, mengganti nama, lalu menghapus satu pengingat uji): `open -n -W build/NotchHub.app --args --selftest-reminders /tmp/hasil.txt`.

Cek tampilan tanpa izin perekaman layar: `.build/debug/NotchHub --snapshot /tmp/notchhub-snap` membuat PNG setiap state dengan data contoh (tidak menyentuh riwayat asli).

## Ide berikutnya

- Kustomisasi pintasan keyboard.
- Widget Dashboard yang bisa diatur ulang.
- Statistik Screen Time mingguan.
- Catatan: edit/hapus, folder. Tugas: subtugas, kelola daftar.

## Lisensi

MIT, lihat [LICENSE](LICENSE). `Vendor/mediaremote-adapter` memakai lisensi BSD-3 miliknya sendiri.
