#!/bin/bash
# Mac Tracker — agen yang berjalan di MacBook dan dikendalikan dari HP lewat bot Telegram.
# Dijalankan otomatis oleh launchd (lihat install.sh). Hanya merespons chat_id pemilik.

CONFIG_DIR="${MACTRACKER_DIR:-$HOME/Library/Application Support/MacTracker}"
CONFIG_FILE="$CONFIG_DIR/config"
STATE_FILE="$CONFIG_DIR/state"
LOG_FILE="$CONFIG_DIR/tracker.log"

# shellcheck source=/dev/null
[ -f "$CONFIG_FILE" ] && . "$CONFIG_FILE"
if [ -z "$BOT_TOKEN" ] || [ -z "$CHAT_ID" ]; then
  echo "Config belum lengkap: $CONFIG_FILE (jalankan install.sh)" >&2
  exit 1
fi

API="https://api.telegram.org/bot$BOT_TOKEN"
LOST_INTERVAL="${LOST_INTERVAL:-300}"   # detik antar laporan saat mode hilang
DEVICE_NAME="$(scutil --get ComputerName 2>/dev/null || hostname)"

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG_FILE"; }

# ---------- Telegram ----------
tg() { # tg <method> [curl args...]
  local method="$1"; shift
  local max=40
  [ "$method" = sendPhoto ] && max=120
  curl -sS --connect-timeout 10 --max-time "$max" "$API/$method" "$@"
}
send() { tg sendMessage --data-urlencode "chat_id=$CHAT_ID" --data-urlencode "text=$1" >/dev/null; }
send_photo() { tg sendPhoto -F "chat_id=$CHAT_ID" -F "photo=@$1" --form-string "caption=$2" >/dev/null; }
send_location() {
  tg sendLocation --data-urlencode "chat_id=$CHAT_ID" \
    --data-urlencode "latitude=$1" --data-urlencode "longitude=$2" >/dev/null
}

# Ubah JSON getUpdates jadi baris "update_id<TAB>chat_id<TAB>teks" (pakai JavaScript bawaan macOS).
parse_updates() {
  /usr/bin/osascript -l JavaScript -e '
function run(argv) {
  var d; try { d = JSON.parse(argv[0]); } catch (e) { return ""; }
  if (!d.ok || !d.result) return "";
  return d.result.map(function (u) {
    var m = u.message || u.edited_message || {};
    var t = (m.text || "").replace(/[\t\r\n]+/g, " ");
    return u.update_id + "\t" + ((m.chat && m.chat.id) || "") + "\t" + t;
  }).join("\n");
}' "$1"
}

# ---------- Info perangkat ----------
json_field() { # json_field <json> <key>
  /usr/bin/osascript -l JavaScript -e 'function run(a){try{var v=JSON.parse(a[0])[a[1]];return v==null?"":String(v)}catch(e){return ""}}' "$1" "$2"
}

wifi_name() {
  local dev ssid
  dev="$(networksetup -listallhardwareports 2>/dev/null | awk '/Wi-Fi|AirPort/{getline; print $2; exit}')"
  [ -z "$dev" ] && dev=en0
  ssid="$(networksetup -getairportnetwork "$dev" 2>/dev/null | sed -n 's/^Current Wi-Fi Network: //p')"
  if [ -z "$ssid" ]; then
    ssid="$(ipconfig getsummary "$dev" 2>/dev/null | awk -F ' SSID : ' '/ SSID : /{print $2; exit}')"
  fi
  echo "${ssid:-tidak diketahui}"
}

battery() { pmset -g batt 2>/dev/null | grep -Eo '[0-9]+%;[^;]*' | head -1; }

LOCATOR_APP="$CONFIG_DIR/MacTrackerLocator.app"

# Lokasi akurat lewat Location Services (Wi-Fi).
# Output: "OK <lat> <lon> <akurasi>" atau "ERR <alasan>".
precise_location() {
  if [ ! -d "$LOCATOR_APP" ]; then echo "ERR helper lokasi belum terpasang (jalankan ulang install.sh)"; return; fi
  local out="$CONFIG_DIR/location.txt" i res
  rm -f "$out"
  open -g -n "$LOCATOR_APP" --args --out "$out" --timeout 25 2>/dev/null
  for i in $(seq 1 40); do [ -s "$out" ] && break; sleep 1; done
  res="$(cat "$out" 2>/dev/null)"; rm -f "$out"
  case "$res" in
    OK\ *) echo "$res" ;;
    ERR\ location_services_off) echo "ERR Location Services di Mac sedang mati" ;;
    ERR\ permission_denied) echo "ERR izin lokasi untuk MacTrackerLocator ditolak" ;;
    ERR\ timeout) echo "ERR tidak dapat sinyal lokasi (Wi-Fi mati?)" ;;
    ERR\ *) echo "$res" ;;
    *) echo "ERR helper lokasi tidak merespons" ;;
  esac
}

report_location() { # report_location <judul>
  local info ip city region country loc lat="" lon="" org precise acc source
  log "lapor: $1"
  precise="$(precise_location)"

  info="$(curl -sS --max-time 15 https://ipinfo.io/json 2>/dev/null)"
  ip="$(json_field "$info" ip)"; city="$(json_field "$info" city)"
  region="$(json_field "$info" region)"; country="$(json_field "$info" country)"
  org="$(json_field "$info" org)"

  if [ "${precise%% *}" = "OK" ]; then
    read -r _ lat lon acc <<< "$precise"
    source="Location Services (Wi-Fi), akurasi ±${acc} m"
  else
    loc="$(json_field "$info" loc)"
    if [ -n "$loc" ]; then lat="${loc%,*}"; lon="${loc#*,}"; fi
    source="PERKIRAAN dari IP (bisa meleset beberapa km) — ${precise#ERR }"
  fi

  local msg="📍 $1 — $DEVICE_NAME
Waktu: $(date '+%d-%m-%Y %H:%M:%S')
Sumber lokasi: $source
Area IP: ${city:-?}, ${region:-?}, ${country:-?}
IP publik: ${ip:-?}
Provider: ${org:-?}
Wi-Fi: $(wifi_name)
Baterai: $(battery)
User aktif: $(stat -f%Su /dev/console 2>/dev/null)"
  [ -n "$lat" ] && msg="$msg
Peta: https://maps.google.com/?q=$lat,$lon"
  send "$msg"
  [ -n "$lat" ] && send_location "$lat" "$lon"
}

CAMERA_APP="$CONFIG_DIR/MacTrackerCamera.app"
PHOTO_FILE="$CONFIG_DIR/photo_auto"   # isi "on"/"off"; diatur dari HP dengan /fotoon dan /fotooff

# Foto otomatis di laporan (buka layar, online, pindah Wi-Fi). Default: mati.
photo_auto() { [ "$(cat "$PHOTO_FILE" 2>/dev/null)" = "on" ]; }

take_webcam() {
  local f="$CONFIG_DIR/webcam.jpg" st="$CONFIG_DIR/photo.status" res="" bin
  rm -f "$f" "$st"
  if [ -d "$CAMERA_APP" ]; then
    open -g -n "$CAMERA_APP" --args --photo "$f" --status "$st" --timeout 20 2>/dev/null
    for _ in $(seq 1 30); do [ -s "$st" ] && break; sleep 1; done
    res="$(cat "$st" 2>/dev/null)"; rm -f "$st"
  else
    for bin in imagesnap /opt/homebrew/bin/imagesnap /usr/local/bin/imagesnap; do
      if command -v "$bin" >/dev/null 2>&1; then "$bin" -q -w 1.5 "$f" >/dev/null 2>&1 && res=OK; break; fi
    done
  fi
  if [ "$res" = "OK" ] && [ -s "$f" ]; then
    send_photo "$f" "📷 Webcam $DEVICE_NAME $(date '+%H:%M:%S')"
  else
    case "$res" in
      "ERR permission_denied") res="izin Kamera untuk MacTrackerCamera belum diberikan (System Settings → Privacy & Security → Camera)";;
      "ERR camera_busy") res="kamera sedang dipakai aplikasi lain";;
      "") res="helper kamera tidak merespons / belum terpasang (jalankan ulang install.sh)";;
    esac
    send "⚠️ Foto webcam gagal: $res"
  fi
  rm -f "$f"
}

take_screenshot() {
  local f="$CONFIG_DIR/layar.jpg"
  rm -f "$f"
  screencapture -x -t jpg "$f" 2>/dev/null
  if [ -s "$f" ]; then send_photo "$f" "🖥️ Layar $DEVICE_NAME $(date '+%H:%M:%S')"
  else send "⚠️ Screenshot gagal. Beri izin 'Screen Recording' di System Settings → Privacy & Security."
  fi
  rm -f "$f"
}

play_alarm() {
  osascript -e 'set volume output volume 100' -e 'set volume without output muted' 2>/dev/null
  ( for _ in 1 2 3 4 5; do
      afplay /System/Library/Sounds/Sosumi.aiff
      say "MacBook ini dilacak. This MacBook is being tracked."
    done ) >/dev/null 2>&1 &
  send "🔊 Alarm dibunyikan di $DEVICE_NAME."
}

show_message() {
  local text="$1"
  [ -z "$text" ] && { send "Pakai: /pesan isi pesan"; return; }
  osascript - "$text" >/dev/null 2>&1 <<'OSA' &
on run argv
  display dialog (item 1 of argv) with title "Pesan dari pemilik MacBook" buttons {"OK"} default button 1 with icon caution
end run
OSA
  send "💬 Pesan ditampilkan di layar: $text"
}

lock_screen() {
  pmset displaysleepnow
  send "🔒 Layar dimatikan. Mac terkunci jika 'Require password' di Lock Screen diatur ke 'Immediately'."
}

# Sidik jaringan: nama Wi-Fi + gateway default. Berubah = Mac pindah jaringan.
net_signature() {
  echo "$(wifi_name)|$(route -n get default 2>/dev/null | awk '/gateway:/{print $2}')"
}

# Penanda "wake" penuh terakhir (layar dibuka / Mac dibangunkan user), dari log daya macOS.
# DarkWake (Power Nap) diabaikan. kern.waketime dipakai sebagai pemicu murah.
update_wake_mark() {
  local wt
  wt="$(sysctl -n kern.waketime 2>/dev/null | sed -n 's/^{ *sec = \([0-9]*\).*/\1/p')"
  if [ -n "$wt" ] && [ "$wt" = "$WAKETIME_SEEN" ]; then return; fi
  WAKETIME_SEEN="$wt"
  WAKE_MARK="$(pmset -g log 2>/dev/null | grep -E '^[0-9-]{10} [0-9:]{8} [+-][0-9]{4} Wake[[:space:]]' | tail -1 | cut -c1-25)"
}

lost_mode() { [ "$(cat "$STATE_FILE" 2>/dev/null)" = "lost" ]; }

HELP="🛰️ Mac Tracker — $DEVICE_NAME
/lokasi — kirim perkiraan lokasi, IP, Wi-Fi
/foto — ambil foto webcam
/layar — ambil screenshot
/bunyi — bunyikan alarm keras
/pesan <teks> — tampilkan pesan di layar Mac
/kunci — matikan layar (kunci)
/fotoon — foto otomatis tiap Mac dibuka: NYALA
/fotooff — foto otomatis tiap Mac dibuka: MATI
/hilang — MODE HILANG: lapor lokasi + foto tiap $((LOST_INTERVAL / 60)) menit
/aman — matikan mode hilang
/status — info baterai & mode"

handle() { # handle <teks>
  local cmd="${1%% *}" arg=""
  [ "$cmd" != "$1" ] && arg="${1#* }"
  cmd="${cmd%%@*}"
  log "perintah: $cmd"
  case "$cmd" in
    /start|/help|/bantuan) send "$HELP" ;;
    /lokasi)  report_location "Lokasi" ;;
    /foto)    take_webcam ;;
    /layar)   take_screenshot ;;
    /bunyi)   play_alarm ;;
    /pesan)   show_message "$arg" ;;
    /kunci)   lock_screen ;;
    /hilang)  echo lost > "$STATE_FILE"; send "🚨 MODE HILANG aktif. Laporan tiap $((LOST_INTERVAL / 60)) menit. Kirim /aman untuk berhenti."
              report_location "Mode hilang"; take_webcam ;;
    /aman)    echo normal > "$STATE_FILE"; send "✅ Mode hilang dimatikan." ;;
    /fotoon)  echo on > "$PHOTO_FILE"; send "📷 Foto otomatis NYALA: foto webcam dikirim setiap Mac dibuka, kembali online, atau pindah Wi-Fi. Kirim /fotooff untuk mematikan." ;;
    /fotooff) echo off > "$PHOTO_FILE"; send "📷 Foto otomatis MATI: laporan otomatis hanya berisi lokasi. Foto tetap bisa diminta dengan /foto, dan tetap dikirim di mode /hilang. Kirim /fotoon untuk menyalakan." ;;
    /status)  local mode=normal foto=MATI; lost_mode && mode="HILANG"; photo_auto && foto=NYALA
              send "ℹ️ $DEVICE_NAME aktif
Mode: $mode
Foto otomatis: $foto
Baterai: $(battery)
Wi-Fi: $(wifi_name)
Nyala sejak: $(uptime | sed 's/.*up \([^,]*\),.*/\1/')" ;;
    *) send "Perintah tidak dikenal. Ketik /help" ;;
  esac
}

# Daftarkan perintah ke menu "/" di Telegram supaya tinggal diketuk dari HP.
register_commands() {
  tg setMyCommands --data-urlencode 'commands=[
{"command":"lokasi","description":"Lokasi MacBook sekarang"},
{"command":"foto","description":"Ambil foto webcam"},
{"command":"fotoon","description":"Foto otomatis tiap Mac dibuka: nyala"},
{"command":"fotooff","description":"Foto otomatis tiap Mac dibuka: mati"},
{"command":"hilang","description":"Mode hilang: lapor tiap 5 menit"},
{"command":"aman","description":"Matikan mode hilang"},
{"command":"bunyi","description":"Bunyikan alarm"},
{"command":"pesan","description":"Tampilkan pesan di layar Mac"},
{"command":"kunci","description":"Kunci layar"},
{"command":"layar","description":"Screenshot layar"},
{"command":"status","description":"Status baterai, Wi-Fi, mode"}]' >/dev/null 2>&1
}

# ---------- Loop utama ----------
main() {
  log "agen mulai"
  # tunggu internet tersedia
  until tg getMe >/dev/null 2>&1; do sleep 15; done

  # lewati pesan lama agar perintah basi tidak dijalankan ulang
  local offset=0 last
  last="$(parse_updates "$(tg getUpdates -d offset=-1)" | tail -1 | cut -f1)"
  [ -n "$last" ] && offset=$((last + 1))

  register_commands
  report_location "MacBook menyala / online"
  { photo_auto || lost_mode; } && take_webcam
  local next_lost=$(( $(date +%s) + LOST_INTERVAL ))
  local last_tick net net_now offline=0 reason
  last_tick=$(date +%s); net="$(net_signature)"
  local prev_wake; WAKETIME_SEEN=""; WAKE_MARK=""; update_wake_mark

  while true; do
    local resp lines uid chat text
    if ! resp="$(tg getUpdates -d "offset=$offset" -d timeout=25)" || [ "${resp#*\"ok\":true}" = "$resp" ]; then
      [ "$offline" = 0 ] && log "koneksi ke Telegram terputus"
      offline=1; sleep 5; continue
    fi

    # Deteksi kejadian penting: bangun dari sleep, kembali online, pindah jaringan
    reason=""
    prev_wake="$WAKE_MARK"; update_wake_mark
    [ -n "$WAKE_MARK" ] && [ "$WAKE_MARK" != "$prev_wake" ] && reason="Mac dibuka / bangun dari sleep"
    [ -z "$reason" ] && [ $(( $(date +%s) - last_tick )) -gt 120 ] && reason="Mac bangun dari sleep"
    [ "$offline" = 1 ] && reason="${reason:-Mac kembali online}"
    net_now="$(net_signature)"
    [ "$net_now" != "$net" ] && reason="${reason:-Mac pindah jaringan} (Wi-Fi: $(wifi_name))"
    net="$net_now"; offline=0; last_tick=$(date +%s)
    if [ -n "$reason" ]; then
      log "$reason"
      report_location "$reason"
      { photo_auto || lost_mode; } && take_webcam
    fi

    lines="$(parse_updates "$resp")"
    while IFS=$'\t' read -r uid chat text; do
      [ -z "$uid" ] && continue
      offset=$((uid + 1))
      if [ "$chat" = "$CHAT_ID" ]; then
        handle "$text"
      else
        log "pesan dari chat asing diabaikan: $chat"
      fi
    done <<< "$lines"
    last_tick=$(date +%s)

    if lost_mode && [ "$(date +%s)" -ge "$next_lost" ]; then
      report_location "Laporan mode hilang"; take_webcam
      next_lost=$(( $(date +%s) + LOST_INTERVAL ))
      last_tick=$(date +%s)
    fi
  done
}

main
