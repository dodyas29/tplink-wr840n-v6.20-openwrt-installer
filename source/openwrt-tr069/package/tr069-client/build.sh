#!/bin/sh
# Host-side build helper invoked from the OpenWrt package Makefile.
set -e
BUILD_DIR="$1"
CC="$2"
CFLAGS="$3"
LDFLAGS="$4"

for f in "$BUILD_DIR"/microxml/mxml-*.c; do
	$CC $CFLAGS -I"$BUILD_DIR/microxml" \
		-c "$f" -o "${f%.c}.o"
done
for f in "$BUILD_DIR"/easycwmp/src/*.c; do
	$CC $CFLAGS -I"$BUILD_DIR/microxml" \
		-c "$f" -o "${f%.c}.o"
done
$CC $LDFLAGS -o "$BUILD_DIR/easycwmpd" \
	"$BUILD_DIR"/easycwmp/src/*.o "$BUILD_DIR"/microxml/mxml-*.o \
	-lcurl -ljson-c -lubus -lubox -luci -lm
