#!/bin/sh
# Auto-detecting installer for a TR-069 release bundle (OpenWrt 21.02-24.10).
# Usage: ./install-tr069.sh [--arch ARCH] [--release MM.mm] [--no-update]
set -e

BUNDLE_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
FORCE_ARCH=""
FORCE_RELEASE=""
DO_UPDATE=1

while [ $# -gt 0 ]; do
	case "$1" in
		--arch) FORCE_ARCH="$2"; shift 2 ;;
		--release) FORCE_RELEASE="$2"; shift 2 ;;
		--no-update) DO_UPDATE=0; shift ;;
		--help|-h)
			cat <<'EOF'
Usage: install-tr069.sh [options]

Installs the tr069-client, tr069-datamodel and luci-app-tr069 packages from
this bundle on an OpenWrt 21.02-24.10 system using opkg.

Options:
  --arch ARCH        Override auto-detected package architecture
  --release MM.mm    Override auto-detected OpenWrt release (21.02, 22.03, 23.05, 24.10)
  --no-update        Skip `opkg update` before installing (offline/cached feeds)
EOF
			exit 0 ;;
		*) echo "Unknown option: $1" >&2; exit 1 ;;
	esac
done

die() { echo "install-tr069: $*" >&2; exit 1; }

command -v opkg >/dev/null 2>&1 || die "opkg not found (OpenWrt 21.02-24.10 required; OpenWrt 25.12+ apk not yet supported)"

# Detect OpenWrt release major.minor
sys_release=""
if [ -r /etc/openwrt_release ]; then
	. /etc/openwrt_release
	sys_release="${DISTRIB_RELEASE:-}"
fi
rel_mm=""
if [ -n "$sys_release" ]; then
	a=${sys_release%%.*}
	rest=${sys_release#*.}
	b=${rest%%.*}
	case "$a$b" in ''|*[!0-9]*) ;; *) rel_mm="$a.$b" ;; esac
fi
[ -n "$FORCE_RELEASE" ] && rel_mm="$FORCE_RELEASE"
case "$rel_mm" in
	21.02|22.03|23.05|24.10) ;;
	"") die "cannot determine OpenWrt release (use --release)" ;;
	*) die "unsupported OpenWrt release '$rel_mm' (supported: 21.02, 22.03, 23.05, 24.10; apk/25.12+ not yet supported)" ;;
esac

bundle_release=""
[ -r "$BUNDLE_DIR/BUNDLE_RELEASE" ] && bundle_release=$(cat "$BUNDLE_DIR/BUNDLE_RELEASE")
if [ -n "$bundle_release" ] && [ "$bundle_release" != "$rel_mm" ]; then
	echo "install-tr069: warning: bundle release is $bundle_release but system is $rel_mm" >&2
fi

# Detect package architecture (skip all/noarch, highest priority wins)
arch="$FORCE_ARCH"
if [ -z "$arch" ]; then
	arch=$(opkg print-architecture 2>/dev/null | awk '$1=="arch" && $2!="all" && $2!="noarch" {print $2, $3}' | sort -k2 -nr | awk 'NR==1{print $1}')
fi
[ -n "$arch" ] || die "cannot determine package architecture (use --arch)"

client_ipk=$(ls "$BUNDLE_DIR/$arch"/tr069-client_*.ipk 2>/dev/null | head -n1 || true)
if [ -z "$client_ipk" ] || [ ! -f "$client_ipk" ]; then
	avail=$(ls -d "$BUNDLE_DIR"/*/ 2>/dev/null | xargs -r -n1 basename | tr '\n' ' ')
	die "no tr069-client package for architecture '$arch' in this bundle (available: $avail)"
fi

pkg_args=""
for f in "$BUNDLE_DIR"/all/tr069-datamodel_*.ipk "$BUNDLE_DIR/$arch"/tr069-client_*.ipk "$BUNDLE_DIR"/all/luci-app-tr069_*.ipk; do
	[ -f "$f" ] || die "missing package: $f"
	pkg_args="$pkg_args $f"
done
# Optional English catalog package (Indonesian is bundled in luci-app-tr069)
for f in "$BUNDLE_DIR"/all/luci-i18n-tr069-en_*.ipk; do
	[ -f "$f" ] && pkg_args="$pkg_args $f"
done

echo "install-tr069: release $rel_mm, architecture $arch"
if [ "$DO_UPDATE" = "1" ]; then
	opkg update || echo "install-tr069: warning: opkg update failed; trying cached feeds" >&2
fi

# shellcheck disable=SC2086
if ! opkg install $pkg_args; then
	# Offline fallback: install any bundled dependency ipks first, then retry.
	if [ -d "$BUNDLE_DIR/$arch/deps" ] && ls "$BUNDLE_DIR/$arch/deps"/*.ipk >/dev/null 2>&1; then
		echo "install-tr069: retrying with bundled dependencies..." >&2
		# shellcheck disable=SC2086
		opkg install "$BUNDLE_DIR/$arch/deps"/*.ipk || true
		# shellcheck disable=SC2086
		opkg install $pkg_args || die "opkg install failed"
	else
		die "opkg install failed (ensure opkg feeds are reachable or bundle includes deps for $arch)"
	fi
fi

/etc/init.d/tr069 enable 2>/dev/null || true
rm -rf /tmp/luci-indexcache /tmp/luci-modulecache 2>/dev/null || true
killall -HUP rpcd 2>/dev/null || true

echo "install-tr069: installed successfully."
echo "  Configure via LuCI: Services -> TR-069 Client (disabled by default)."
echo "  CLI: uci set tr069.acs.url='http://ACS:7547/'; uci set tr069.local.enable='1'; uci commit tr069; /etc/init.d/tr069 restart"
