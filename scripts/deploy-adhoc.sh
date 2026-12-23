#!/bin/bash
# Сборка для iPhone Севы: проверки → Release-архив → ad-hoc IPA на media (:8444) [→ TestFlight].
#   scripts/deploy-adhoc.sh [--testflight] [--skip-layout]
# Номер сборки = минуты с 2026-01-01 UTC. Нужны: чистое дерево, ssh media, ключ ASC (подпись ad-hoc и --testflight).
set -euo pipefail
cd "$(dirname "$0")/.."

TESTFLIGHT=0; SKIP_LAYOUT=0
for a in "$@"; do
  case "$a" in
    --testflight) TESTFLIGHT=1 ;;
    --skip-layout) SKIP_LAYOUT=1 ;;
    *) echo "неизвестный аргумент: $a" >&2; exit 2 ;;
  esac
done

[ -z "$(git status --porcelain)" ] || { echo "дерево грязное, сначала коммит" >&2; exit 1; }

W=/tmp/cassette-deploy
HOST=media
DL='~/cassette-dl'
# Адрес раздачи и UDID телефона лежат в конфиге клона: репозиторий публичный.
URL=$(git config moozig.downloadUrl)
UDID_SEVA=$(git config moozig.deviceUdid)
ASC_KEY=$HOME/.appstoreconnect/private_keys/AuthKey_SQXJ5T9TK8.p8
ASC_KEY_ID=SQXJ5T9TK8
ASC_ISSUER=97b6b6c1-b187-4e9a-914c-7dfd660b2584
# /usr/bin/rsync внутри exportArchive зовёт rsync из PATH; brew-rsync 3.5 не знает -E и роняет экспорт.
SYS_PATH=/usr/bin:/bin:/usr/sbin:/sbin
mkdir -p "$W"

echo "== русский"
bash scripts/check-ru.sh

if [ "$SKIP_LAYOUT" = 0 ]; then
  if [ -x scripts/layout-check.sh ]; then
    echo "== вёрстка iPhone"
    scripts/layout-check.sh
  else
    echo "scripts/layout-check.sh нет: проверку вёрстки пропустить можно только явно (--skip-layout)" >&2; exit 1
  fi
fi

BN=$(( ($(date -u +%s) - $(date -u -j -f "%Y-%m-%d %H:%M:%S" "2026-01-01 00:00:00" +%s)) / 60 ))
VER=$(xcodebuild -project Cassette.xcodeproj -scheme Cassette -showBuildSettings 2>/dev/null | awk '/ MARKETING_VERSION =/{print $3; exit}')
echo "== архив $VER ($BN) из $(git rev-parse --short HEAD)"
rm -rf "$W/Cassette.xcarchive" "$W/adhoc" "$W/asc"
nice xcodebuild -project Cassette.xcodeproj -scheme Cassette -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$W/Cassette.xcarchive" -derivedDataPath "$W/dd" \
  -allowProvisioningUpdates CURRENT_PROJECT_VERSION="$BN" archive > "$W/archive.log" 2>&1 \
  || { grep -E "error:" "$W/archive.log" | head; exit 1; }

echo "== ad-hoc"
# Ключ ASC: без аккаунта в Xcode и сертификата iOS Distribution в связке подписывает облако.
PATH=$SYS_PATH xcodebuild -exportArchive -archivePath "$W/Cassette.xcarchive" -exportPath "$W/adhoc" \
  -exportOptionsPlist scripts/export/AdHoc.plist -allowProvisioningUpdates \
  -authenticationKeyPath "$ASC_KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER" \
  > "$W/export.log" 2>&1 \
  || { grep -E "error" "$W/export.log" | head; exit 1; }
IPA="$W/adhoc/Cassette.ipa"
X=$(mktemp -d)
unzip -q "$IPA" -d "$X"
GOT=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$X/Payload/Cassette.app/Info.plist")
security cms -D -i "$X/Payload/Cassette.app/embedded.mobileprovision" 2>/dev/null | grep -q "$UDID_SEVA" \
  || { echo "в профиле нет iPhone Севы" >&2; rm -rf "$X"; exit 1; }
rm -rf "$X"
[ "$GOT" = "$BN" ] || { echo "в IPA сборка $GOT, ждали $BN" >&2; exit 1; }

echo "== выкладка на $URL"
scp -q "$IPA" "$HOST:$DL/Cassette.ipa.new"
ssh "$HOST" "cd $DL && mv Cassette.ipa.new Cassette.ipa \
  && sed -i -E 's/[0-9]+\.[0-9]+\.[0-9]+ \([0-9]+\)/$VER ($BN)/' index.html \
  && sed -i -E 's|(<key>bundle-version</key><string>)[^<]*|\1$VER|' manifest.plist"
L=$(shasum -a 256 "$IPA" | cut -d' ' -f1)
R=$(ssh "$HOST" "sha256sum $DL/Cassette.ipa" | cut -d' ' -f1)
[ "$L" = "$R" ] || { echo "sha не совпал" >&2; exit 1; }
curl -fsS "$URL/" | grep -q "$VER ($BN)" || { echo "страница не показывает $VER ($BN)" >&2; exit 1; }

if [ "$TESTFLIGHT" = 1 ]; then
  echo "== TestFlight"
  PATH=$SYS_PATH xcodebuild -exportArchive -archivePath "$W/Cassette.xcarchive" -exportPath "$W/asc" \
    -exportOptionsPlist scripts/export/AppStoreConnect.plist -allowProvisioningUpdates \
    -authenticationKeyPath "$ASC_KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER" \
    > "$W/upload.log" 2>&1 || { grep -E "error" "$W/upload.log" | head; exit 1; }
fi

echo "готово: $VER ($BN) на $URL"
