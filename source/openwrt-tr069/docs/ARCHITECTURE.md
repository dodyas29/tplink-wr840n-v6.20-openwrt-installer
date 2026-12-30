# Architecture

## Components

```
            +---------------------------- tr069-client ----------------------------+
 ACS <----- | easycwmpd (EasyCwmp 1.8.6 + microxml)                                |
 HTTPS/HTTP |  - CWMP SOAP client (libcurl, TLS verify configurable)              |
            |  - connection request HTTP server (Digest/Basic auth)               |
            |  - ubus object "tr069": notify / inform / command / status          |
            |  - periodic (60 s) + hotplug value-change checks                     |
            +------------------+--------------------------------------------------+
                               | fork + pipes: JSON lines, prompt "easycwmp>"
                               v
            +-------------------- tr069-datamodel (PKGARCH=all) -----------------+
            | /usr/sbin/easycwmp  (ash)                                           |
            |   lib.sh          UCI snapshot cache, runtime caches (ubus/iw/ip/   |
            |                   sysfs/leases/ARP), notifications, JSON helpers    |
            |   tree.sh         TR-181 + TR-098 schema emission                   |
            |   get.sh          TR-098->TR-181 alias map + canonical getters      |
            |   set.sh          staging, UCI batch/apply, add/delete, firmware    |
            |   diagnostics.sh  ping/traceroute/download/upload/nslookup          |
            |   datamodel.sh    protocol handlers, inform, value change monitor   |
            |   set.sh/local*   /etc/config/tr069, /etc/tr069/notifications       |
            +---------------------------------------------------------------------+
```

## External JSON protocol (EasyCwmp bridge)

EasyCwmp spawns `/usr/sbin/easycwmp --json-input` and keeps it alive for the
duration of one session or check. Commands arrive as JSON lines and responses
are JSON lines terminated by the `easycwmp>` prompt on `{"command":"end"}`:

- `inform` `class=device_id`: `{manufacturer, oui, product_class, serial_number}`
- `inform` `class=parameter`: `{parameter, value, type}` lines added to Inform
  ParameterList (InternetGatewayDevice DeviceInfo, ManagementServer including
  ConnectionRequest credentials, root data model version). Root
  `GetParameterNames` also advertises only `InternetGatewayDevice.`; direct
  `Device.*` requests remain supported.
- `get` `class=value|name|notification`: value `{parameter,value,type}`;
  name `{parameter,writable}`; notification `{parameter,notification}`;
  faults `{parameter,fault_code}` or `{fault_code}` (9005 unknown, 9003 invalid
  arguments).
- `set` `class=value`: validates schema (writable/type/range) and stages the
  value; faults 9005/9007/9008 returned immediately. `set` `class=notification`
  validates and stages attribute changes.
- `apply` `class=value`: executes all staged sets via UCI batch, service
  reloads, diagnostics launch; returns `{"status":"1"}` (+`config_load:1` when
  `tr069` UCI changed) or a fault. `apply` `class=notification` rewrites
  `/etc/tr069/notifications` and resets baselines. `apply` `class=download`
  validates and synchronously runs `sysupgrade`. `apply` `class=object|service`
  is silent (the daemon does not read a reply for `object`).
- `add`/`delete` `object`: UCI firewall redirect / DHCP host creation or
  deletion, committed immediately; returns status and instance number.
- `download`, `upload`, `reboot`, `factory_reset`: firmware and config backup
  transfer, reboot, factory reset.
- `update_value_change` / `check_value_change`: baseline refresh and diff for
  monitored parameters.

The JSON line input is parsed with OpenWrt's `jshn.sh` (from `+jshn`);
output escaping is pure shell for common values and `sed` for special
characters. Each external script process builds its own temp cache under
`/tmp/tr069/cache.$$` and removes it on exit.

## Init service and interface resolution

`/etc/init.d/tr069` (procd):
- Refuses to start unless `local.enable=1` **and** `acs.url` non-empty.
- Derives CWMP device identity into `tr069.device` from `/tmp/sysinfo/model`,
  first MAC (serial/OUI), `/etc/openwrt_release`.
- Resolves logical `local.interface` (e.g. `wan`, `auto`) to the netifd
  `l3_device` via `/lib/functions/network.sh` with UCI fallback and passes it
  to `easycwmpd -i <netdev>`; `easycwmpd` also accepts `-i/--interface` as a
  runtime override for its netlink watcher/connection-request IP.
- `reload_service` uses `ubus call tr069 command reload` when the runtime
  fingerprint (netdev, port, ubus socket) is unchanged; otherwise
  `start`/`procd` re-registers the instance. Disabling stops the instance via
  empty procd instance set.
- Boot runs `--boot` (1 BOOT); manual start/reload runs `--getrpcmethod`.
- `/etc/hotplug.d/iface/99-tr069` pokes `ubus call tr069 notify` on iface
  up/update/down when the daemon is running.

## Core patches over upstream EasyCwmp 1.8.6

- UCI package renamed `easycwmp` → `tr069` (config/backup); backup file
  `/etc/tr069/.backup.xml`; backup dir creation; safer periodic_time parsing.
- `-i/--interface` runtime netdev override; `local.interface` override applied
  after config load.
- libcurl TLS verification controlled by `ssl_verify` (`CURLOPT_SSL_VERIFYPEER`
  /`VERIFYHOST`), `CURLOPT_NOSIGNAL`.
- ubus `status` method (name/version/pid) and empty replies for
  `notify`/`inform` so CLI/ubus callers return promptly.
- 60 s value-change check timer calling `check_value_change`.
- SetParameterValues propagates the specific external fault code (9003/9005/…)
  instead of collapsing to generic 9003.
- microxml minimal `config.h` for musl/OpenWrt.

## Data-model caching and apply semantics

- UCI packages are snapshotted with a single `uci -q show` per package into
  per-option temp files (no shell `eval` of UCI data; single-quote unescaping
  is done with pure parameter expansion). `uci get` is never spawned per
  parameter.
- Runtime snapshots: `ubus call network.interface dump` parsed via `jshn`,
  `ip -4 route show`, `/sys/class/net`, `/proc/net/arp`,
  `/tmp/dhcp.leases`, UCI `wireless` + `iw dev`/`station dump`.
- Schema trees (`tree181`, `tree098`) are generated once per process and
  filtered with awk for GetParameterNames; invalidated after apply/add/delete.
- Apply collects all staged sets in order into one `uci batch` with `commit`
  lines per touched package, then reloads affected services:
  `/etc/init.d/x2000t-wifi reload` (X2000T) or `wifi reload` (generic),
  `/etc/init.d/dnsmasq reload`, `/etc/init.d/firewall reload`,
  `/etc/init.d/system reload`.
- Composite fields (port ranges, DHCP pool start/limit, NAT port range)
  consider other staged values from the same SetParameterValues batch.
- Values are never evaluated by the shell; UCI batch quoting escapes single
  quotes and all external commands receive quoted arguments.

## Files preserved across sysupgrade

`/lib/upgrade/keep.d/tr069`:
`/etc/config/tr069`, `/etc/tr069/.backup.xml` (pending TransferComplete
events, including across an ACS-triggered firmware upgrade).

`/lib/upgrade/keep.d/tr069-datamodel`: `/etc/tr069/notifications`.
