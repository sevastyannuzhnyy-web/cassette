#!/bin/bash
# Сборка для App Store: без загрузки песен из каталогов и сбора денег (условие MOOZIG_STORE) → архив → проверка → [App Store Connect].
#   scripts/deploy-store.sh [--upload]
# Без --upload только собирает и проверяет. Номер сборки и ключ ASC те же, что в deploy-adhoc.sh.
set -euo pipefail
cd "$(dirname "$0")/.."

UPLOAD=0
for a in "$@"; do
  case "$a" in
    --upload) UPLOAD=1 ;;
    *) echo "неизвестный аргумент: $a" >&2; exit 2 ;;
  esac
done

[ -z "$(git status --porcelain)" ] || { echo "дерево грязное, сначала коммит" >&2; exit 1; }

W=/tmp/cassette-store
ASC_KEY=$HOME/.appstoreconnect/private_keys/AuthKey_SQXJ5T9TK8.p8
ASC_KEY_ID=SQXJ5T9TK8
ASC_ISSUER=97b6b6c1-b187-4e9a-914c-7dfd660b2584
# brew-rsync в PATH роняет exportArchive, см. deploy-adhoc.sh.
SYS_PATH=/usr/bin:/bin:/usr/sbin:/sbin
mkdir -p "$W"

echo "== русский"
bash scripts/check-ru.sh

BN=$(( ($(date -u +%s) - $(date -u -j -f "%Y-%m-%d %H:%M:%S" "2026-01-01 00:00:00" +%s)) / 60 ))
VER=$(xcodebuild -project Cassette.xcodeproj -scheme Cassette -showBuildSettings 2>/dev/null | awk '/ MARKETING_VERSION =/{print $3; exit}')
echo "== архив $VER ($BN) из $(git rev-parse --short HEAD)"
rm -rf "$W/Cassette.xcarchive" "$W/asc"
nice xcodebuild -project Cassette.xcodeproj -scheme Cassette -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$W/Cassette.xcarchive" -derivedDataPath "$W/dd" \
  -allowProvisioningUpdates CURRENT_PROJECT_VERSION="$BN" \
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) MOOZIG_STORE' EXCLUDED_SOURCE_FILE_NAMES=supporters.json archive > "$W/archive.log" 2>&1 \
  || { grep -E "error:" "$W/archive.log" | head; exit 1; }

echo "== проверка"
APP="$W/Cassette.xcarchive/Products/Applications/Cassette.app"
# Байтами, а не strings: он не видит кириллицу. Короткий путь API компилятор прячет в код,
# поэтому ловятся и имена типов: они остаются в бинарнике всегда.
for word in Яндекс яндекс get/api/v1 SongFetch CatalogSearch CatalogTrack ko-fi; do
  if hits=$(LC_ALL=C grep -raFl -- "$word" "$APP"); then
    echo "в магазинной сборке осталось «$word»:" >&2; echo "$hits" >&2; exit 1
  fi
done
# Проверка сама жива: имя, которое в приложении есть точно, находится тем же способом.
LC_ALL=C grep -aqF -- WaveModel "$APP/Cassette" || { echo "проверка строк не видит бинарник" >&2; exit 1; }
for bundle in "$APP" "$APP"/PlugIns/*.appex; do
  [ -f "$bundle/PrivacyInfo.xcprivacy" ] || { echo "нет PrivacyInfo.xcprivacy: $bundle" >&2; exit 1; }
done

if [ "$UPLOAD" = 1 ]; then
  echo "== App Store Connect"
  PATH=$SYS_PATH xcodebuild -exportArchive -archivePath "$W/Cassette.xcarchive" -exportPath "$W/asc" \
    -exportOptionsPlist scripts/export/AppStoreConnect.plist -allowProvisioningUpdates \
    -authenticationKeyPath "$ASC_KEY" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER" \
    > "$W/upload.log" 2>&1 || { grep -E "error" "$W/upload.log" | head; exit 1; }
  echo "готово: $VER ($BN) в App Store Connect"
else
  echo "готово: $VER ($BN), архив $W/Cassette.xcarchive (не выгружен)"
fi
