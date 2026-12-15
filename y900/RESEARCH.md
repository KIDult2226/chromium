# ARM64 Chromium performance + VA-API research (surveyed 2026-12-15)

This file records what was searched on the web, which findings were applied in
this build, and which were deliberately rejected or deferred. Hardware target:
Lenovo Y900 / TB522FU (`lenovo,y900`, `qcom,sm8750`, 8× Oryon, Adreno 830).

## 1. VA-API hardware decode on arm64 Linux

- Chromium issue **492143861** — "Enable VA-API hardware video decode on arm64
  Linux" (Mar 2026): `media/gpu/args.gni` restricted `use_vaapi` to x86/x64;
  adding `target_cpu == "arm64"` was accepted.
  <https://issues.chromium.org/issues/492143861>
  - Fixed by commit `f7b4e792260e260e9a689a6b966d8fc9eb51a600`
    ("media: Allow VA-API on arm64/aarch64").
  - Present in Chromium 159: `media/gpu/args.gni` line 19 includes
    `target_cpu == "arm64"`. **No VA-API arm64 source patch is needed** for
    159; `use_vaapi = true` enables it.
- Commit `8c1f628030183bcf5874245f6c15cbe28ca80036` — "media: make enable of
  v4l2/vaapi on linux possible": removes the mutual exclusion of
  `use_v4l2_codec` and `use_vaapi`; `media/base/decoder.cc` selects with
  `kPreferV4L2VideoAcceleration`. Chromium 159 has this; we build **both**
  backends.
  <https://chromium.googlesource.com/chromium/src/+/8c1f628030183bcf5874245f6c15cbe28ca80036>
- Runtime selection in `media/mojo/services/gpu_mojo_media_client_linux.cc`:
  - GL/EGL path: VA-API is allowed when `AcceleratedVideoDecodeLinuxGL`
    (default enabled) is on; no vendor allowlist.
  - Vulkan path: non-Intel vendors (Qualcomm `0x5143`) are rejected unless
    `VaapiIgnoreDriverChecks` is enabled; we add it to the flags config.
  - `use_vaapi` makes `AcceleratedVideoDecoder` default enabled; no flag
    strictly required on GL, but kept explicit.
- **Snapdragon/Omarchy context**: Omarchy issue #21275 (Dec 2026) found that
  Snapdragon X1 Linux had no VA-API driver, so Arch Linux ARM's Chromium built
  with `use_v4l2_codec=true, use_vaapi=false` was the only browser reaching
  the video block; Chromium 158+ can build both and choose via
  `PreferV4L2VideoAcceleration`. <https://github.com/omacom/omarchy/issues/21275>
  Y900 differs: `qcom-va-driver 1.2.0` / `vainfo` advertises H264, HEVC,
  VP9 and AV1 VLD through Iris, so VA-API is usable — but we keep V4L2 built
  as fallback.
- **Qualcomm Iris VA-API**: `qcom-va-driver` / `libva-v4l2` from Radxa,
  packaged for SM8750 by `code002-2/sm8750-video-accel`. It translates VA-API
  to the kernel's stateful V4L2 M2M decoder (`qcom-iris`, `/dev/video15`).
  Docs warn AV1 VA-API submit is unfinished; H.264/HEVC Main10/VP9 are the
  working paths. <https://github.com/code002-2/sm8750-video-accel>
  <https://github.com/radxa-pkg/qcom-va-driver>

## 2. Cross-compiling Chromium arm64 Linux from x86_64

- Official docs: `docs/linux/chromium_arm.md` recommends cross-compiling from
  x86_64; Chromium's prebuilt toolchain is x64-host-only.
- **omarchy-pkgs Chromium PKGBUILD** for the exact same version
  `159.0.8154.58` documents a working x86_64 → aarch64 cross build using the
  official lite tarball:
  <https://github.com/omacom/omarchy-pkgs/tree/master/pkgbuilds/chromium>
  - Fetches missing DEPS artifacts (pinned llvm-build clang 24, Rust toolchain,
    libclang, node, TypeScript, amd64 + arm64 Debian Bullseye sysroots) with
    `fetch-deps.py` (ours copied from commit `d5ee36ef`).
  - Replaces hermetic Python with system `python3` (tarball omits CPython);
    uses bundled devtools esbuild binary already present in the lite tarball.
  - Refreshes sysroot `linux/{media,v4l2-common,v4l2-controls,videodev2}.h`
    from the modern host kernel because Bullseye UAPI headers lack AV1 V4L2
    controls required by `use_v4l2_codec=true + use_av1_hw_decoder=true`.
  - `is_official_build=true` enables Chromium's bundled Linux PGO profile
    (`chrome_pgo_phase=2`) and ThinLTO; tarball ships the 316 MB
    `chrome/build/pgo_profiles/...profdata`.
- Arch Linux ARM's Chromium PKGBUILD is a native aarch64 build using system
  clang/Rust and system libraries, `use_vaapi=false, use_v4l2_codec=true`;
  useful reference for arm64 flags but not a cross-build recipe.
  <https://github.com/archlinuxarm/PKGBUILDs/blob/master/extra/chromium/PKGBUILD>

## 3. ARM64 performance options evaluated

| Option | Verdict | Evidence / notes |
|---|---|---|
| PGO profile (`chrome_pgo_phase=2`, bundled Linux profile) | **Applied** (default with `is_official_build=true`) | Chromium 159 ships one `chrome/build/linux.pgo.txt` profile for Linux; verified `-fprofile-use=...profdata` in ninja. |
| ThinLTO + max LTO opt (`use_thin_lto=true`, `thin_lto_enable_optimizations=true`) | **Applied** (defaults for official Linux) | `build/config/compiler/compiler.gni`; `-flto=thin` present. |
| V8 pointer compression (`v8_enable_pointer_compression=true`) | **Applied explicitly** (already default on arm64) | Node issue #67150 (Oct–Dec 2026): official linux-arm64 Node (pointer compression off) runs **2.7–4× slower** on Oryon than a pointer-compression build; Chromium 156 arm64 tested fast (46.7 runs/s). Chromium arm64 default is on; forced explicit. <https://github.com/nodejs/node/issues/67150> |
| `-mcpu=oryon-1` | **Applied** via GN patch `linux_arm64_mcpu` | Clang 23/24 supports `oryon-1`; feature macro set is a subset of Y900 `/proc/cpuinfo` (atomics/LSE, dotprod, i8mm (`MATMUL_INT8`), bf16, aes/sha/sm3/sm4, pac/bti, frint/jcvt/fcma); **no SVE** (verified SVE compile fails; device has no `sve` flag). Compiling an atomic op with `-mcpu=oryon-1` emits inline `ldaddal` instead of outline-atomic helper calls. Per-file `-march=...` in libyuv/libvpx still overrides arch for SVE/dotprod/i8mm files; accepted by clang. |
| PAC/BTI branch protection | Kept default (`arm_control_flow_integrity="standard"`) | Chromium default on arm64 Linux, `-mbranch-protection=standard` verified in ninja. Disabling (`"none"`) might save tiny cycles but loses CFI hardening; not worth it for a daily browser. |
| `-mno-outline` | Kept default | Chromium adds it on arm64 clang; ThinLTO link also passes `-enable-machine-outliner=never`. |
| ARM libs runtime dispatch (libyuv/libvpx SVE/SVE2/dotprod/i8mm) | Kept default | `libyuv_use_sve=true` on arm64; libvpx builds neon_dotprod, neon_i8mm, sve, sve2 source sets with per-file `-march` and runtime CPU detection. No extra patch needed. |
| AVX-512 / "Chromium Clang AVX512" | **Not applicable** | x86-only instruction set; projects like RobRich999/Chromium_Clang, Thorium, and Chinese "Chromium-Clang" builds use `-march`/AVX patches for x86-64 CPUs. On ARM64 the analogue is NEON/SVE/dotprod/i8mm/LSE + CPU tuning (`-mcpu=oryon-1`), not AVX flags. |
| BOLT post-link optimization | Deferred | Chromium docs/blogs show BOLT on top of PGO/LTO (x86; AArch64 support exists in LLVM). Needs training run on Y900 + matching LLVM BOLT version; large extra step, not in first build. <https://aaupov.github.io/blog/2022/11/12/bolt-chromium> |
| Custom PGO profile measured on Y900 | Deferred | Would need instrumented build + representative workload on device; bundled Chrome Linux PGO profile is already used. |
| MLGO inliner | Not applicable | Chromium's `use_ml_inliner` asserts `is_android && host_os=="linux"`; Linux desktop not supported. |
| `arm_control_flow_integrity="none"` | Rejected | Small potential gain, reduces security; keep standard. |
| Omarchy Skia Graphite/Dawn Vulkan/perf patches | Deferred / omitted | Several target Apple Silicon/NVIDIA Wayland and headless readback; not needed for a first stable Y900 build. Could be evaluated after baseline GPU profiling. |
| `use_allocator_shim`, PartitionAlloc, `disable_fieldtrial_testing_config`, `symbol_level=0` | Applied | Standard official release/desktop settings, less DCHECK/field-trial overhead, smaller/faster binary. |

## 4. Y900-specific build flags used (see `args.gn`)

```gn
is_official_build = true
target_cpu = "arm64"
chrome_pgo_phase = 2
use_thin_lto = true
thin_lto_enable_optimizations = true
linux_arm64_mcpu = "oryon-1"
v8_enable_pointer_compression = true
use_vaapi = true
use_v4l2_codec = true
use_av1_hw_decoder = true
ffmpeg_branding = "Chrome"
proprietary_codecs = true
```

## 5. Other references

- Chromium PGO docs: <https://chromium.googlesource.com/chromium/src.git/+/HEAD/docs/pgo.md>
- Chromium VA-API docs: <https://chromium.googlesource.com/chromium/src/+/main/docs/gpu/vaapi.md>
- Native arm64 build notes (system toolchain caveats, not used here):
  <https://github.com/jasonrandrews/build-chromium-linux-arm64>
- ArchWiki hardware video acceleration: <https://wiki.archlinux.org/title/Hardware_video_acceleration>
- Mesa Iris/V4L2 stateful VA-API driver: <https://github.com/radxa-pkg/libva-v4l2>
