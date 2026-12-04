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

mkdir -p "$DIR"
umask 077
cat > "$DIR/config" <<CFG
BOT_TOKEN='$BOT_TOKEN'
CHAT_ID='$CHAT_ID'
LOST_INTERVAL=300
CFG
chmod 600 "$DIR/config"
cp "$SRC/tracker.sh" "$DIR/tracker.sh"
chmod 700 "$DIR/tracker.sh"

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
echo "Opsional:"
echo " - Foto webcam: brew install imagesnap"
echo " - Izinkan 'bash' di System Settings → Privacy & Security → Camera & Screen Recording jika diminta."
