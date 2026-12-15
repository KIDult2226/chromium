#!/usr/bin/env bash
# Package the runtime files of a completed Chromium arm64 build into a tarball
# that can be extracted under ~/.local/opt/chromium-y900 on the Y900.
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
Y900_DIR=$(cd -- "$SCRIPT_DIR/.." && pwd)
WORK=${WORK:-${Y900_WORK:-$HOME/chromium-y900}}
VERSION=159.0.8154.58
OUT=${OUT:-Release}
SRC="$WORK/src/chromium-$VERSION"
BUILT="$SRC/out/$OUT"
STAGE="$WORK/stage/chromium-y900"
TARBALL="$WORK/chromium-y900-${VERSION}-arm64.tar.gz"

[ -x "$BUILT/chrome" ] || { echo "error: $BUILT/chrome not built yet" >&2; exit 1; }

rm -rf "$STAGE"
mkdir -p "$STAGE/locales"

install -m755 "$BUILT/chrome" "$STAGE/chromium"
install -m755 "$Y900_DIR/configs/chromium-y900" "$STAGE/chromium-y900"
for f in chrome_sandbox chrome_crashpad_handler chrome_100_percent.pak \
         chrome_200_percent.pak resources.pak icudtl.dat v8_context_snapshot.bin \
         libEGL.so libGLESv2.so libvk_swiftshader.so libvulkan.so.1 \
         vk_swiftshader_icd.json; do
    [ -e "$BUILT/$f" ] && install -m755 "$BUILT/$f" "$STAGE/$f"
done
[ -d "$BUILT/locales" ] && cp -a "$BUILT/locales/." "$STAGE/locales/"
[ -f "$STAGE/chrome_sandbox" ] && chmod 4755 "$STAGE/chrome_sandbox" || true

tar -C "$WORK/stage" -czf "$TARBALL" chromium-y900
sha256sum "$TARBALL"
echo "packaged: $TARBALL"
