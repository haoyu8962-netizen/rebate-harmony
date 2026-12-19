#!/bin/bash
# 从独立的 ASCII 临时镜像生成未签名调试包，不改正式客户端工程，不共用签名和私有材料。
set -eu
umask 077
SRC="$(cd "$(dirname "$0")" && pwd -P)"
TOOLS="$(cd "$SRC/.." && pwd -P)"
MODE="${1:-plain}"
case "$MODE" in plain|sdk-check) ;; *) echo 'Use plain or sdk-check' >&2; exit 2;; esac
DEVECO_HOME="/Applications/DevEco-Studio.app/Contents"
export DEVECO_SDK_HOME="$DEVECO_HOME/sdk"
export JAVA_HOME="$DEVECO_HOME/jbr/Contents/Home"
export PATH="$JAVA_HOME/bin:$DEVECO_HOME/tools/node/bin:$PATH"
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
BASE="$HOME/couli-build/hm09-probe"
mkdir -p "$BASE"
DIR="$(mktemp -d "$BASE/$MODE-XXXXXXXX")"
echo "Probe mirror $DIR"
rsync -a --exclude 'oh_modules' --exclude 'build' --exclude '.hvigor' --exclude 'vendor-source' \
  --exclude 'local.properties' --exclude '*.p12' --exclude '*.p7b' --exclude 'vendor' "$SRC/" "$DIR/"
cd "$DIR"
if [ "$MODE" = sdk-check ]; then
  SDK_DIR="$HOME/couli-private/baichuan-sdk/harmony/1.0.1"
  ARCHIVE=alibc-default-1.0.1.tgz
  HASH="$(awk -v name="$ARCHIVE" '$2 == name && length($1)==64 { print $1 }' "$TOOLS/vendor/baichuan-harmony-1.0.1.sha256")"
  [ -n "$HASH" ] && [ -f "$SDK_DIR/$ARCHIVE" ] || exit 2
  mkdir vendor
  cp "$SDK_DIR/$ARCHIVE" vendor/
  [ "$HASH" = "$(shasum -a 256 "vendor/$ARCHIVE" | awk '{print $1}')" ] || exit 2
  cp "$SRC/vendor-source/PrivacyGate.ets" entry/src/main/ets/PrivacyGate.ets
  node - "$ARCHIVE" <<'JS'
const fs = require('fs')
const file = 'entry/oh-package.json5'
const pkg = JSON.parse(fs.readFileSync(file, 'utf8'))
pkg.dependencies['@ohos/alibc'] = 'file:../vendor/' + process.argv[2]
fs.writeFileSync(file, JSON.stringify(pkg, null, 2))
JS
  "$DEVECO_HOME/tools/ohpm/bin/ohpm" install --all
fi
"$DEVECO_HOME/tools/hvigor/bin/hvigorw" --mode module -p product=default -p buildMode=debug assembleHap --no-daemon
HAP="$DIR/entry/build/default/outputs/default/entry-default-unsigned.hap"
[ -s "$HAP" ]
unzip -tq "$HAP"
echo "Probe $MODE HAP $HAP"
