# Chromium ARM64 for Lenovo Y900 (TB522FU / Qualcomm SM8750)

Fork branch: [`KIDult2226/chromium`](https://github.com/KIDult2226/chromium) ·
Directory: `y900/` · Upstream: `chromium/chromium`

A reproducible Chromium **159.0.8154.58** arm64 Linux build for the Lenovo Y900
tablet (TB522FU, Qualcomm **SM8750 Oryon**, Adreno 830), cross-compiled from an
x86_64 host, with:

- **VA-API hardware decode enabled on arm64** (`use_vaapi = true`) — upstream
  Chromium allows this since commit `f7b4e792` (March 2026), and Chromium 159
  can build VA-API and V4L2 together (`use_v4l2_codec = true`, commit
  `8c1f6280`). Runtime default is VA-API; `PreferV4L2VideoAcceleration` switches
  to Chromium's native V4L2 stateful decoder (`/dev/video15` qcom-iris).
- **AV1 HW decoder compiled in** (`use_av1_hw_decoder = true`).
- **Chrome codecs** (`ffmpeg_branding = "Chrome"`, `proprietary_codecs = true`,
  Widevine enabled; no Google API keys baked in).
- **Performance**: official release build with bundled **PGO profile** +
  **ThinLTO** (`thin_lto_enable_optimizations = true`), **V8 pointer
  compression** forced on (critical on Oryon; see Node issue #67150),
  **`-mcpu=oryon-1`** applied to arm64 target code via a small GN patch
  (enables inline LSE atomics, dotprod, i8mm, bf16, Oryon scheduling; no SVE),
  and Chromium's default arm64 PAC/BTI branch protection.
- **ARM64 ≠ AVX-512**: AVX-512 is an x86 instruction set. The "Chromium Clang
  AVX-512" builds (RobRich999/Chromium_Clang, Thorium, etc.) are x86-64 only
  and cannot apply here. The arm64 equivalents are NEON/ASIMD, dotprod, i8mm,
  bf16, LSE, PAC/BTI, optional SVE (SM8750 has **no SVE/SME**), PGO/ThinLTO,
  and `-mcpu=oryon-1`. See [`RESEARCH.md`](RESEARCH.md) for the full survey.

## Target device facts (measured on Y900)

| Item | Value |
|---|---|
| Board | `lenovo,y900` / `qcom,sm8750` (TB522FU) |
| CPU | 8× Oryon (2 prime + 6 performance), 4.09 GHz max; flags include `atomics`, `asimddp`, `i8mm`, `bf16`, `aes/sha*`, `paca/pacg`, `bti`, no `sve` |
| GPU | Adreno 830 (`Turnip Adreno (TM) 830`, Mesa 27.0.0-devel) |
| RAM / disk | 13 GiB RAM, ~378 GiB free on `/` |
| Video codec | `qcom-iris` (`/dev/video15` decoder, `/dev/video16` encoder) |
| VA-API driver | `qcom-va-driver 1.2.0-1` (`/usr/lib/dri/qcom_drv_video.so`, `msm_drv_video.so`) |
| `vainfo` | H264, HEVC Main/Main10, VP9 Profile0/2, AV1 Profile0 (VLD); H264/HEVC encode |
| Kernel / OS | 7.3.0-tb522fu-loom9, Arch Linux ARM, niri Wayland |

Note: `sm8750-video-accel` documents that AV1 VA-API decoding on Iris is not
fully working yet even though the profile is advertised; H.264/HEVC/VP9 are
the reliable VA-API paths. The build also includes native V4L2 stateful decode
as a fallback.

## Building

### GitHub Actions (recommended — no local build resources needed)

The workflow [`.github/workflows/y900-build.yml`](../.github/workflows/y900-build.yml)
cross-builds on a GitHub-hosted `ubuntu-24.04` runner (4 vCPU, 16 GB RAM,
150 GB SSD) and uploads the packaged runtime as the artifact
`chromium-y900-159.0.8154.58-arm64`.

- Trigger: **Actions → Chromium arm64 for Y900 → Run workflow** on branch
  `y900-arm64`, or push a change under `y900/`.
- `thin_lto` input defaults to `false`: the 4 vCPU runner has a 6-hour job
  limit and PGO already applies (`-fprofile-use=...profdata`, `chrome_pgo_phase=2`).
  Set `thin_lto: true` on a faster/larger runner if you want the full
  ThinLTO link.
- The workflow does not checkout the huge Chromium history; it fetches only
  the small `y900/` files from `raw.githubusercontent.com`, then downloads the
  official Chromium 159.0.8154.58 tarball.

### Local / self-hosted build

Host requirements: x86_64 Linux, ~80 GiB free disk, ≥16 GiB RAM (32 GiB
recommended), `python3`, `curl`, `xz`, `patch`, `java`, `go`, `bsdtar`, and
kernel UAPI headers (`/usr/include/linux`, Linux ≥6.5 for V4L2 AV1 controls —
the script copies them over the Bullseye sysroot headers).

```bash
# 1. Fetch this branch (or just the y900/ directory from the fork)
git clone --filter=blob:none --no-checkout --branch y900-arm64 \
    https://github.com/KIDult2226/chromium.git chromium-y900-fork
cd chromium-y900-fork
git sparse-checkout init --cone
git sparse-checkout set y900
git checkout y900-arm64

# 2. Run the build (default WORK=$HOME/chromium-y900)
JOBS=$(nproc) y900/scripts/build-y900-arm64.sh
```

The script:
1. downloads `chromium-159.0.8154.58-lite.tar.xz` (SHA-256 verified) and
   extracts it (~8.5 GiB source);
2. fetches the toolchain pinned by Chromium's `DEPS` for an x64 host
   (`third_party/llvm-build`, `rust-toolchain`, `llvm-libclang`, `node`,
   `typescript`) and both Debian Bullseye sysroots (`amd64` host + `arm64`
   target) via `scripts/fetch-deps.py`;
3. applies the four patches under `patches/`;
4. refreshes the V4L2 UAPI headers in both sysroots;
5. writes `args.gn` (see [`args.gn`](args.gn)) and runs `gn gen` + `ninja`.

Output: `<WORK>/src/chromium-159.0.8154.58/out/Release/chrome`.

Package for the tablet:

```bash
y900/scripts/package-y900.sh
# -> <WORK>/chromium-y900-159.0.8154.58-arm64.tar.gz
```

Then on the Y900 extract under `~/.local/opt/` and copy `configs/chromium-flags.conf`
to `~/.config/chromium-y900-flags.conf` (or use `configs/chromium-flags-v4l2.conf`
to test the V4L2 fallback). Run `~/.local/opt/chromium-y900/chromium-y900`.
Without a root-owned setuid `chrome-sandbox`, either run with `--no-sandbox`
(not for daily browsing) or enable unprivileged user namespaces.

## Runtime flags

`configs/chromium-flags.conf` (VA-API default):

```text
--enable-features=AcceleratedVideoDecoder,AcceleratedVideoDecodeLinuxGL,VaapiIgnoreDriverChecks
--ignore-gpu-blocklist
--enable-gpu-rasterization
--enable-zero-copy
--ozone-platform-hint=auto
```

- `AcceleratedVideoDecoder` is the `kAcceleratedVideoDecodeLinux` feature; it
  defaults to enabled when Chromium is built with `use_vaapi=true`.
- `VaapiIgnoreDriverChecks` is only queried on the **Vulkan** GPU path (Chromium
  rejects non-Intel Vulkan vendors without it); on the GL/EGL path
  `AcceleratedVideoDecodeLinuxGL` (default enabled) is sufficient.
- `PreferV4L2VideoAcceleration` (in `chromium-flags-v4l2.conf`) switches the
  active Linux decoder from VA-API to native V4L2 stateful when both are built.

## Verification

Check `chrome://gpu` → "Video Acceleration Information" and
`chrome://media-internals` → `video_decoder` should report `VaapiVideoDecoder`
(VA-API path) or `V4L2VideoDecoder` (V4L2 fallback), and `kIsPlatformVideoDecoder: true`.
`vainfo` on the device enumerates the driver.

Verification results for this build are appended below once the on-device test
completes.

## Patches and provenance

| Patch | Purpose | Source |
|---|---|---|
| `0001-linux-arm64-allow-mcpu-tuning.patch` | Adds `linux_arm64_mcpu` GN arg; passes `-mcpu=$linux_arm64_mcpu` to arm64 Linux target cflags | This repo |
| `0002-hermetic-python.patch` | Use system `python3` instead of missing hermetic CPython in the lite tarball | [omarchy-pkgs](https://github.com/omacom/omarchy-pkgs/tree/master/pkgbuilds/chromium) (MIT) / [ungoogled-chromium PR #3946](https://github.com/ungoogled-software/ungoogled-chromium/pull/3946) |
| `0003-revert-gn-check-includes.patch` | Revert `.gn` generated-include check changes for this tarball build | omarchy-pkgs (MIT) |
| `0004-blink-bindings-workers.patch` | Cap Blink bindings worker pool at 8 to avoid memory blowups during parallel ninja generation | omarchy-pkgs (MIT) |

`scripts/fetch-deps.py` is copied from omarchy-pkgs (MIT, commit `d5ee36ef`)
and credited in `RESEARCH.md`.

The Chromium source itself remains under its BSD-3-Clause license; files added
under `y900/` are offered under the MIT license (see `LICENSE`).
