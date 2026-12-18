> [!IMPORTANT]
> **Y900 / 8E (SM8750) fork modifications** — maintained by [KIDult2226](https://github.com/KIDult2226) · part of the [Y900 / TB522FU Linux porting hub](https://github.com/KIDult2226/y900-porting).
>
> **通用 / Universal**
> - Reproducible Chromium 159 cross-build scripts, GN args, patches and packaging scripts in `y900/`.
>
> **Y900 / 8E (SM8750) 专用 / specific**
> - Y900 SM8750 Oryon arm64 build: VA-API + V4L2 + AV1 hardware decode, PGO/ThinLTO, `-mcpu=oryon-1`, V8 pointer compression, PAC/BTI, QCOM Iris runtime flags.
>
> **Branch**: `y900-arm64` · **Release**: [`y900-20261218`](https://github.com/KIDult2226/chromium/releases/tag/y900-20261218) · Release asset is the source/build-kit snapshot; the full Chromium binary is produced by the repository's `Chromium arm64 for Y900` workflow/local build.

---

# ![Logo](chrome/app/theme/chromium/product_logo_64.png) Chromium

Chromium is an open-source browser project that aims to build a safer, faster,
and more stable way for all users to experience the web.

The project's web site is https://www.chromium.org.

To check out the source code locally, don't use `git clone`! Instead,
follow [the instructions on how to get the code](docs/get_the_code.md).

Documentation in the source is rooted in [docs/README.md](docs/README.md).

Learn how to [Get Around the Chromium Source Code Directory
Structure](https://www.chromium.org/developers/how-tos/getting-around-the-chrome-source-code).

For historical reasons, there are some small top level directories. Now the
guidance is that new top level directories are for product (e.g. Chrome,
Android WebView, Ash). Even if these products have multiple executables, the
code should be in subdirectories of the product.

If you found a bug, please file it at https://crbug.com/new.
