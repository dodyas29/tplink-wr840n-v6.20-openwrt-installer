#!/bin/sh
# Compile a LuCI .po catalog into .lmo using po2lmo (from luci-base/host or
# the OpenWrt build tree staging_dir/hostpkg/bin).
set -e
PO="${1:?usage: build-lmo.sh <input.po> <output.lmo>}"
OUT="${2:?usage: build-lmo.sh <input.po> <output.lmo>}"
PO2LMO="${PO2LMO:-}"
if [ -z "$PO2LMO" ]; then
	for c in po2lmo \
		"${TOPDIR:+$TOPDIR/staging_dir/hostpkg/bin/po2lmo}" \
		"${TOPDIR:+$TOPDIR/staging_dir/host/bin/po2lmo}"; do
		if command -v "$c" >/dev/null 2>&1; then PO2LMO="$c"; break; fi
	done
fi
[ -n "$PO2LMO" ] || { echo "po2lmo not found; set PO2LMO" >&2; exit 1; }
mkdir -p "$(dirname "$OUT")"
"$PO2LMO" "$PO" "$OUT"
echo "built $OUT"
