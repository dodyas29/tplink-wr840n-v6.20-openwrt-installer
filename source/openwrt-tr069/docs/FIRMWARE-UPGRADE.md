# Remote firmware upgrade (ACS Download)

Remote firmware upgrade is supported but **disabled by default**.

Relevant UCI options in `/etc/config/tr069` (`config local 'local'`):

| Option | Default | Meaning |
|---|---|---|
| `allow_firmware_upgrade` | `'0'` | Must be explicitly set to `'1'` (LuCI Firmware Upgrade tab or UCI) before any ACS Download RPC is accepted. |
| `firmware_keep_config` | `'1'` | `1` runs `sysupgrade <image>` (preserves config, including TR-069 state); `0` runs `sysupgrade -n <image>` (wipes config; LuCI warns). |
| `firmware_sha256` | unset/empty | Optional exact 64-hex SHA-256 required for the downloaded image. |

These options are **not** writable through TR-069 itself; only local
administrator (LuCI/UCI) can enable remote flashing. If disabled, Download
returns fault `9003` (invalid arguments / unsupported).

## Download flow (EasyCwmp + datamodel)

1. ACS sends `Download` with `FileType="1 Firmware Upgrade Image"`.
2. easycwmpd schedules the download and invokes external `download`.
3. External handler checks `allow_firmware_upgrade=1`, file type, and
   `http://`/`https://` URL (other schemes rejected with `9013`).
4. `curl` downloads to `/tmp/tr069_download/firmware.bin` with:
   - only HTTP/HTTPS protocols (also for redirects) via
     `--proto =http,https --proto-redir =http,https`,
   - `--connect-timeout 15 --max-time 900 --max-redirs 3`,
   - max 64 MiB (`--max-filesize 67108864`),
   - optional ACS credentials (`-u user:pass`),
   - HTTP status checks mapped to CWMP faults: 401/403→9012, 404/410→9016,
     resolve/connect errors→9015, timeout/size→9017/9018.
5. If the ACS sent `FileSize`, the downloaded byte count must match
   (`9018` otherwise). If `firmware_sha256` is configured, SHA-256 must match
   (`9018`).
6. **Strict image validation** with `sysupgrade -T "$image"`:
   - Generic OpenWrt: `validate_firmware_image` checks fwtool signature/device
     metadata (compatible model/board; unknown/corrupt images rejected).
   - X2000T: `platform_check_image` runs `/sbin/x2000t-fwupd --check`, which
     validates the `r6cr` container layout, payload size budget, SquashFS magic
     and the Realtek boot/web checksums/seal. Validated only if the image is
     built for the X2000T.
   - Validation failure → fault `9018` (file corrupted/invalid model).
7. Success → `{"status":"1"}`; EasyCwmp records a pending TransferComplete and
   then invokes `apply download`.

## Apply flow

`apply download` re-validates with `sysupgrade -T`, then runs sysupgrade
**synchronously while the daemon waits**:

- `firmware_keep_config=1`: `sysupgrade /tmp/tr069_download/firmware.bin` (no
  `-n`). `/etc/config/tr069`, `/etc/tr069/.backup.xml` and
  `/etc/tr069/notifications` are kept via keep.d.
- `firmware_keep_config=0`: `sysupgrade -n /tmp/tr069_download/firmware.bin`
  (explicit clean mode; configuration and pending TR-069 backup are lost).

On success the target's sysupgrade flashes and reboots; because the external
handler is blocked in sysupgrade, easycwmpd does not exit/respawn early to send
TransferComplete before the flash finishes. After reboot, `/etc/tr069/.backup.xml`
(kept in keep-config mode) still contains the TransferComplete record, so the
first Inform sends `7 TRANSFER COMPLETE` and the `M Download` event with the
CommandKey, allowing GenieACS to verify the upgrade.

OpenWrt sysupgrade stage 1 prints `Commencing upgrade. Closing all shell
sessions.` and hands off to stage 2/`upgraded`, which replaces procd; the
`ubus call system sysupgrade` CLI then reports a connection failure and returns
non-zero (observed rc=10) even though the flash succeeded. The handler treats
that marker (or a signal kill, rc>=128) as stage-2 takeover, verifies the
image already passed `sysupgrade -T` and blocks until stage 2/reboot kills it;
it never emits a timeout or false fault there, so the pending TransferComplete
keeps fault code 0. Only a genuine stage-1 failure (non-zero exit without the
handoff marker) reports fault `9010` and keeps the device online.
(`TR069_UPGRADE_WAIT=0` is used only by the host unit test to return status
immediately without a real reboot.)

X2000T notes:
- The X2000T `x2000t-fwupd` writer kicks `/proc/watchdog_kick` around every
  eraseblock and only writes mtd1 up to the bound overlay (never mtd0/mtd2).
- `tr069-client`, `tr069-datamodel` and `luci-app-tr069` are baked into the
  X2000T image, so keep-config upgrades retain a working TR-069 client.
- No arbitrary shell command or URL-to-shell expansion is performed; the URL,
  credentials and image path are passed as quoted arguments to curl/sysupgrade.

## Upload

- `FileType="1 Vendor Configuration File"`: runs `sysupgrade -b` to create
  `/tmp/tr069_download/config-backup.tar.gz` and uploads with `curl -T` over
  HTTP(S) (Basic/Digest auth via URL credentials if supplied). Fault mapping:
  `9011` upload failure, `9012` auth failure, `9015` connect failure, `9016`
  file not accessible, `9003` unsupported FileType, `9013` unsupported scheme.
- `FileType="2 Vendor Log File"`: uploads recent syslog lines matching
  `tr069|easycwmp`.

## Reboot / FactoryReset

- `Reboot`: responds, then schedules `reboot` after 1 s.
- `FactoryReset`: responds, then schedules `firstboot -y` (fallback
  `jffs2reset -y`) and `reboot`. Factory reset returns the device to defaults
  (including TR-069 disabled/empty ACS URL).
