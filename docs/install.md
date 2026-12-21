# Cara memasang NotchHub

Butuh macOS 14 (Sonoma) atau lebih baru. Bisa dipakai di Mac Apple silicon (M1/M2/M3/M4…) maupun Intel.

1. Buka file `NotchHub-x.y.z.dmg`.
2. Seret **NotchHub** ke folder **Applications**.
3. Buka **NotchHub** dari folder Applications (atau Spotlight).

## "NotchHub tidak dapat dibuka" / "Apple tidak dapat memeriksa…"

NotchHub belum ditandatangani dengan sertifikat Apple Developer, jadi macOS menahannya saat dibuka pertama kali. Ini hanya perlu dilakukan sekali:

1. Klik **Selesai** pada peringatan yang muncul.
2. Buka **Pengaturan Sistem → Privasi & Keamanan**.
3. Gulir ke bawah, ada tulisan *"NotchHub" diblokir…*. Klik **Tetap Buka** (Open Anyway), lalu masukkan kata sandi Mac.
4. Buka NotchHub lagi, lalu klik **Buka**.

Cara lain lewat Terminal (setelah NotchHub ada di Applications):

    xattr -dr com.apple.quarantine /Applications/NotchHub.app

## Izin

Setiap izin diminta saat modulnya pertama kali dibuka: Aksesibilitas (tempel dari Rak), Kalender, Pengingat, Otomasi untuk Catatan, dan Lokasi untuk Cuaca. Semua bisa diatur ulang di **Pengaturan Sistem → Privasi & Keamanan**.

Agar NotchHub selalu aktif setelah Mac dinyalakan ulang: buka NotchHub → **Pengaturan** → nyalakan **Buka saat login**.
