# Menghubungkan Kesehatan iPhone ke NotchHub

Mac tidak punya app Kesehatan. Karena itu iPhone mengirim ringkasan data kesehatan ke **iCloud Drive** dalam bentuk file `health.json`, dan NotchHub membacanya setiap 5 menit.

Lokasi file (harus persis):

```
iCloud Drive / NotchHub / health.json
```

Di Mac, itu sama dengan `~/Library/Mobile Documents/com~apple~CloudDocs/NotchHub/health.json`.

## Format file

```json
{
  "steps": 6842,
  "moveKcal": 320,
  "moveGoal": 500,
  "exerciseMin": 22,
  "exerciseGoal": 30,
  "standHours": 7,
  "standGoal": 12,
  "sleepMinutes": 412,
  "updatedAt": "2026-12-05T08:00:00+07:00"
}
```

Angka boleh berupa teks (misalnya `"6.842"`). NotchHub tetap bisa membacanya.

## Langkah 1: Buat folder

1. Di iPhone buka app **File** → **iCloud Drive**.
2. Buat folder baru bernama **NotchHub** (huruf besar-kecil harus sama).

## Langkah 2: Buat pintasan "Kirim Kesehatan ke Mac"

Buka app **Pintasan (Shortcuts)** → tab **Pintasan** → **+**. Tambahkan tindakan berikut berurutan:

1. **Cari Sampel Kesehatan (Find Health Samples)**
   - Jenis: **Langkah (Steps)**
   - Filter: **Tanggal Mulai** *adalah hari ini*
   - Tambahkan tindakan **Hitung Statistik / Calculate Statistics** → **Jumlah (Sum)**. Ganti nama hasilnya jadi `Langkah`.
2. Ulangi langkah 1 untuk:
   - **Energi Aktif (Active Energy)** → Jumlah → nama `Gerak`
   - **Menit Latihan (Exercise Minutes)** → Jumlah → nama `Latihan`
   - **Jam Berdiri (Stand Hours)** → Jumlah → nama `Berdiri`
   - **Analisis Tidur (Sleep Analysis)**, filter *Tanggal Mulai dalam 1 hari terakhir*, nilai *Tidur/Asleep* → **Jumlah durasi dalam menit** → nama `Tidur`
3. **Teks (Text)**. Ketik isi berikut, lalu ganti setiap `[...]` dengan variabel ajaib yang sesuai (ketuk lalu pilih variabelnya):

   ```
   {"steps": [Langkah], "moveKcal": [Gerak], "moveGoal": 500, "exerciseMin": [Latihan], "exerciseGoal": 30, "standHours": [Berdiri], "standGoal": 12, "sleepMinutes": [Tidur], "updatedAt": "[Tanggal Saat Ini]"}
   ```

   - Ubah `500`, `30`, `12` sesuai target cincin Anda di app Kebugaran.
   - Untuk **Tanggal Saat Ini**, pilih format **ISO 8601**.
4. **Simpan File (Save File)**
   - Simpan ke: **iCloud Drive → NotchHub**
   - Matikan **Tanya Tempat Menyimpan (Ask Where to Save)**
   - Nama file: `health.json`
   - Aktifkan **Timpa Jika File Ada (Overwrite If File Exists)**
5. Beri nama pintasan **Kirim Kesehatan ke Mac**, lalu jalankan sekali. iPhone akan meminta izin membaca Kesehatan; pilih **Izinkan**.

## Langkah 3: Jalankan otomatis setiap jam

1. Di app Pintasan buka tab **Otomatisasi** → **+** → **Waktu (Time of Day)**.
2. Pilih jam, misalnya 07.00, lalu **Ulangi: Setiap Jam** (jika tersedia di iOS Anda). Jika tidak ada, buat beberapa otomatisasi (misalnya 08.00, 12.00, 16.00, 20.00, 23.00).
3. Pilih **Jalankan Segera (Run Immediately)** dan matikan **Beri Tahu Saat Berjalan**.
4. Tindakan: **Jalankan Pintasan → Kirim Kesehatan ke Mac**.

## Cek di Mac

Buka NotchHub → **Kesehatan** → **Periksa lagi**. Setelah iCloud tersinkron (biasanya beberapa detik sampai beberapa menit), cincin aktivitas, langkah, dan tidur akan tampil.

Air minum dicatat langsung di Mac: tombol **+1** atau pintasan **⌃⌥W**.
