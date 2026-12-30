#!/usr/bin/env bash
# Build the TR-069 packages inside an extracted official OpenWrt SDK.
# Usage: build-in-sdk.sh <sdk-dir> <release> <arch>
set -euo pipefail

SDK_DIR=${1:?sdk dir}
RELEASE=${2:?release}
ARCH=${3:?arch}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT="$ROOT/dist/$RELEASE/$ARCH"

mkdir -p "$OUT"
cd "$SDK_DIR"

# Keep feed clones as small/fast as possible.
if [ ! -d feeds/base ] || [ ! -d feeds/packages ] || [ ! -d feeds/luci ]; then
	./scripts/feeds update base packages luci
fi
./scripts/feeds install -a -p base >/dev/null
./scripts/feeds install -a -p packages >/dev/null
./scripts/feeds install -a -p luci >/dev/null

ln -sfn "$ROOT/package/tr069-client" package/tr069-client
ln -sfn "$ROOT/package/tr069-datamodel" package/tr069-datamodel
ln -sfn "$ROOT/package/luci-app-tr069" package/luci-app-tr069

# Start from defaults; enable only what is needed. libcurl/OpenSSL/curl are
# selected explicitly so HTTPS ACS works and the runtime curl CLI is built.
cat >> .config <<'EOF'
# CONFIG_ALL is not set
# CONFIG_ALL_KMODS is not set
# CONFIG_ALL_NONSHARED is not set
CONFIG_PACKAGE_libopenssl=y
CONFIG_LIBCURL_OPENSSL=y
CONFIG_PACKAGE_libcurl=y
CONFIG_PACKAGE_curl=y
CONFIG_PACKAGE_ca-bundle=y
CONFIG_PACKAGE_jshn=y
CONFIG_PACKAGE_iw=y
CONFIG_PACKAGE_ip-tiny=y
CONFIG_PACKAGE_tr069-datamodel=y
CONFIG_PACKAGE_tr069-client=y
CONFIG_PACKAGE_luci-app-tr069=y
EOF
make defconfig >/dev/null

for sym in CONFIG_PACKAGE_tr069-client=y CONFIG_PACKAGE_tr069-datamodel=y \
           CONFIG_PACKAGE_luci-app-tr069=y; do
	grep -q "^$sym" .config || { echo "ERROR: $sym not selected after defconfig" >&2; exit 1; }
done

make -j"$(nproc)" \
	package/tr069-datamodel/compile \
	package/tr069-client/compile \
	package/luci-app-tr069/compile V=s

# Collect our packages plus optional dependency ipks for offline fallback.
found=0
for d in bin/packages/*/base bin/packages/*/packages bin/packages/*/luci bin/packages/*/routing bin/packages/*/telephony; do
	[ -d "$d" ] || continue
	for f in "$d"/*.ipk; do
		[ -f "$f" ] || continue
		base=$(basename "$f")
		case "$base" in
			tr069-client_*.ipk|tr069-datamodel_*.ipk|luci-app-tr069_*.ipk|luci-i18n-tr069-*.ipk)
				if [ "$base" != tr069-client_* ]; then
					cp -f "$f" "$OUT/"
				else
					# only the package built for this SDK's architecture
					cp -f "$f" "$OUT/"
				fi
				found=1
				;;
		esac
	done
done
[ "$found" = "1" ] || { echo "ERROR: no TR-069 ipk produced" >&2; exit 1; }

# Dependency ipks for offline installation (best effort)
mkdir -p "$OUT/deps"
for d in bin/packages/*/base bin/packages/*/packages; do
	[ -d "$d" ] || continue
	for f in "$d"/*.ipk; do
		[ -f "$f" ] || continue
		base=$(basename "$f")
		case "$base" in
			libcurl4_*.ipk|curl_*.ipk|ca-bundle_*.ipk|libopenssl*.ipk|libmbedtls*.ipk|libwolfssl*.ipk)
				cp -f "$f" "$OUT/deps/"
				;;
		esac
	done
done

ls -l "$OUT"
