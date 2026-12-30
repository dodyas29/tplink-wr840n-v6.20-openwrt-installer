#!/bin/sh
# Rebuild HTTP-only easycwmpd for OpenWrt 19.07-era r14731 (musl 1.1.24, 4MB WR840N).
# Requires SDK_DIR (OpenWrt 21.02.7 SDK with built libubox/libubus/libuci/libjson-c)
# and HEADERS_DIR (OpenWrt staging_dir .../usr/include for libubox/libubus/uci/json-c headers).
set -e

: "${SDK_DIR:?Set SDK_DIR to the OpenWrt 21.02.7 SDK directory}"
: "${HEADERS_DIR:?Set HEADERS_DIR to a staging_dir target .../usr/include directory}"
OUT="${OUT:-$(pwd)/easycwmpd}"

HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
REPO=$(CDPATH= cd -- "$HERE/../.." && pwd)
CC=$(ls "$SDK_DIR"/staging_dir/toolchain-*/bin/mipsel-openwrt-linux-musl-gcc 2>/dev/null | head -n1)
STRIP=$(ls "$SDK_DIR"/staging_dir/toolchain-*/bin/mipsel-openwrt-linux-musl-strip 2>/dev/null | head -n1)
SYSROOT=$(ls -d "$SDK_DIR"/staging_dir/target-mipsel_24kc_musl 2>/dev/null | head -n1)
[ -n "$CC" ] || { echo "compiler not found in $SDK_DIR" >&2; exit 1; }
[ -n "$SYSROOT" ] || { echo "target staging dir not found in $SDK_DIR" >&2; exit 1; }
export STAGING_DIR="$SDK_DIR/staging_dir"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
cp -a "$REPO/package/tr069-client/src/easycwmp" "$WORK/easycwmp"
cp -a "$REPO/package/tr069-client/src/microxml" "$WORK/microxml"
cp "$HERE/src/http.c" "$WORK/easycwmp/src/http.c"
cp "$HERE/src/http.h" "$WORK/easycwmp/src/http.h"

CFLAGS="-D_GNU_SOURCE -DJSONC -Os -ffunction-sections -fdata-sections -I$HEADERS_DIR -I$SYSROOT/usr/include"
LDFLAGS="-L$SYSROOT/usr/lib -Wl,-rpath-link,$SYSROOT/usr/lib -Wl,--gc-sections"

for f in "$WORK"/microxml/mxml-*.c; do
	"$CC" $CFLAGS -I"$WORK/microxml" -c "$f" -o "${f%.c}.o"
done
for f in "$WORK"/easycwmp/src/*.c; do
	"$CC" $CFLAGS -I"$WORK/microxml" -c "$f" -o "${f%.c}.o"
done
"$CC" $LDFLAGS -o "$WORK/easycwmpd" \
	"$WORK"/easycwmp/src/*.o "$WORK"/microxml/mxml-*.o \
	-ljson-c -lubus -lubox -luci -lm
if [ -n "$STRIP" ]; then
	"$STRIP" --strip-unneeded "$WORK/easycwmpd" 2>/dev/null || "$STRIP" "$WORK/easycwmpd"
fi
cp "$WORK/easycwmpd" "$OUT"
chmod 755 "$OUT"
"$CC" --version | head -n1
ls -l "$OUT"
