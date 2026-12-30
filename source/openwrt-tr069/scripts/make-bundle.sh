#!/bin/sh
# Assemble a release bundle directory:
#   make-bundle.sh <release-mm> <out-dir> <ipk-dir-or-files...>
# Packages named *_all.ipk go into all/, other .ipk files go into their
# Architecture field directory (e.g. mipsel_24kc/). Any dependency ipks found
# alongside can be supplied via DEPS_DIRS (space-separated paths) to populate
# <arch>/deps/ for offline installs.
set -eu

REL="${1:?usage: make-bundle.sh <release-mm> <out-dir> <ipk-dir...>}"
OUT="${2:?usage: make-bundle.sh <release-mm> <out-dir> <ipk-dir...>}"
shift 2
[ $# -gt 0 ] || { echo "no ipk directories/files given" >&2; exit 1; }

HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/.." && pwd)

rm -rf "$OUT"
mkdir -p "$OUT/all"

arch_of_ipk() {
	python3 - "$1" <<'PY'
import sys, tarfile, io, re
f = sys.argv[1]
try:
    with tarfile.open(f, 'r:*') as t:
        data = t.extractfile('./control.tar.gz').read()
    with tarfile.open(fileobj=io.BytesIO(data), mode='r:gz') as c:
        txt = c.extractfile('./control').read().decode('utf-8', 'replace')
except Exception:
    try:
        with tarfile.open(f, 'r:*') as t:
            names = t.getnames()
            ctrl = [n for n in names if n.endswith('control.tar.gz')][0]
            data = t.extractfile(ctrl).read()
        with tarfile.open(fileobj=io.BytesIO(data), mode='r:gz') as c:
            names = c.getnames()
            ctrl = [n for n in names if n.endswith('/control') or n == 'control' or n == './control'][0]
            txt = c.extractfile(ctrl).read().decode('utf-8', 'replace')
    except Exception:
        print('unknown'); sys.exit(0)
m = re.search(r'^Architecture: *(\S+)', txt, re.M)
print(m.group(1) if m else 'unknown')
PY
}

found=0
for arg in "$@"; do
	if [ -d "$arg" ]; then
		set -- "$arg"/*.ipk
	else
		set -- "$arg"
	fi
	for f in "$@"; do
		[ -f "$f" ] || continue
		found=1
		base=$(basename "$f")
		arch=$(arch_of_ipk "$f")
		case "$base" in
			tr069-client_*.ipk|luci-app-tr069_*.ipk|tr069-datamodel_*.ipk|luci-i18n-tr069-*.ipk)
				if [ "$arch" = "all" ]; then
					cp -f "$f" "$OUT/all/$base"
				else
					mkdir -p "$OUT/$arch"
					cp -f "$f" "$OUT/$arch/$base"
				fi
				;;
		esac
	done
done
[ "$found" = "1" ] || { echo "no ipk files found" >&2; exit 1; }

# Optional bundled runtime dependency ipks for offline installs
if [ -n "${DEPS_DIRS:-}" ]; then
	for d in $DEPS_DIRS; do
		[ -d "$d" ] || continue
		for f in "$d"/*.ipk; do
			[ -f "$f" ] || continue
			base=$(basename "$f")
			case "$base" in
				libcurl4_*.ipk|curl_*.ipk|ca-bundle_*.ipk|libopenssl*.ipk|libmbedtls*.ipk|libwolfssl*.ipk)
					arch=$(arch_of_ipk "$f")
					[ "$arch" = "unknown" ] && continue
					if [ "$arch" = "all" ]; then
						mkdir -p "$OUT/all/deps"
						cp -f "$f" "$OUT/all/deps/$base"
					else
						mkdir -p "$OUT/$arch/deps"
						cp -f "$f" "$OUT/$arch/deps/$base"
					fi
					;;
			esac
		done
	done
fi

cp -f "$HERE/install-tr069.sh" "$OUT/install-tr069.sh"
chmod +x "$OUT/install-tr069.sh"
rel_mm="$REL"
case "$REL" in *.*.*) a=${REL%%.*}; r=${REL#*.}; rel_mm="$a.${r%%.*}" ;; esac
printf '%s\n' "$rel_mm" > "$OUT/BUNDLE_RELEASE"

( cd "$OUT" && find . -type f ! -name sha256sums.txt -print0 | sort -z | xargs -0 sha256sum > sha256sums.txt )
echo "bundle written to $OUT (release $REL)"
find "$OUT" -maxdepth 2 -type f | sort
