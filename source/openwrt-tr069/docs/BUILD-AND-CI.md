# Building and CI / release bundles

## Why per-architecture packages

`.ipk` files contain architecture-specific ELF binaries and depend on
versioned OpenWrt shared libraries (e.g. `libubox20210516`, `libubus20210630`,
`libuci20130104`, `libjson-c5`, `libcurl4`). There is no single universal
binary. `tr069-datamodel` and `luci-app-tr069` are `PKGARCH:=all` (shell/JS
only, including the bundled `tr069.id.lmo` catalog); only `tr069-client` is
compiled per architecture.

OpenWrt 21.02, 22.03, 23.05 and 24.10 use `opkg`. OpenWrt 25.12+ (`apk`) is
not supported yet.

## Automated architecture discovery

`scripts/discover-sdk.py` queries `downloads.openwrt.org`:

- resolves the latest patch release in each branch (21.02, 22.03, 23.05,
  24.10) unless explicit versions are passed;
- walks every official `targets/<target>/<subtarget>/profiles.json` to read
  `arch_packages`;
- picks one official x86_64 SDK tarball URL per unique package architecture.

It prints a JSON matrix consumed by `ci/workflows/build.yml` (activate by copying to `.github/workflows/` as described in `ci/README.md`):

```json
[{"release":"23.05.6","arch":"mipsel_24kc","target":"ramips/mt7621",
  "sdk_url":"https://downloads.openwrt.org/releases/23.05.6/targets/.../openwrt-sdk-...tar.xz",
  "feeds_branch":"openwrt-23.05"}]
```

No per-architecture manual selection is needed: a full run builds every official
architecture for every supported release.

## CI workflows

- `ci/workflows/test.yml`: on push/PR runs host data-model tests, shell
  syntax checks and LuCI JS syntax check.
- `ci/workflows/build.yml` (activate by copying to `.github/workflows/` as described in `ci/README.md`):
  - `discover` generates the SDK matrix (`workflow_dispatch` input `releases`
    optional; default all four branches).
  - `build-packages` matrix job per (release, arch): downloads the official
    SDK, installs the required feeds (`base`, `packages`, `luci`), copies this
    repo's three package dirs into the SDK `package/`, selects them in
    `.config` (with `libcurl` using OpenSSL, `curl`, `ca-bundle`, `jshn`, `iw`,
    `ip-tiny`), runs `make package/tr069-client/compile
    package/tr069-datamodel/compile package/luci-app-tr069/compile`, and
    uploads the resulting `.ipk`s plus dependency ipks for offline fallback.
  - `bundle` merges artifacts into per-release bundles (one per release line:
    `tr069-<release>/install-tr069.sh`, `all/`, `<arch>/tr069-client_*.ipk`,
    `<arch>/deps/`, `BUNDLE_RELEASE`, `sha256sums.txt`), and attaches them to
    the workflow/release artifacts.

A full matrix is intentionally heavy (one SDK download + dependency build per
architecture per release); use `workflow_dispatch` with a branch list for
targeted runs. PRs run the fast host test workflow.

## Local bundle creation

After building ipks in an OpenWrt buildroot/SDK (or using a CI artifact):

```sh
scripts/make-bundle.sh 21.02 /tmp/bundle-tr069-21.02 \
  path/to/bin/packages/mipsel_24kc/base path/to/bin/packages/mipsel_24kc/packages
```

`make-bundle.sh` copies only TR-069 packages (`tr069-client`,
`tr069-datamodel`, `luci-app-tr069`, `luci-i18n-tr069-en`), groups `all`
packages into `all/`, arch packages into `<arch>/`, installs
`install-tr069.sh`, writes `BUNDLE_RELEASE` and `sha256sums.txt`. Set
`DEPS_DIRS` to directories of dependency ipks to populate `<arch>/deps/`
(libcurl4, curl, ca-bundle, libopenssl/libmbedtls/libwolfssl).

## install-tr069.sh behaviour

- Reads `/etc/openwrt_release` (`DISTRIB_RELEASE`) → major.minor (`21.02`,
  `22.03`, `23.05`, `24.10`); rejects unsupported/25.12+.
- Runs `opkg print-architecture` and picks the highest-priority non-`all`
  architecture; verifies `tr069-client_*.ipk` exists for it.
- Runs `opkg update` (skip with `--no-update`) and installs
  `tr069-datamodel`, `tr069-client`, `luci-app-tr069` (and
  `luci-i18n-tr069-en` if present).
- If install fails and `<arch>/deps/*.ipk` exist, retries after installing
  bundled dependencies.
- Enables `/etc/init.d/tr069`, clears LuCI caches and HUPs rpcd.
- `--arch` / `--release` overrides are available for unusual setups/testing.

## Adding a new OpenWrt release

1. Check the SDK matrix discovers its architectures (`python3
   scripts/discover-sdk.py <release>`).
2. Verify package build (feeds/package names, `luci.mk` path) using the
   workflow on one arch.
3. Add the branch to `ci/workflows/build.yml` (activate by copying to `.github/workflows/` as described in `ci/README.md`) dispatch choices/defaults
   and update README/docs.
