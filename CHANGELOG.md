# Changelog

Semua perubahan penting pada proyek ini dicatat di file ini.

Format mengikuti [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) dan
versi mengikuti [Semantic Versioning](https://semver.org/).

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
