# Mac Tracker

Agen kecil untuk MacBook yang bisa kamu kendalikan dari HP (iPhone atau Android) lewat **bot Telegram**.
Kalau MacBook hilang, kirim perintah dari HP untuk melihat lokasinya, memotret pelaku, membunyikan alarm, dan lainnya.

## Cara pasang (sekali saja, di MacBook)

1. Install **Telegram** di HP.
2. Di MacBook, buka **Terminal** lalu jalankan:
   ```bash
   git clone -b claude/nifty-cannon-rjhp0a https://github.com/malfain/My-Ranch.git
   cd My-Ranch/mac-tracker
   ./install.sh
   ```
3. Ikuti petunjuknya: buat bot di **@BotFather**, tempel token-nya, lalu tekan **START** di bot dari HP.
4. Selesai. Bot langsung mengirim lokasi MacBook ke HP kamu.

Saat instalasi akan muncul pertanyaan izin lokasi untuk **MacTrackerLocator**. Klik **Allow**. Izin ini yang membuat lokasi akurat.

Juga akan muncul pertanyaan izin **Kamera** untuk **MacTrackerCamera**. Klik **OK / Allow**. Foto tes akan dikirim ke HP kamu. Tidak perlu Homebrew.

### Update ke versi baru
```bash
cd My-Ranch && git pull && cd mac-tracker && ./install.sh
```
Pilih **Y** untuk memakai bot lama.

## Perintah dari HP

| Perintah | Fungsi |
|---|---|
| `/lokasi` | Lokasi akurat (Location Services) + titik di peta, IP publik, nama Wi-Fi, baterai |
| `/foto` | Foto dari webcam (memotret siapa pun yang memakai Mac) |
| `/layar` | Screenshot layar |
| `/bunyi` | Alarm keras + suara, volume maksimal |
| `/pesan <teks>` | Tampilkan pesan di layar Mac, misalnya nomor HP kamu |
| `/kunci` | Matikan layar (kunci) |
| `/fotoon` / `/fotooff` | Nyalakan / matikan foto otomatis setiap Mac dibuka |
| `/hilang` | **Mode hilang**: kirim lokasi + foto otomatis tiap 5 menit |
| `/aman` | Matikan mode hilang |
| `/status` | Status baterai, Wi-Fi, mode |

Bot otomatis mengirim **lokasi** ke HP kamu, tanpa perlu diminta, setiap kali:
- MacBook menyala atau login
- MacBook bangun dari sleep (layar dibuka)
- MacBook kembali online setelah sempat tanpa internet
- MacBook pindah ke jaringan Wi-Fi lain

**Foto otomatis bisa dinyalakan/dimatikan dari HP** (default: mati):
- `/fotoon`: setiap laporan otomatis juga disertai foto webcam
- `/fotooff`: laporan otomatis hanya berisi lokasi

Foto tetap bisa diminta kapan saja dengan `/foto`, dan selalu dikirim di mode `/hilang`. Lampu kamera menyala sebentar saat foto diambil.

## Keamanan
- Bot hanya merespons akun Telegram kamu (chat ID yang tercatat saat instalasi). Pesan dari orang lain diabaikan.
- Token disimpan di `~/Library/Application Support/MacTracker/config` dengan izin `600`.

## Batasan (penting)
- **Lokasi akurat** diambil dari Location Services macOS, yang menghitung posisi dari jaringan Wi-Fi di sekitar (seperti Find My), dengan akurasi sekitar 10–50 m. MacBook tidak punya chip GPS.
  Syaratnya: **Wi-Fi menyala** (tidak harus tersambung), Location Services aktif, dan MacTrackerLocator diizinkan.
- Kalau syarat itu tidak terpenuhi, tracker kembali memakai **lokasi dari IP** yang bisa meleset beberapa km. Pesan di Telegram selalu menyebut sumber lokasi dan alasannya.
- Agen hanya bekerja saat Mac **menyala, ada user yang login (termasuk saat layar terkunci), dan tersambung internet**. Setelah restart, agen baru berjalan setelah seseorang login. Kalau Mac di-reset atau di-install ulang, agen ikut hilang.
- Karena itu, **tetap nyalakan Find My Mac** (System Settings → Apple ID → iCloud → Find My). Find My tetap bisa melacak Mac saat sleep atau offline dan mengunci Mac dengan Activation Lock. Mac Tracker melengkapi Find My, bukan menggantikannya.

## Hapus
```bash
./uninstall.sh
```
