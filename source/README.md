# Source Bundle

Folder ini berisi source code komponen TR-069/CWMP yang dibundel ke repo tool
ini agar sesuai dengan lisensi GPL-2.0 dan untuk memudahkan audit/rebuild.
Repo `openwrt-tr069` asli tetap privat dan tidak dipublikasikan terpisah.

## Isi

- `openwrt-tr069/`: source lengkap paket OpenWrt TR-069:
  - `package/tr069-client/`: EasyCwmp 1.8.6 + microxml + custom HTTP client
    (`contrib/wr840n-r14731/src/http.c` dan `http.h`) + init/hotplug/config.
  - `package/tr069-datamodel/`: data model TR-098/TR-181 berbasis UCI/ubus/sysfs.
  - `package/luci-app-tr069/`: halaman konfigurasi/status LuCI + katalog i18n.
  - `contrib/wr840n-r14731/`: build script `easycwmpd` HTTP-only untuk OpenWrt
    r14731 (musl 1.1.24, RAM 4MB) dan template konfigurasi contoh.
  - `contrib/genieacs/`: contoh provisioning/virtual parameter GenieACS.
  - `docs/`, `tests/`, `ci/`, `scripts/`, `tools/`: dokumentasi, test, dan
    skrip build.
- URL `Report-Msgid-Bugs-To` dan `URL:=` pada source yang dibundel diarahkan ke
  repo tool ini; perubahan hanya pada metadata URL.

## Lisensi komponen

| Komponen | Lisensi |
|---|---|
| Tool installer (`wr840n_installer.py`, tests, docs) | GPL-2.0 |
| Firmware OpenWrt r14731-b90a4a8e08 | GPL-2.0 dan lisensi komponen OpenWrt lainnya |
| EasyCwmp 1.8.6 | GPL-2.0 |
| microxml | LGPL-2.0 dengan static-link exception (lihat `COPYING`) |
| `tr069-client`, `tr069-datamodel` | GPL-2.0-only |
| `luci-app-tr069` | Apache-2.0 |

Lihat `LICENSE` di root repo dan `NOTICE.md` untuk atribusi lengkap.

## Firmware

Firmware yang dibundel di `assets/firmware/` adalah image OpenWrt
r14731-b90a4a8e08 untuk `tplink_tl-wr840n-v6.2` yang di-build ulang dengan
konfigurasi default publik:

- `/etc/config/system`: hostname `OpenWrt`, zonename `Asia/Jakarta`, timezone `WIB-7`
- `/etc/config/wireless`: SSID LAN `Openwrt-Bakung`
- `/lib/wifi/mac80211.sh`: default SSID `Openwrt-Bakung`

Source OpenWrt upstream tersedia di `https://git.openwrt.org/openwrt/openwrt.git`
pada commit `b90a4a8e08` (r14731). Build script `easycwmpd` tersedia di
`source/openwrt-tr069/contrib/wr840n-r14731/build.sh`.

## Catatan rebuild cepat

```sh
# contoh di direktori kerja terpisah; sesuaikan path SDK OpenWrt Anda
/tmp/fw-build/rootfs/etc/config/system      # sesuai default publik
/tmp/fw-build/rootfs/etc/config/wireless    # sesuai default publik
mksquashfs rootfs new-rootfs.squashfs -comp xz -b 1048576 -noappend
mktplinkfw2 -H 0x08400006 -W 0x1 -N 0x7 -F 4MLmtk -T 3 -V "ver. 2.0" \
  -a 0x4 -j -s -e -k orig-kernel.bin -r new-rootfs.squashfs -o fw-base.bin
cp fw-base.bin fw.bin && fwtool -I meta.json fw.bin
```

Jangan menjalankan `fwtool -i <firmware>` tanpa argumen file output yang benar;
perintah tersebut dapat menimpa image. Untuk ekstraksi metadata gunakan
`fwtool -i metadata.json fw.bin`.
