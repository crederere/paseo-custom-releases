#!/bin/bash
# Paseo Custom (crederere) for Mac: install or reinstall the latest round.
#
#   curl -fsSL https://raw.githubusercontent.com/crederere/paseo-custom-releases/main/install-mac.sh | bash
#
# Reads the latest release's feed.json, downloads the zip for this Mac's CPU, checks its
# SHA-512 against the feed, and puts Paseo.app in /Applications (~/Applications when this
# account cannot write there). From then on the app updates itself. Nothing downloaded by
# curl carries a quarantine flag, so macOS does not ask about an unidentified developer.
# Canonical copy: paseo-custom-pipeline/mac/install-mac.sh.
set -euo pipefail

REPO="${PASEO_CUSTOM_RELEASE_REPO:-crederere/paseo-custom-releases}"
say() { printf '%s\n' "$*"; }
fail() { say "설치 실패: $*"; exit 1; }

case "$(uname -m)" in
  arm64) ARCH=arm64 ;;
  x86_64) ARCH=x64 ;;
  *) fail "지원하지 않는 CPU ($(uname -m))" ;;
esac
# A Terminal running under Rosetta reports x86_64 on Apple silicon.
if [ "$ARCH" = x64 ] && [ "$(sysctl -n sysctl.proc_translated 2>/dev/null || echo 0)" = 1 ]; then
  ARCH=arm64
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

say "Paseo Custom 최신 판을 찾는 중 ($ARCH)…"
curl -fsSL "https://github.com/$REPO/releases/latest/download/feed.json" -o "$TMP/feed.json" ||
  fail "목록(feed.json)을 받지 못했습니다. 인터넷 연결을 확인하세요."
field() { plutil -extract "mac.$ARCH.$1" raw -o - "$TMP/feed.json" 2>/dev/null; }
FILE="$(field file)" || fail "이 맥($ARCH)용 판이 아직 없습니다."
ROUND="$(field round)" || fail "목록의 회차를 읽지 못했습니다."
SHA512="$(field sha512)" || fail "목록의 확인값을 읽지 못했습니다."
VERSION="$(plutil -extract version raw -o - "$TMP/feed.json")"
case "$FILE" in *.zip) ;; *) fail "목록의 파일 이름이 이상합니다 ($FILE)." ;; esac
case "$FILE" in */* | .*) fail "목록의 파일 이름이 이상합니다 ($FILE)." ;; esac

say "받는 중: $VERSION-r$ROUND"
curl -fL --progress-bar "https://github.com/$REPO/releases/download/r$ROUND/$FILE" -o "$TMP/$FILE" ||
  fail "파일을 받지 못했습니다."
GOT="$(openssl dgst -sha512 -binary "$TMP/$FILE" | base64 | tr -d '\n')"
[ "$GOT" = "$SHA512" ] || fail "받은 파일이 목록과 다릅니다 (SHA-512). 다시 실행해 보세요."

ditto -x -k "$TMP/$FILE" "$TMP/app"
[ -d "$TMP/app/Paseo.app" ] || fail "압축 안에 Paseo.app 이 없습니다."
codesign --verify --deep "$TMP/app/Paseo.app" || fail "앱 서명 확인에 실패했습니다."

DEST=/Applications
if [ ! -w "$DEST" ]; then
  DEST="$HOME/Applications"
  mkdir -p "$DEST"
fi
if pgrep -f "$DEST/Paseo.app/Contents/MacOS/Paseo" > /dev/null 2>&1; then
  say "실행 중인 Paseo 를 닫습니다…"
  osascript -e 'tell application "Paseo" to quit' > /dev/null 2>&1 || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    pgrep -f "$DEST/Paseo.app/Contents/MacOS/Paseo" > /dev/null 2>&1 || break
    sleep 1
  done
fi
if [ -d "$DEST/Paseo.app" ]; then
  mv "$DEST/Paseo.app" "$TMP/old-Paseo.app" || fail "기존 $DEST/Paseo.app 을 옮기지 못했습니다."
fi
if ! mv "$TMP/app/Paseo.app" "$DEST/Paseo.app"; then
  [ -d "$TMP/old-Paseo.app" ] && mv "$TMP/old-Paseo.app" "$DEST/Paseo.app"
  fail "$DEST 에 넣지 못했습니다."
fi
xattr -dr com.apple.quarantine "$DEST/Paseo.app" 2>/dev/null || true
# The official app's updater (Squirrel.Mac) stages its updates here; one left behind would put
# the official build back over this one on the next quit.
rm -rf "$HOME/Library/Caches/sh.paseo.desktop.ShipIt" 2>/dev/null || true

say "설치 완료: $DEST/Paseo.app ($VERSION-r$ROUND)"
say "앞으로는 앱이 스스로 업데이트합니다."
if [ "${PASEO_INSTALL_NO_OPEN:-0}" != 1 ]; then
  open "$DEST/Paseo.app"
fi
