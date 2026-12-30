# WR840N v6.2 / OpenWrt r14731 deployment kit

This kit is for TP-Link TL-WR840N v6.2 running the 4MB OpenWrt SNAPSHOT
`r14731-b90a4a8e08` image (kernel 5.4.72, musl 1.1.24).

That image has no `libcurl` and its musl ABI is older than the standard
tr069-client package build. Use the HTTP-only build in `prebuilt/easycwmpd`
(or rebuild it with `build.sh` and the HTTP-only `src/http.c` / `src/http.h`).

## Limitations

- HTTP-only ACS transport (no HTTPS/TLS).
- No `curl` CLI on the router, so ACS actions that invoke `curl` (diagnostics
  upload/download, config upload) are unavailable.
- Requires the compatibility symlinks in `/lib`:

```sh
ln -sf libubox.so /lib/libubox.so.20210516
ln -sf libubus.so /lib/libubus.so.20210630
```

## Files to deploy

From this repository:

- `contrib/wr840n-r14731/prebuilt/easycwmpd` -> `/usr/sbin/easycwmpd`
- `package/tr069-client/files/etc/init.d/tr069` -> `/etc/init.d/tr069`
- `package/tr069-client/files/etc/hotplug.d/iface/99-tr069` -> `/etc/hotplug.d/iface/99-tr069`
- `package/tr069-client/files/lib/upgrade/keep.d/tr069` -> `/lib/upgrade/keep.d/tr069`
- `package/tr069-datamodel/files/usr/sbin/easycwmp` -> `/usr/sbin/easycwmp`
- `package/tr069-datamodel/files/usr/share/tr069/*` -> `/usr/share/tr069/`
- `package/tr069-datamodel/files/etc/tr069/notifications` -> `/etc/tr069/notifications`
- `package/tr069-datamodel/files/lib/upgrade/keep.d/tr069-datamodel` -> `/lib/upgrade/keep.d/tr069-datamodel`
- `contrib/wr840n-r14731/config/tr069.template` -> `/etc/config/tr069`
  (replace `CHANGE_ME` locally; never commit credentials)
- LuCI app from `package/luci-app-tr069/`:
  - `htdocs/luci-static/resources/view/tr069/status.js` -> `/www/luci-static/resources/view/tr069/status.js`
  - `root/usr/share/luci/menu.d/luci-app-tr069.json` -> `/usr/share/luci/menu.d/luci-app-tr069.json`
  - `root/usr/share/rpcd/acl.d/luci-app-tr069.json` -> `/usr/share/rpcd/acl.d/luci-app-tr069.json`
  - `root/usr/lib/lua/luci/i18n/tr069.id.lmo` -> `/usr/lib/lua/luci/i18n/tr069.id.lmo`
  - `root/etc/uci-defaults/99_luci-app-tr069-id` -> `/etc/uci-defaults/99_luci-app-tr069-id`

Then refresh service and LuCI:

```sh
chmod 755 /usr/sbin/easycwmpd /usr/sbin/easycwmp /etc/init.d/tr069 /etc/hotplug.d/iface/99-tr069
/etc/init.d/tr069 enable
/etc/init.d/tr069 restart
rm -rf /tmp/luci-indexcache /tmp/luci-modulecache
/etc/init.d/rpcd restart
```

The init script auto-populates `tr069.device.*` (OUI, serial, product class,
software version) from the router MAC/model at start.

The device expects the TR-069 interface in `tr069.local.interface` (template:
`eth0.202` (example; sesuaikan VLAN TR-069 Anda)). The network/VLAN/route/firewall configuration is intentionally
not created by this kit.

## Rebuild

```sh
SDK_DIR=/path/to/openwrt-sdk-21.02.7 \
HEADERS_DIR=/path/to/staging_dir/target-mipsel_24kc_musl/usr/include \
OUT=./easycwmpd \
./build.sh
```

The script links against the SDK staging libraries (`libubox`, `libubus`,
`libuci`, `libjson-c`) without `libcurl`, then strips the binary.
Prebuilt checksum: see `prebuilt/easycwmpd.sha256`.
