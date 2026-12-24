#!/bin/zsh
# dist/lowbluebattery.app을 만들고 서명한다.
# 위젯은 팀 서명이 있어야 앱과 데이터를 공유할 수 있다. 다른 인증서를 쓰려면 SIGN_IDENTITY를 지정한다.
set -euo pipefail
cd "${0:A:h}"

IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)}"
[[ -n "$IDENTITY" ]] || { echo "서명 인증서를 찾지 못했습니다. SIGN_IDENTITY를 지정하세요." >&2; exit 1; }
TEAM="$(security find-certificate -c "$IDENTITY" -p | openssl x509 -noout -subject -nameopt sep_multiline | sed -n 's/^ *OU *= *//p' | head -1)"
[[ -n "$TEAM" ]] || { echo "인증서에서 팀 ID를 읽지 못했습니다." >&2; exit 1; }
GROUP="$TEAM.com.lowbluebattery"

swift build -c release
BIN="$(swift build -c release --show-bin-path)"
WORK=.build/bundle
APP="$WORK/lowbluebattery.app"
EXT="$APP/Contents/PlugIns/lowbluebatteryWidget.appex"
rm -rf "$WORK"
mkdir -p "$APP/Contents/MacOS" "$EXT/Contents/MacOS"
cp "$BIN/lowbluebattery" "$APP/Contents/MacOS/"
cp "$BIN/lowbluebatteryWidget" "$EXT/Contents/MacOS/"
sed "s/__GROUP__/$GROUP/" Support/App-Info.plist > "$APP/Contents/Info.plist"
sed "s/__GROUP__/$GROUP/" Support/Widget-Info.plist > "$EXT/Contents/Info.plist"
sed "s/__GROUP__/$GROUP/" Support/App.entitlements > "$WORK/App.entitlements"
sed "s/__GROUP__/$GROUP/" Support/Widget.entitlements > "$WORK/Widget.entitlements"

codesign --force --options runtime --timestamp=none --sign "$IDENTITY" --entitlements "$WORK/Widget.entitlements" "$EXT"
codesign --force --options runtime --timestamp=none --sign "$IDENTITY" --entitlements "$WORK/App.entitlements" "$APP"
codesign --verify --deep --strict "$APP"
mkdir -p dist
rm -rf dist/lowbluebattery.app
mv "$APP" dist/
echo "완료: dist/lowbluebattery.app"
