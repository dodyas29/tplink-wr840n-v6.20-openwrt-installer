# Changelog

Semua perubahan penting pada proyek ini dicatat di file ini.

Format mengikuti [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) dan
versi mengikuti [Semantic Versioning](https://semver.org/).

## [1.2.2] - 2027-01-02

### Fixed

- Konfigurasi PPPoE tidak lagi memakai `option mtu` pada interface WAN (yang
  ikut menurunkan MTU Ethernet `eth0.101` ke 1480 dan `pppoe-wan` ke 1472).
  MTU PPPoE diatur lewat `option pppd_options 'mtu 1480 mru 1480'` sehingga
  `eth0.101` tetap 1500.
- DNS WAN tidak lagi menyalin custom DNS dari firmware stock. Konfigurasi
  memakai `option peerdns '1'` dan tanpa `list dns`, sehingga DNS mengikuti
  server PPPoE.

## [1.2.1] - 2027-01-01

### Fixed

- `--restore-stock` tidak lagi menjalankan `mtd write` langsung dari OpenWrt
  yang sedang berjalan (menghapus squashfs/rootfs aktif dan bisa membuat router
  gagal boot). Restore sekarang memakai RAMFS `/lib/upgrade/stage2` lewat
  `start-stop-daemon -S -b`, sama seperti mekanisme `sysupgrade` OpenWrt.
- `--stock-conf` sekarang membangun partisi config TP-Link 64KB (header 16 byte,
  magic `0x98765432`, checksum word-sum) dan menanamkannya bersama payload
  firmware; setting minimum yang diterapkan: PPPoE, `PPPLCPEcho=3`/
  `PPPLCPEchoRetry=5`, Remote Management `255.255.255.255`, `ForbidWanPing=0`,
  DNS otomatis. Wireless tidak diubah.
- Polling web stock setelah reboot memakai LAN IP dari config stock dan timeout
  180 detik.

## [1.2.0] - 2027-01-01

### Added

- Mode `--restore-stock` untuk mengembalikan router OpenWrt ke firmware stock
  original TP-Link TL-WR840N v6.2 (EU 0.9.1 4.16 Build 180614) via SSH LAN:
  backup config OpenWrt, tulis firmware stock ke mtd1 `firmware` (boot/factory
  tidak disentuh), reboot, lalu opsional restore `conf.bin` (`--stock-conf`).
- Aset `assets/stock-firmware/` + manifest SHA-256.
- Host SSH dinamis setelah deploy config (LAN IP mengikuti stock) dan
  `--openwrt-only` membaca konfigurasi UCI berjalan.

## [1.1.0] - 2027-01-01

### Changed

- Konfigurasi hasil flash disamakan dengan standar BMS (pola router Tarini):
  VLAN 101 (WAN/PPPoE), 102 (TR-069), 300 (Hotspot); interface `wan` PPPoE
  `eth0.101`, `tr069` DHCP `eth0.102` (dipakai `easycwmpd`), `hotspot` bridge
  `eth0.300`; hotspot SSID `voucher@bms.id` terbuka; firewall zone `tr069` dan
  `hotspot` + forwarding ke `wan`, WAN input `ACCEPT`, aturan `Allow-BMS-SSH`
  dan `Allow-TR069-ACS`.
- Kredensial dan setting utama firmware stock dipertahankan otomatis dengan
  membaca `conf.bin`: PPPoE (user/password/MTU/DNS), WiFi utama
  (SSID/key/enkripsi/channel), LAN IP/netmask, DHCP range/lease. Hostname
  mengikuti username PPPoE pelanggan.
- Mode `--openwrt-only` membaca konfigurasi yang sedang berjalan via UCI agar
  kredensial tidak berubah saat menerapkan ulang konfigurasi.
- Default VLAN 101/102/300 dan hotspot `voucher@bms.id`; flag `--vlan-*` dan
  `--hotspot-ssid` menjadi override opsional. Non-interactive stock hanya
  mewajibkan `--wan-port` dan `--acs-url`.
- Dependensi `pycryptodome` untuk dekripsi backup config stock.

## [1.0.1] - 2026-12-31

### Fixed

- Sinkronisasi paket TR-069 dari repo sumber `openwrt-tr069` (`0509a606`,
  `61e01941`): optimasi `GetParameterNames` untuk WR840N (tree dibangun sesuai
  prefix/nextLevel, preload hanya data yang dibutuhkan, menghindari `iw dev` /
  `station dump` berlebihan, lookup netdev via ubus, parsing UCI dengan awk).
  Mencegah sesi TR-069 melewati batas `cwmp.sessionTimeout` GenieACS yang
  memicu fault `session_terminated`.
- Perbarui `assets/tr069` (`usr/sbin/easycwmp`, `usr/share/tr069/datamodel.sh`,
  `lib.sh`, `tree.sh`) beserta `assets/SHA256SUMS`.
- Perbarui contoh GenieACS di `source/openwrt-tr069/contrib/genieacs/`:
  `IPTR069.js` memakai `ConnectionRequestURL` sebagai sumber utama dengan
  fallback WAN PPPoE/IP, dan default provision ikut me-refresh
  `ManagementServer.ConnectionRequestURL`.

## [1.0.0] - 2026-12-31

### Added

- Rilis publik pertama tool installer otomatis TP-Link TL-WR840N v6.20 ke
  OpenWrt r14731-b90a4a8e08 + TR-069/GenieACS.
- Dukungan instalasi dari firmware stock UI lama (`/cgi` Basic auth) dan UI baru
  (login terenkripsi via Chrome/Chromium headless + `JSESSIONID`).
- Deteksi otomatis interface Ethernet, backup config stock, backup `mtd0`/`mtd5`,
  flash otomatis, apply konfigurasi, install paket TR-069 + LuCI, dan verifikasi.
- Pilihan port WAN eksplisit (`wan`, `lan1`–`lan4`) untuk mengatasi port WAN
  rusak; LED WAN/LAN dan layanan `wan-led` mengikuti port terpilih.
- Prompt wajib tanpa default untuk VLAN WAN/TR-069/Hotspot (validasi 2–4094,
  tidak boleh 1, harus unik), SSID hotspot, dan ACS URL (`http://`/`https://`).
- Proteksi instalasi stock `--non-interactive` yang mewajibkan flag eksplisit
  `--wan-port`, `--vlan-wan`, `--vlan-tr069`, `--vlan-hotspot`,
  `--hotspot-ssid`, dan `--acs-url`.
- Mode `--openwrt-only` untuk menerapkan ulang konfigurasi/TR-069 tanpa flash.
- Firmware default publik: hostname `OpenWrt`, timezone `Asia/Jakarta`,
  SSID LAN `Openwrt-Bakung`.
- Source bundle TR-069 di `source/openwrt-tr069/`, lisensi GPL-2.0, `NOTICE.md`,
  `SECURITY.md`, `CHANGELOG.md`, config example, dan CI test.
- Opsi `--version`.

### Security

- Menghapus seluruh URL ACS internal, SSID lama, hostname lama, dan timezone
  lama dari source, konfigurasi contoh, test, dokumentasi, serta firmware image.
- Credential tidak disimpan di repo; config lokal disimpan dengan permission
  `600` dan dikecualikan dari Git.
- Asset firmware dan paket TR-069 diverifikasi dengan SHA256 sebelum flash.
