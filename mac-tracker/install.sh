#!/bin/bash
# Pasang Mac Tracker di MacBook dan sambungkan ke Telegram di HP.
set -e

if [ "$(uname)" != "Darwin" ]; then echo "Script ini hanya untuk macOS."; exit 1; fi

DIR="$HOME/Library/Application Support/MacTracker"
LABEL="com.mactracker.agent"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
SRC="$(cd "$(dirname "$0")" && pwd)"

echo "=== Mac Tracker: pemasangan ==="
echo
REUSE=""
if [ -f "$DIR/config" ]; then
  read -r -p "Konfigurasi lama (bot Telegram) ditemukan. Pakai lagi? [Y/n] " ans
  case "$ans" in n|N) ;; *) REUSE=1 ;; esac
fi

if [ -n "$REUSE" ]; then
  echo "Memakai bot yang sudah terhubung."
else
  echo "1. Di HP, buka Telegram, cari @BotFather, kirim /newbot, ikuti langkahnya."
  echo "2. BotFather akan memberi TOKEN (contoh: 123456:ABC-xyz...)."
  echo
  read -r -p "Tempel TOKEN bot di sini: " BOT_TOKEN
  BOT_TOKEN="$(echo "$BOT_TOKEN" | tr -d '[:space:]')"

  if ! curl -sS "https://api.telegram.org/bot$BOT_TOKEN/getMe" | grep -q '"ok":true'; then
    echo "Token tidak valid. Coba lagi."; exit 1
  fi
  BOT_USER="$(curl -sS "https://api.telegram.org/bot$BOT_TOKEN/getMe" | sed -n 's/.*"username":"\([^"]*\)".*/\1/p')"

  echo
  echo "3. Di HP, buka bot kamu: https://t.me/$BOT_USER lalu tekan START (atau kirim /start)."
  read -r -p "Sudah? Tekan Enter... "

  CHAT_ID=""
  for _ in 1 2 3 4 5 6; do
    CHAT_ID="$(/usr/bin/osascript -l JavaScript -e '
  function run(a){ try { var r = JSON.parse(a[0]).result || [];
    for (var i = r.length - 1; i >= 0; i--) { var m = r[i].message; if (m && m.chat && m.chat.type === "private") return String(m.chat.id); }
  } catch (e) {} return ""; }' "$(curl -sS "https://api.telegram.org/bot$BOT_TOKEN/getUpdates")")"
    [ -n "$CHAT_ID" ] && break
    echo "Belum ada pesan masuk, menunggu..."; sleep 5
  done
  if [ -z "$CHAT_ID" ]; then echo "Tidak menemukan chat. Pastikan sudah kirim /start ke bot, lalu ulangi."; exit 1; fi
  echo "Terhubung ke chat ID: $CHAT_ID"

fi

mkdir -p "$DIR"
umask 077
[ -z "$REUSE" ] && cat > "$DIR/config" <<CFG
BOT_TOKEN='$BOT_TOKEN'
CHAT_ID='$CHAT_ID'
LOST_INTERVAL=300
CFG
chmod 600 "$DIR/config"

# ---- Helper lokasi akurat (Location Services) ----
APP="$DIR/MacTrackerLocator.app"
echo
echo "Membangun helper lokasi akurat..."
if ! xcode-select -p >/dev/null 2>&1; then
  echo "Command Line Tools belum terpasang. Jendela instalasi akan muncul; setelah selesai, jalankan ./install.sh lagi."
  xcode-select --install 2>/dev/null || true
  exit 1
fi
# build_helper <NamaApp> <file.swift> <bundle-id> <kunci-izin-Info.plist...>
# Bangun ulang HANYA jika kode helper berubah. Membangun ulang mengubah tanda tangan
# aplikasi, dan macOS lalu menganggap izin (lokasi/kamera) lama tidak berlaku.
build_helper() {
  local name="$1" src="$2" bid="$3"; shift 3
  local app="$DIR/$name.app" hashfile new_hash old_hash keys="" k
  hashfile="$DIR/$(echo "$name" | sed 's/^MacTracker//' | tr '[:upper:]' '[:lower:]').sha256"
  new_hash="$(shasum -a 256 "$src" | cut -d' ' -f1)"
  old_hash="$(cat "$hashfile" 2>/dev/null || true)"
  if [ -x "$app/Contents/MacOS/$name" ] && { [ -z "$old_hash" ] || [ "$old_hash" = "$new_hash" ]; }; then
    echo "$name sudah terpasang dan tidak berubah — izinnya tetap berlaku."
    echo "$new_hash" > "$hashfile"
    return
  fi
  echo "Membangun $name..."
  rm -rf "$app"
  mkdir -p "$app/Contents/MacOS"
  swiftc -O "$src" -o "$app/Contents/MacOS/$name"
  for k in "$@"; do
    keys="$keys  <key>$k</key><string>Mac Tracker memakai ini untuk mengirim lokasi/foto MacBook ke HP pemilik jika hilang.</string>
"
  done
  cat > "$app/Contents/Info.plist" <<IP
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>$bid</string>
  <key>CFBundleName</key><string>$name</string>
  <key>CFBundleExecutable</key><string>$name</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>LSUIElement</key><true/>
$keys</dict>
</plist>
IP
  codesign --force --deep --sign - "$app" >/dev/null 2>&1 || true
  echo "$new_hash" > "$hashfile"
}

build_helper MacTrackerLocator "$SRC/locator/main.swift" com.mactracker.locator \
  NSLocationUsageDescription NSLocationWhenInUseUsageDescription NSLocationAlwaysAndWhenInUseUsageDescription
build_helper MacTrackerCamera "$SRC/camera/main.swift" com.mactracker.camera NSCameraUsageDescription

echo
echo ">>> Mengecek lokasi akurat. Jika muncul pertanyaan izin lokasi untuk 'MacTrackerLocator', klik ALLOW."
echo "    (Jika tidak muncul dan gagal: System Settings → Privacy & Security → Location Services"
echo "     → matikan lalu nyalakan lagi MacTrackerLocator, kemudian jalankan ./install.sh lagi)"
rm -f "$DIR/location.txt"
open -n "$APP" --args --out "$DIR/location.txt" --timeout 90 || true
for _ in $(seq 1 100); do [ -s "$DIR/location.txt" ] && break; sleep 1; done
RES="$(cat "$DIR/location.txt" 2>/dev/null || true)"; rm -f "$DIR/location.txt"
case "$RES" in
  OK\ *) set -- $RES; echo "✅ Lokasi akurat berhasil: $2, $3 (akurasi ±$4 m)";;
  "ERR permission_denied")
     echo "⚠️  Izin lokasi untuk MacTrackerLocator DITOLAK / belum aktif."
     echo "    Buka System Settings → Privacy & Security → Location Services,"
     echo "    nyalakan MacTrackerLocator (jika sudah nyala: matikan lalu nyalakan lagi), lalu ./install.sh lagi."
     open "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices" 2>/dev/null || true;;
  *) echo "⚠️  Lokasi akurat belum berhasil ($RES). Pastikan Wi-Fi menyala, Location Services aktif,"
     echo "    dan MacTrackerLocator diizinkan. Sementara itu tracker memakai lokasi dari IP.";;
esac
cp "$SRC/tracker.sh" "$DIR/tracker.sh"
chmod 700 "$DIR/tracker.sh"

echo
echo ">>> Mengecek kamera. Jika muncul pertanyaan izin Kamera untuk 'MacTrackerCamera', klik ALLOW / OK."
rm -f "$DIR/test.jpg" "$DIR/photo.status"
open -n "$DIR/MacTrackerCamera.app" --args --photo "$DIR/test.jpg" --status "$DIR/photo.status" --timeout 90 || true
for _ in $(seq 1 100); do [ -s "$DIR/photo.status" ] && break; sleep 1; done
CAM="$(cat "$DIR/photo.status" 2>/dev/null || true)"; rm -f "$DIR/photo.status"
if [ "$CAM" = "OK" ] && [ -s "$DIR/test.jpg" ]; then
  echo "✅ Kamera berhasil."
  curl -sS "https://api.telegram.org/bot$(. "$DIR/config"; echo "$BOT_TOKEN")/sendPhoto" \
    -F "chat_id=$(. "$DIR/config"; echo "$CHAT_ID")" -F "photo=@$DIR/test.jpg" \
    --form-string "caption=📷 Tes kamera Mac Tracker berhasil" >/dev/null || true
else
  echo "⚠️  Kamera belum berhasil (${CAM:-tidak merespons}). Buka System Settings → Privacy & Security → Camera,"
  echo "    nyalakan MacTrackerCamera, lalu jalankan ./install.sh lagi."
fi
rm -f "$DIR/test.jpg"

mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>$DIR/tracker.sh</string></array>
  <key>EnvironmentVariables</key>
  <dict><key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string></dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>30</integer>
  <key>StandardErrorPath</key><string>$DIR/error.log</string>
</dict>
</plist>
PL

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"

echo
echo "✅ Selesai! Agen berjalan dan akan otomatis menyala tiap kali kamu login."
echo "   Cek HP kamu: bot akan mengirim lokasi. Ketik /help di bot untuk daftar perintah."
echo
echo "Opsional: untuk /layar (screenshot), izinkan 'bash' di System Settings → Privacy & Security → Screen Recording jika diminta."
