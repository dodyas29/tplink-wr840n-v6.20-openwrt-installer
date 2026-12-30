# Testing

## Host-side protocol/data-model tests

No router is required; the tests drive the real external script
(`/usr/sbin/easycwmp --json-input`) under BusyBox `ash` with stub commands and
the real `jshn.sh`/`jshn` from an OpenWrt build tree.

```sh
python3 tests/test_dm.py
```

Requirements: Python 3 and `busybox` in PATH (for `busybox ash`). The test
harness is self-contained: `tests/stubs/` provides stub `uci`, `ubus`, `ip`,
`iw`, `curl`, `ping`, `traceroute`, `nslookup`, `sysupgrade`, `reboot`,
`firstboot`, a Python-backed `jshn` emitter and the OpenWrt `jshn.sh` helper.
Optional overrides: `JSHN_BIN`, `JSHN_SH`, `BUSYBOX`.

What is covered:

- Inform `device_id` and `parameter` (InternetGatewayDevice root,
  ConnectionRequestURL/username/password, provisioning code, root data model
  version; Device root is intentionally not advertised in Inform).
- TR-098 object hierarchy (`LANDevice.` / `WANDevice.` parent objects),
  `LANHostConfigManagement.MACAddress`, WLAN `TotalAssociations`, WAN `Uptime`.
- 140+ GetParameterValues checks across DeviceInfo, ManagementServer, Time,
  Hosts, Ethernet, Bridging, IP interfaces/addresses/stats, DHCPv4 client,
  pools/static leases, DHCPv6 status, NAT port mappings, routing, firewall,
  WiFi radios/SSIDs/APs/associated devices, and TR-098 aliases (LAN host
  management, WLANConfiguration, Hosts, WANIPConnection, Layer3Forwarding).
- GetParameterNames NextLevel true/false, root, leaf, missing path faults.
- SetParameterValues staging + apply (UCI quote escaping incl. single quote,
  WiFi/ACS/DHCP/firewall/system updates, composite port ranges), same-process
  cache invalidation, read-only/unknown/invalid fault codes (9008/9005/9007),
  apply-time URL validation fault.
- SetParameterAttributes/apply notification persistence and notification reads.
- AddObject/DeleteObject for NAT port mappings and DHCP static addresses.
- TR-098 writes (ManagementServer interval, WLANConfiguration SSID and
  PreSharedKey auto-psk2).
- Diagnostics IPPing (counts/RTT), TraceRoute (hops), DownloadDiagnostics
  (bytes), NSLookup via TR-098 path, with `8 diagnostics complete` inform
  callback logged.
- Firmware Download policy disabled (9003), bad FileType (9003), non-HTTP
  scheme (9013), enabled download + `sysupgrade -T` validation, apply download
  keep-config vs clean `-n` mode.
- Upload config backup (`sysupgrade -b` + `curl -T`), Reboot, FactoryReset.
- Value-change monitoring: baseline init, no-change, change detection emits
  `{parameter,value,notification,type}`.

Test fixtures and stubs live under `tests/fixtures/` and `tests/stubs/`
(`uci` emulator with real UCI batch parsing, `ubus` network.interface dump,
`ip`, `iw`, `curl`, `ping`, `traceroute`, `nslookup`, `sysupgrade`, `reboot`,
`firstboot`).

## Shell/JS syntax checks

```sh
for f in package/tr069-datamodel/files/usr/sbin/easycwmp \
         package/tr069-datamodel/files/usr/share/tr069/*.sh \
         package/tr069-client/files/etc/init.d/tr069 \
         scripts/install-tr069.sh scripts/make-bundle.sh tools/build-lmo.sh; do
    sh -n "$f" || exit 1
done
node --check package/luci-app-tr069/htdocs/luci-static/resources/view/tr069/status.js
```

(The LuCI build also minifies `status.js` with LuCI's `jsmin` during package
build.)

## Building in a local OpenWrt buildroot

1. Link the three package dirs into `package/`:

   ```sh
   ln -sfn /path/openwrt-tr069/package/tr069-client package/tr069-client
   ln -sfn /path/openwrt-tr069/package/tr069-datamodel package/tr069-datamodel
   ln -sfn /path/openwrt-tr069/package/luci-app-tr069 package/luci-app-tr069
   ```

2. Select in `.config` (after `scripts/feeds update -a && scripts/feeds install -a`):

   ```
   CONFIG_PACKAGE_tr069-client=y
   CONFIG_PACKAGE_tr069-datamodel=y
   CONFIG_PACKAGE_luci-app-tr069=y
   ```

   `libcurl` (OpenSSL backend), `curl`, `ca-bundle`, `jshn`, `iw`, `ip-tiny`
   are pulled as dependencies. For a 21.02 build with old LuCI feeds requiring
   GCC ≤ 13 on the host (e.g. `lemon.c`), build on Ubuntu 22.04 or wrap host
   `cc` with `-std=gnu89` during `luci-base/host` compilation.

3. Build:

   ```sh
   make package/tr069-datamodel/compile V=s
   make package/tr069-client/compile V=s
   make package/luci-app-tr069/compile V=s
   ```

   Outputs: `bin/packages/<arch>/base/tr069-client_*_<arch>.ipk`,
   `tr069-datamodel_*_all.ipk`, `luci-app-tr069_*_all.ipk`,
   `luci-i18n-tr069-en_*_all.ipk`.

Regenerate the bundled Indonesian catalog after editing `po-id/tr069.po`:

```sh
PO2LMO=.../staging_dir/hostpkg/bin/po2lmo \
  tools/build-lmo.sh package/luci-app-tr069/po-id/tr069.po \
  package/luci-app-tr069/root/usr/lib/lua/luci/i18n/tr069.id.lmo
```

## Router validation checklist (X2000T or generic OpenWrt)

1. Flash image containing packages; verify:
   - `/etc/config/tr069` has `enable '0'`, `url ''`,
     `allow_firmware_upgrade '0'`, `firmware_keep_config '1'`.
   - `/etc/init.d/tr069` enabled in `/etc/rc.d`; service not running while
     disabled; `easycwmpd` absent.
   - `opkg list-installed | grep tr069`; file sizes and LuCI page render
     (Services → TR-069 Client) in English and with browser/system language
     `id` (Indonesian catalog).
2. Configure ACS URL + enable via LuCI (Save & Apply) or UCI; verify reload
   starts `easycwmpd` with `-i <resolved netdev>` and daemon logs
   `configured acs url ...`, `http server initialized`, `daemon started`.
3. Point at GenieACS (or mock ACS): verify Inform (events/parameters), device
   provisioning via Get/SetParameterValues/Names/Attributes, AddObject/
   DeleteObject, connection request (Digest/Basic), TransferComplete, Reboot,
   FactoryReset, diagnostics event, and (only after explicit
   `allow_firmware_upgrade=1`) Download with a test image and
   `sysupgrade -T` validation including a rejected wrong-model/corrupt image.
4. Verify sysupgrade keep-config keeps `/etc/config/tr069`,
   `/etc/tr069/.backup.xml`, `/etc/tr069/notifications`.

Record results and hashes under `docs/` or release notes.
