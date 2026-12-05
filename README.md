# NotchHub

Aplikasi notch pribadi untuk macOS (menu bar, tanpa ikon Dock). Fase 1 berisi **Rak** (riwayat clipboard dengan tempel berurutan & drag-and-drop) dan **Media** (Now Playing ala Apple Music + lirik tersinkron).

## Build & jalankan

Proyek ini adalah **Swift Package**, jadi bisa di-build **tanpa Xcode** (cukup Command Line Tools):

```bash
cd ~/Developer/NotchHub
./build.sh run      # build release, bungkus jadi build/NotchHub.app, lalu jalankan
```

- `./build.sh` – hanya build → `build/NotchHub.app`
- `./build.sh debug` – build debug
- Supaya permanen, salin `build/NotchHub.app` ke `/Applications` lalu buka dari sana.
- Jika nanti Xcode terpasang: `open Package.swift` membuka proyek di Xcode (untuk mengedit). Tetap gunakan `./build.sh` untuk membuat `.app`, karena skrip itu yang memasang Info.plist, adapter Now Playing, dan tanda tangan.

Yang dilakukan `build.sh`:
1. `swift build` (arm64, macOS 14+).
2. Meng-compile `MediaRemoteAdapter.framework` dari `Vendor/mediaremote-adapter` dengan `clang` (tidak perlu CMake).
3. Menyusun `NotchHub.app` (Info.plist: `LSUIElement`, `NSAppleEventsUsageDescription`, tanpa sandbox).
4. Menandatangani app dengan identitas lokal **“NotchHub Local Signing”** yang disimpan di keychain khusus `.signing/` (bukan keychain login Anda). Karena tanda tangannya tetap sama, izin Aksesibilitas **tidak hilang** setiap kali build ulang. Jika folder `.signing/` dihapus, identitas baru dibuat dan izin perlu diberikan sekali lagi.

## Izin yang diperlukan

| Izin | Untuk apa | Cara memberi |
|---|---|---|
| **Aksesibilitas** | Menempel (⌘V) ke app lain, mode Antrian | Pengaturan Sistem → Privasi & Keamanan → Aksesibilitas → aktifkan **NotchHub**. App menampilkan prompt & banner oranye di Rak bila belum. |
| **Otomasi** (Music / Spotify) | Fallback AppleScript kalau adapter Now Playing tidak bisa dipakai | Diminta otomatis saat pertama kali dibutuhkan; klik **OK**. |
| Jaringan | Mengambil lirik dari LRCLIB | Tidak perlu izin. |

Setelah mengaktifkan Aksesibilitas, jika tempel belum berfungsi, keluar dari NotchHub (ikon menu bar → Keluar) lalu buka lagi.

## Cara pakai

- **Arahkan kursor** ke notch (atau klik) untuk membuka; **Esc**, tombol ⌃, atau klik di luar untuk menutup.
- Saat lagu diputar, notch tertutup menampilkan sampul kecil di kiri dan equalizer di kanan.
- Saat menyalin sesuatu, muncul toast: “+1 … · N di Rak”.

### Pintasan

| Pintasan | Fungsi |
|---|---|
| ⌥Space | Buka / tutup notch |
| ⌘⇧V | Tempel item terpilih (sesuai mode), atau item terakhir bila tidak ada yang dipilih |
| ⌃⌥V | Mulai mode Antrian dengan item terpilih |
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

### Pengaturan
Ikon roda gigi di notch (atau menu bar → Bahasa): bahasa **Indonesia / English**, buka saat hover, status Aksesibilitas.

## Struktur

```
Sources/NotchHub/
  App/       main.swift (menu bar, hotkey), Snapshot.swift (render offscreen untuk cek tampilan)
  Notch/     panel notch, bentuk, state, header & modul
  Rak/       ClipboardStore, PasteService, DragSource, RakView
  Media/     NowPlayingService, LyricsService, MediaView
  Common/    tema, bahasa, pengaturan, hotkey Carbon
Vendor/mediaremote-adapter/   sumber adapter (lisensi BSD-3, lihat LICENSE di dalamnya)
Support/Info.plist
build.sh
```

Cek tampilan tanpa izin perekaman layar: `.build/debug/NotchHub --snapshot /tmp/notchhub-snap` membuat PNG setiap state dengan data contoh (tidak menyentuh riwayat asli).

## Rencana fase 2

- **Pomodoro**: timer fokus/istirahat, cincin oranye + sisa waktu di notch tertutup.
- **Kalender & Pengingat** via EventKit.
- **Catatan** via AppleScript ke Notes.app.
- **Cuaca** via Open-Meteo (tanpa API key), satu-satunya modul dengan gradien.
- **Screen Time**: pelacak sendiri (app aktif per hari).
- **Kesehatan**: data dari iPhone lewat Shortcuts → file JSON di iCloud Drive.
- **Progres Hari**, **Dashboard** ringkasan semua modul, **Pintasan** (jalankan Shortcuts).
- **Pengaturan** lengkap (ID/EN, buka saat login, kustomisasi pintasan).
