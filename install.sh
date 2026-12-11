#!/bin/sh
# RouterKick — one-line install for an old Android phone (Termux) or any Linux box.
# Paste one line in Termux. It installs what it needs, fetches the app, starts it,
# opens the public tunnel, and prints the https address.
#
#   curl -fsSL <this script> | sh
#
# Optional overrides (export before running):
#   RK_BASE   where routerkick.tar.gz lives   RK_DIR   install folder (~/routerkick)
#   RK_PORT   local port (8080)               RK_TARGET router page (http://192.168.100.1)
set -eu

RK_BASE="${RK_BASE:-https://kareememad01.github.io/routerkick-app}"
RK_DIR="${RK_DIR:-$HOME/routerkick}"
RK_PORT="${RK_PORT:-8080}"
RK_TARGET="${RK_TARGET:-http://192.168.100.1}"
RK_SKIP_PKG="${RK_SKIP_PKG:-0}"
RK_NO_TUNNEL="${RK_NO_TUNNEL:-0}"

say() { printf '\033[1;32m%s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m%s\033[0m\n' "$*"; }
die() { printf '\033[1;31m%s\033[0m\n' "$*" >&2; exit 1; }

IS_TERMUX=0
case "${PREFIX:-}" in *com.termux*) IS_TERMUX=1 ;; esac
if [ "$IS_TERMUX" = 0 ] && command -v pkg >/dev/null 2>&1; then IS_TERMUX=1; fi

# 1. what the phone needs
if [ "$RK_SKIP_PKG" != "1" ] && [ "$IS_TERMUX" = 1 ]; then
  say "1) بنجهز الأدوات على الموبايل…"
  pkg update -y >/dev/null 2>&1 || true
  pkg install -y nodejs-lts curl tar >/dev/null 2>&1 || pkg install -y nodejs curl tar
fi
command -v node >/dev/null 2>&1 || die "محتاج Node. على Termux: pkg install nodejs-lts"
command -v curl >/dev/null 2>&1 || die "محتاج curl. على Termux: pkg install curl"
command -v tar  >/dev/null 2>&1 || die "محتاج tar. على Termux: pkg install tar"
say "Node $(node -v) تمام."

# 2. the app itself
say "2) بننزل البرنامج…"
mkdir -p "$RK_DIR"
TMP="$(mktemp -d)"
curl -fsSL "$RK_BASE/routerkick.tar.gz" -o "$TMP/app.tar.gz" || die "مش قادر أنزل البرنامج من $RK_BASE"
tar xzf "$TMP/app.tar.gz" -C "$RK_DIR"
rm -rf "$TMP"
cd "$RK_DIR"
say "اتفك في $RK_DIR"

# 3. its one dependency
say "3) بنجهز المكتبة…"
npm install --omit=dev --no-audit --no-fund >/dev/null 2>&1 || die "npm install فشل"

# 4. the public tunnel
TUNNEL_LOG="$RK_DIR/tunnel.log"
CF="$RK_DIR/cloudflared"
URL=""
if [ "$RK_NO_TUNNEL" != "1" ]; then
  say "4) بنفتح النفق للوصول من بره البيت…"
  if [ ! -x "$CF" ]; then
    CF_URL=""
    case "$(uname -m)" in
      aarch64|arm64) CF_URL="https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-arm64" ;;
      armv7l|armv8l) CF_URL="https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-arm" ;;
      x86_64|amd64)  CF_URL="https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64" ;;
    esac
    if [ -n "$CF_URL" ]; then
      curl -fsSL "$CF_URL" -o "$CF" && chmod +x "$CF" || warn "مش قادر أنزل cloudflared — هتقدر تفتح البرنامج من نفس الواي فاي بس."
    fi
  fi
  if [ -x "$CF" ]; then
    : > "$TUNNEL_LOG"
    ( setsid "$CF" tunnel --url "http://127.0.0.1:$RK_PORT" --no-autoupdate >"$TUNNEL_LOG" 2>&1 & ) || true
    i=0
    while [ "$i" -lt 45 ]; do
      URL="$(grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' "$TUNNEL_LOG" 2>/dev/null | head -1 || true)"
      if [ -n "$URL" ]; then break; fi
      i=$((i + 1))
      sleep 2
    done
  fi
fi

# 5. the app itself
say "5) بنشغل البرنامج…"
if [ "$IS_TERMUX" = 1 ] && [ "$RK_SKIP_PKG" != "1" ]; then
  if command -v termux-wake-lock >/dev/null 2>&1; then termux-wake-lock || true; fi
fi
node server/local.js --target "$RK_TARGET" --port "$RK_PORT" &
APP_PID=$!
i=0
while [ "$i" -lt 30 ]; do
  if curl -fsS -o /dev/null "http://127.0.0.1:$RK_PORT/" 2>/dev/null; then break; fi
  i=$((i + 1))
  sleep 1
done

printf '\n'
if [ -n "$URL" ]; then
  say "=============================================="
  say " افتح الرابط ده من أي مكان:"
  say "   $URL"
  say "=============================================="
else
  warn "النفق مش شغال. البرنامج شغال على http://127.0.0.1:$RK_PORT من نفس الواي فاي."
fi
cat <<'TXT'

حاجتين لازم تعرفهم:
1) حجب التطبيقات محتاج صلاحية root (بورت 53). من غير root الحجب مش هيشتغل، وباقي المميزات شغالة.
2) الرابط بيتغير لو النفق اتقفل واشتغل تاني. لو عايز رابط ثابت، ده محتاج دومين أو حساب Cloudflare.

سيب الشاشة دي مفتوحة، والموبايل على الشاحن. لو قفلت Termux، البرنامج بيقف.
TXT

wait "$APP_PID"
