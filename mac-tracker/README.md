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

Opsional, untuk foto webcam: `brew install imagesnap`. Kalau macOS meminta izin Kamera atau Screen Recording, izinkan.

## Perintah dari HP

| Perintah | Fungsi |
|---|---|
| `/lokasi` | Perkiraan lokasi (dari IP), titik di peta, IP publik, nama Wi-Fi, baterai |
| `/foto` | Foto dari webcam (memotret siapa pun yang memakai Mac) |
| `/layar` | Screenshot layar |
| `/bunyi` | Alarm keras + suara, volume maksimal |
| `/pesan <teks>` | Tampilkan pesan di layar Mac, misalnya nomor HP kamu |
| `/kunci` | Matikan layar (kunci) |
| `/hilang` | **Mode hilang**: kirim lokasi + foto otomatis tiap 5 menit |
| `/aman` | Matikan mode hilang |
| `/status` | Status baterai, Wi-Fi, mode |

Setiap kali MacBook menyala dan tersambung internet, bot otomatis mengirim notifikasi beserta lokasinya.

## Keamanan
- Bot hanya merespons akun Telegram kamu (chat ID yang tercatat saat instalasi). Pesan dari orang lain diabaikan.
- Token disimpan di `~/Library/Application Support/MacTracker/config` dengan izin `600`.

## Batasan (penting)
- Lokasi berasal dari **alamat IP**, jadi akurasinya biasanya setingkat kota atau kecamatan, bukan alamat persis.
- Agen hanya bekerja saat Mac **menyala, sudah login, dan tersambung internet**. Kalau Mac di-reset atau di-install ulang, agen ikut hilang.
- Karena itu, **tetap nyalakan Find My Mac** (System Settings → Apple ID → iCloud → Find My). Find My tetap bisa melacak Mac saat sleep atau offline dan mengunci Mac dengan Activation Lock. Mac Tracker melengkapi Find My, bukan menggantikannya.

## Hapus
```bash
./uninstall.sh
```
