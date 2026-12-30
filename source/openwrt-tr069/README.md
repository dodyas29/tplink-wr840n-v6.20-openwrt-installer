# openwrt-tr069 — TR-069/CWMP client for OpenWrt (GenieACS-ready)

Generic, reusable TR-069/CWMP package set for OpenWrt **21.02, 22.03, 23.05 and
24.10** (`opkg`), targeting **GenieACS** and compatible with any standard
CWMP/TR-069 ACS (LibreACS, etc.). Built on the **EasyCwmp 1.8.6** core with a
purpose-built OpenWrt data model serving both **TR-098
(`InternetGatewayDevice.`)** and **TR-181 (`Device.`)** roots from live
UCI/ubus/netifd/sysfs state (Inform/root discovery advertise TR-098 for
GenieACS dashboard compatibility), plus a full LuCI configuration and
status front-end.

OpenWrt 25.12+ (`apk`) is **not yet supported**.

## Packages

| Package | Architecture | Contents |
|---|---|---|
| `tr069-client` | arch-specific | `easycwmpd` daemon (EasyCwmp 1.8.6 + bundled microxml, libcurl TLS, ubus, UCI), `/etc/init.d/tr069`, `/etc/config/tr069`, interface hotplug notify hook, keep.d |
| `tr069-datamodel` | `all` | `/usr/sbin/easycwmp` external JSON protocol bridge, `/usr/share/tr069/*.sh` TR-098/TR-181 data model, diagnostics, firmware download/upload, `/etc/tr069/notifications`, keep.d |
| `luci-app-tr069` | `all` | LuCI view (status, log, Inform/Reboot buttons, UCI form), rpcd ACL, menu entry, uci-default to register Indonesian language, bundled Indonesian catalog (`tr069.id.lmo`); English is the default/fallback and also packaged as `luci-i18n-tr069-en` |

Dependencies are standard OpenWrt packages: `libubox`, `libubus`, `libuci`,
`libcurl`, `libjson-c`, `jshn`, `iw`, `ip-tiny`, `curl`, `ca-bundle`.
`tr069-client` automatically depends on `tr069-datamodel`.

## Features

- **TR-069/CWMP core (EasyCwmp 1.8.6)**: Inform (BOOTSTRAP/BOOT/PERIODIC/
  VALUE CHANGE/CONNECTION REQUEST/TRANSFER COMPLETE/DIAGNOSTICS COMPLETE),
  GetParameterValues/Names/Attributes, SetParameterValues/Attributes, AddObject,
  DeleteObject, Download, Upload, Reboot, FactoryReset, ScheduleInform,
  connection request HTTP server with Digest/Basic auth, HTTPS ACS with
  certificate verification, HTTP 100-continue control.
- **Dual data model**: TR-181 `Device.` and TR-098 `InternetGatewayDevice.`
  generated from the same live state and writable through the same setters;
  Inform and root discovery advertise `InternetGatewayDevice.` so GenieACS
  selects its TR-098 data model. Direct `Device.*` queries remain supported.
- **OpenWrt integration**: UCI batching + service reloads for DHCP/Wi-Fi/
  firewall/system, DHCP lease + ARP hosts, wireless station association via
  `iw`, UCI wireless/radio provisioning, DHCP static leases and NAT port
  mappings with AddObject/DeleteObject, routing table, interface/ethernet/bridge
  statistics, memory/uptime/time, notifications with value-change monitoring
  (60 s timer + netifd hotplug).
- **Diagnostics**: IPPing, TraceRoute, Download, Upload, NSLookup with
  `8 DIAGNOSTICS COMPLETE` inform event.
- **Firmware upgrade from ACS**: present but **disabled by default** in UCI and
  LuCI; must be explicitly enabled. Supports strict validation with
  `sysupgrade -T` (X2000T: container checksum/seal via `x2000t-fwupd --check`;
  generic OpenWrt: fwtool image/device validation), optional expected SHA-256,
  default keep-configuration (`sysupgrade` without `-n`), and explicit clean
  mode (`-n`) only when the operator disables preserve-config. No arbitrary
  shell commands from ACS.
- **Configuration backup upload** (`1 Vendor Configuration File` via
  `sysupgrade -b`) and optional TR-069 log upload.
- **LuCI UI**: status, TR-069 log, Inform ACS now, Reboot, configuration form
  for service/ACS/security/firmware; English default, Indonesian catalog
  bundled and registered; follows LuCI's language selection.
- **Safe defaults**: TR-069 disabled (`enable='0'`), empty ACS URL, remote
  firmware upgrade disabled (`allow_firmware_upgrade='0'`), configuration
  preserved (`firmware_keep_config='1'`).

## Quick start

### From a release bundle

Each release bundle contains `install-tr069.sh`, `all/*.ipk`, one directory per
architecture with `tr069-client_*.ipk` (plus optional `deps/`), and
`sha256sums.txt`:

```sh
./install-tr069.sh
```

The script detects `/etc/openwrt_release` and `opkg print-architecture`, picks
the matching `.ipk`s, runs `opkg update`, installs packages and refreshes LuCI.
See `docs/BUILD-AND-CI.md` for bundle layout and CI.

### Manual opkg install

```sh
opkg update
opkg install tr069-datamodel_*.ipk tr069-client_<arch>.ipk luci-app-tr069_*.ipk
/etc/init.d/tr069 enable
```

### Configure (LuCI or UCI)

LuCI: **Services → TR-069 Client**. Or CLI:

```sh
uci set tr069.acs.url='http://acs.example.com:7547/'
uci set tr069.acs.username='device'
uci set tr069.acs.password='secret'
uci set tr069.local.username='easycwmp'
uci set tr069.local.password='change-me'
uci set tr069.local.enable='1'
uci commit tr069
/etc/init.d/tr069 restart   # or reload
```

GenieACS: point the ACS URL at the GenieACS CWMP endpoint. Inform advertises
the `InternetGatewayDevice.` root, and the device supports the standard CWMP
RPCs above. Ready-to-import TR-098 dashboard helpers (virtual parameters and
default-provision additions) are in `contrib/genieacs/`.

### Firmware upgrade from ACS

Disabled by default. To allow it explicitly:

```sh
uci set tr069.local.allow_firmware_upgrade='1'
# optional exact image digest:
# uci set tr069.local.firmware_sha256='<64 hex chars>'
# keep config (default 1); 0 enables sysupgrade -n clean mode:
uci set tr069.local.firmware_keep_config='1'
uci commit tr069
/etc/init.d/tr069 reload
```

Prefer baking `tr069-client`, `tr069-datamodel` and `luci-app-tr069` into
custom target firmware when relying on ACS firmware upgrades: a clean
`sysupgrade -n` of a generic image without these packages removes the TR-069
client. See `docs/FIRMWARE-UPGRADE.md`.

## Repository layout

```
package/tr069-client/      EasyCwmp + microxml source, C patches, init, config
package/tr069-datamodel/   external script + shell data model (PKGARCH=all)
package/luci-app-tr069/    LuCI view, ACL, menu, translations
scripts/                   install-tr069.sh, make-bundle.sh, discover-sdk.py
tools/build-lmo.sh         regenerate bundled Indonesian .lmo from po-id/tr069.po
tests/                     host-side protocol/data-model test harness + stubs
docs/                      architecture, data model, firmware upgrade, CI, X2000T
contrib/wr840n-r14731/     HTTP-only build kit for TL-WR840N v6.2 / r14731 (no libcurl)
contrib/genieacs/          GenieACS virtual parameters + default-provision helpers
ci/workflows/              GitHub Actions templates (activate in .github/workflows/, see ci/README.md)
```

## TL-WR840N v6.2 / OpenWrt r14731

The 4MB TL-WR840N v6.2 running OpenWrt SNAPSHOT `r14731` (kernel 5.4.72, musl
1.1.24) has no libcurl and uses older library SONAMEs. Use
`contrib/wr840n-r14731/` for the HTTP-only daemon build and deployment notes.

## Testing locally (no router needed)

```sh
python3 tests/test_dm.py
```

Uses stub `uci`/`ubus`/`ip`/`iw`/`curl`/`ping`/`sysupgrade` and the real
`jshn.sh`/`jshn` to drive `/usr/sbin/easycwmp --json-input` through Inform,
Get/Set/Add/Delete, TR-098 translation, notifications, diagnostics, firmware
download/upload and reboot flows. See `docs/TESTING.md`.

## X2000T firmware integration

The TOTOLINK X2000T OpenWrt 21.02.7/vendor-kernel 4.4.176 firmware bakes in
`tr069-client`, `tr069-datamodel` and `luci-app-tr069` (disabled by default) so
remote upgrades retain a working TR-069 client. See `docs/X2000T.md`.

## License / credits

GPL-2.0 (see `LICENSE`). EasyCwmp 1.8.6 © PIVA Software / EasyCwmp
contributors (GPLv2); microxml © Michael R Sweet / Luka Perkov (LGPLv2 with
static-link exception); LuCI app and OpenWrt data model are original work for
this repository.
