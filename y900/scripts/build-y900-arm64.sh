#!/usr/bin/env bash
# Reproducible x86_64 -> aarch64 cross-build of Chromium 159.0.8154.58 for
# Lenovo Y900 (TB522FU, Qualcomm SM8750 Oryon + Adreno 830).
#
# What this does:
#   1. downloads the official Chromium 159.0.8154.58 "lite" source tarball
#   2. fetches Chromium's pinned x64 clang, Rust, node, TypeScript and both
#      Debian Bullseye sysroots (amd64 host + arm64 target) using fetch-deps.py
#   3. applies the small build patches in ../patches
#   4. refreshes the sysroot V4L2 UAPI headers (Bullseye headers predate AV1
#      V4L2 controls needed by use_v4l2_codec + use_av1_hw_decoder)
#   5. configures and builds with ../args.gn (VA-API + V4L2 + AV1, PGO,
#      ThinLTO, -mcpu=oryon-1, V8 pointer compression)
#
# Requirements on the x86_64 build host:
#   Linux x86_64, >= 80 GiB free disk, >= 16 GiB RAM (32 GiB recommended),
#   python3, curl, xz, patch, java, go, bsdtar (libarchive), and kernel UAPI
#   headers in /usr/include/linux (or KERNEL_HEADERS=...).
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
Y900_DIR=$(cd -- "$SCRIPT_DIR/.." && pwd)

VERSION=159.0.8154.58
TARBALL="chromium-${VERSION}-lite.tar.xz"
TARBALL_URL="https://commondatastorage.googleapis.com/chromium-browser-official/${TARBALL}"
TARBALL_SHA256="14785ef091598166f20dcd3b787f0e945929db56150010febecc5c7fdf5349c6"

WORK=${WORK:-${Y900_WORK:-$HOME/chromium-y900}}
SRC="$WORK/src/chromium-$VERSION"
OUT=${OUT:-Release}
JOBS=${JOBS:-$(nproc)}
KERNEL_HEADERS=${KERNEL_HEADERS:-/usr/include}

# Prefer system Python (conda Python can fail to verify Google's TLS chain).
export PATH="/usr/bin:/bin:/usr/local/bin:$PATH"
PYTHON=${PYTHON:-/usr/bin/python3}

die() { echo "error: $*" >&2; exit 1; }

[ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] ||
    die "this script builds on an x86_64 Linux host (target_cpu=arm64 cross build)"
for tool in curl tar xz patch java go bsdtar "$PYTHON"; do
    command -v "$tool" >/dev/null || die "missing build tool: $tool"
done

mkdir -p "$WORK/src" "$WORK/downloads"

if [ ! -f "$WORK/downloads/$TARBALL" ]; then
    echo "==> Downloading $TARBALL"
    curl -fL --retry 3 -o "$WORK/downloads/$TARBALL.part" "$TARBALL_URL"
    mv "$WORK/downloads/$TARBALL.part" "$WORK/downloads/$TARBALL"
fi
echo "==> Verifying tarball SHA-256"
echo "$TARBALL_SHA256  $WORK/downloads/$TARBALL" | sha256sum -c -

if [ ! -d "$SRC" ]; then
    echo "==> Extracting Chromium source (about 8.5 GiB)"
    tar -xf "$WORK/downloads/$TARBALL" -C "$WORK/src"
fi

echo "==> Fetching Chromium pinned toolchain and arm64 sysroot"
"$PYTHON" "$SCRIPT_DIR/fetch-deps.py" --target-cpu arm64 "$SRC" \
    third_party/llvm-build/Release+Asserts \
    third_party/rust-toolchain \
    third_party/llvm-libclang \
    third_party/node/linux \
    third_party/typescript/linux-amd64/src \
    build/linux/debian_bullseye_amd64-sysroot \
    build/linux/debian_bullseye_arm64-sysroot

echo "==> Applying build patches"
for p in "$Y900_DIR"/patches/*.patch; do
    echo "    $(basename "$p")"
    patch -d "$SRC" -Np1 -i "$p"
done

echo "==> Refreshing V4L2 UAPI headers in both sysroots"
for header in "$KERNEL_HEADERS/linux/videodev2.h" \
              "$KERNEL_HEADERS/linux/v4l2-controls.h" \
              "$KERNEL_HEADERS/linux/v4l2-common.h" \
              "$KERNEL_HEADERS/linux/media.h"; do
    [ -f "$header" ] || die "missing kernel UAPI header: $header"
done
grep -q V4L2_CID_STATELESS_AV1_SEQUENCE "$KERNEL_HEADERS/linux/v4l2-controls.h" ||
    die "$KERNEL_HEADERS/linux/v4l2-controls.h is too old (no V4L2 AV1 controls)"
for sysroot in debian_bullseye_amd64-sysroot debian_bullseye_arm64-sysroot; do
    install -m644 -t "$SRC/build/linux/$sysroot/usr/include/linux" \
        "$KERNEL_HEADERS/linux/"{media,v4l2-common,v4l2-controls,videodev2}.h
done

echo "==> Staging host java/go tools expected by Chromium"
mkdir -p "$SRC/third_party/jdk/current/bin" \
         "$SRC/third_party/dawn/tools/golang/linux-amd64/bin"
ln -sf "$(command -v java)" "$SRC/third_party/jdk/current/bin/java"
ln -sf "$(command -v go)" "$SRC/third_party/dawn/tools/golang/linux-amd64/bin/go"

mkdir -p "$SRC/out/$OUT"
cp "$Y900_DIR/args.gn" "$SRC/out/$OUT/args.gn"

echo "==> Generating GN files"
"$SRC/buildtools/linux64/gn" gen "$SRC/out/$OUT"

echo "==> Building chrome and chrome_sandbox with $JOBS jobs"
nice -n 5 ninja -C "$SRC/out/$OUT" -j "$JOBS" chrome chrome_sandbox

echo "==> Done"
echo "    source: $SRC"
echo "    output: $SRC/out/$OUT/chrome"
echo "    package with: $SCRIPT_DIR/package-y900.sh"
