# TP-Link TL-WR840N v6.20 OpenWrt Auto-Installer

Tool otomatis untuk mengubah TP-Link TL-WR840N v6.2/v6.20 stock menjadi OpenWrt
SNAPSHOT `r14731-b90a4a8e08` + paket TR-069/CWMP (EasyCwmp + data model +
LuCI) dengan konfigurasi yang disesuaikan saat instalasi.

Proyek komunitas independen; tidak berafiliasi dengan TP-Link, OpenWrt, atau
GenieACS. Lisensi GPL-2.0.

## Fitur

- Prompt eksplisit untuk memilih port WAN: **WAN, LAN1, LAN2, LAN3, LAN4**
  (berguna jika port WAN fisik rusak).
- Flash otomatis dari web stock TP-Link, backup config stock, backup flash
  OpenWrt (`mtd0`, `mtd5`, info).
- Konfigurasi lengkap otomatis (mengikuti standar BMS/Tarini):
  - Kredensial & setting utama **dipertahankan dari firmware stock** (dibaca
    dari backup `conf.bin`): PPPoE (user/password/MTU/DNS), WiFi utama
    (SSID/key/enkripsi/channel), LAN IP/netmask, DHCP range/lease.
  - VLAN standar: VLAN 1 untuk LAN (port tersisa), VLAN `101` WAN/PPPoE, `102`
    TR-069, `300` Hotspot (tagged di port WAN terpilih; bisa dioverride lewat
    flag/config).
  - Interface `wan` PPPoE di VLAN 101, `tr069` DHCP di VLAN 102, `hotspot`
    bridge di VLAN 300; firewall zone `tr069` & `hotspot` + aturan
    `Allow-BMS-SSH` dan `Allow-TR069-ACS`; TR-069 memakai `eth0.102`.
  - WiFi hotspot tambahan SSID `voucher@bms.id` (terbuka) di network `hotspot`.
  - Hostname mengikuti username PPPoE pelanggan.
  - Firewall zone `lan`, `wan`, `hotspot`, `tr069`
  - Hostname `OpenWrt`, timezone `Asia/Jakarta` (`WIB-7`)
  - LED WAN/LAN mengikuti port terpilih; `orange:wan` kedip 500ms saat link
    down
  - Paket TR-069 + data model + LuCI app + konfigurasi ACS/local
- Instalasi stock interaktif mewajibkan pilihan port WAN dan ACS URL; VLAN
  memakai default `101/102/300` dan SSID hotspot default `voucher@bms.id`
  (bisa diubah lewat flag/config).
- Instalasi stock `--non-interactive` mewajibkan flag eksplisit `--wan-port`
  dan `--acs-url`; VLAN/hotspot memakai default standar kecuali dioverride.
- Mode `--openwrt-only` untuk menerapkan ulang konfigurasi/TR-069 ke router
  OpenWrt yang sudah terpasang tanpa flash ulang.
- Asset firmware dan paket TR-069 dibundel dengan verifikasi SHA256.
- Credential tidak disimpan di repo; diminta saat runtime dan disimpan di
  config lokal permission `600`.

## Kebutuhan

- Linux dengan Python 3.8+.
- Interface Ethernet USB/LAN yang terhubung ke port LAN router stock.
- `iproute2`, `openssh-client`; `NetworkManager` (`nmcli`) atau
  `dhclient`/`udhcpc` untuk renew DHCP otomatis.
- `python3` dengan `pycryptodome` (`pip install pycryptodome`) untuk dekripsi
  backup config stock `conf.bin`.
- Akses root/sudo saat instalasi (`--dry-run` bisa tanpa root).
- Chrome/Chromium untuk router stock dengan UI baru (login terenkripsi); tool
  menjalankan Chrome headless dan mengambil sesi `JSESSIONID`. Stock UI lama
  (`/cgi` Basic auth) tidak membutuhkan Chrome.
- Router stock **TP-Link TL-WR840N v6 00000007**, terverifikasi pada firmware
  stock `0.9.1 4.16 Build 180614` (UI lama) dan `0.9.1 4.17 Build 201124`
  (UI baru, diuji end-to-end).

## Cara Pakai

```bash
git clone https://github.com/dodyas29/tplink-wr840n-v6.20-openwrt-installer.git
cd tplink-wr840n-v6.20-openwrt-installer
sudo ./wr840n-installer
```

Langkah:
1. Hubungkan kabel Ethernet PC ke **port LAN** router stock, nyalakan router,
   tunggu PC mendapat IP `192.168.0.x`.
2. Jalankan `sudo ./wr840n-installer`.
3. Instalasi stock interaktif selalu menampilkan pilihan port WAN:
   `[1] WAN [2] LAN1 [3] LAN2 [4] LAN3 [5] LAN4` dan **wajib memilih eksplisit**
   (1–5, tidak memakai default tersimpan). Jika memilih LAN1–LAN4, pindahkan
   kabel LAN PC ke port LAN lain saat diminta.
4. Isi pengaturan jaringan (wajib, tanpa default):
   - VLAN WAN, VLAN TR-069, VLAN Hotspot: angka `2–4094`, tidak boleh `1`, dan
     ketiganya harus berbeda.
   - SSID hotspot: wajib diisi, maksimal 32 byte.
   - ACS URL: wajib diisi dan harus diawali `http://` atau `https://`.
   - Contoh nilai di dokumentasi (mis. `201`, `202`, `203`) hanya ilustrasi;
     gunakan VLAN yang sesuai dengan jaringan Anda.
5. Kredensial (input tersembunyi, diminta saat first-run atau `--reconfigure`):
   - **TR-069 local**: autentikasi Connection Request dari ACS. Username default
     `easycwmp`; password bebas, dan default pabrik easycwmp adalah `easycwmp`.
     Tidak harus sama dengan password login web TP-Link/GenieACS.
   - **ACS**: username/password CWMP ACS/GenieACS (bukan login web GenieACS).
   - **Stock**: login admin web TP-Link stock.
   Disimpan ke `/root/.config/wr840n-installer/config.json` (atau
   `--config <path>`) mode `600`. Saat prompt password, tekan Enter untuk
   memakai nilai tersimpan atau default.
6. Tool backup config stock, flash firmware, reboot ke OpenWrt, backup flash,
   menerapkan konfigurasi, install TR-069, dan verifikasi.
7. Selesai: LuCI di `http://192.168.1.1`; ringkasan OUI/serial TR-069 dan lokasi
   backup ditampilkan.

## Mapping Port WAN

| Pilihan | VLAN 1 (LAN) | Port trunk WAN/TR-069/Hotspot | LED WAN hijau | LED LAN hijau | wan-led |
|---|---|---|---|---|---|
| `wan` (0) | `6t 1 2 3 4` | `6t 0t` | `0x01` | `0x1e` | port 0 |
| `lan1` (1) | `6t 2 3 4` | `6t 1t` | `0x02` | `0x1c` | port 1 |
| `lan2` (2) | `6t 1 3 4` | `6t 2t` | `0x04` | `0x1a` | port 2 |
| `lan3` (3) | `6t 1 2 4` | `6t 3t` | `0x08` | `0x16` | port 3 |
| `lan4` (4) | `6t 1 2 3` | `6t 4t` | `0x10` | `0x0e` | port 4 |

Default VLAN: WAN/PPPoE `101`, TR-069 `102`, Hotspot `300` (bisa dioverride lewat flag/config).

## Opsi CLI

```bash
sudo ./wr840n-installer                        # auto-deteksi interface Ethernet
sudo ./wr840n-installer --wan-port lan1        # paksa WAN lewat LAN1 (port WAN rusak)
./wr840n-installer --dry-run --non-interactive \
  --wan-port lan3 --vlan-wan 201 --vlan-tr069 202 --vlan-hotspot 203 \
  --hotspot-ssid Hotspot-Contoh --acs-url http://acs.example.test:7547
sudo ./wr840n-installer --openwrt-only --wan-port lan1   # reapply config/TR-069
sudo ./wr840n-installer --restore-stock --stock-conf ~/backup/conf.bin  # kembali ke stock TP-Link (RAMFS stage2 + config minimum)
sudo ./wr840n-installer --non-interactive --config /path/config.json
sudo ./wr840n-installer --reconfigure
sudo ./wr840n-installer --iface enx00e04c3604a0 --backup-dir /path/backup
./wr840n-installer --version
```

- `--wan-port`: `wan`, `lan1`, `lan2`, `lan3`, atau `lan4`.
- `--vlan-wan`, `--vlan-tr069`, `--vlan-hotspot`: override VLAN 2–4094, unik
  (default 101/102/300).
- `--hotspot-ssid`: override SSID hotspot (default `voucher@bms.id`).
- `--acs-url`: URL ACS wajib (`http://`/`https://`); `--acs-username` dan
  `--acs-password` opsional (bisa lewat config).
- `--dry-run`: validasi asset + tampilkan konfigurasi yang akan dibuat, tanpa
  menyentuh router atau menyimpan config/credential.
- `--restore-stock`: dari OpenWrt (via SSH LAN) tulis firmware stock TP-Link
  original dari **RAMFS stage2** (`/lib/upgrade/stage2`, mekanisme sysupgrade)
  ke mtd1 `firmware`, lalu reboot ke stock; `--stock-conf <conf.bin>` menanam
  partisi config 64KB berisi setting minimum (PPPoE, Echo 3/5, Remote Management
  255.255.255.255, Ping WAN diizinkan, DNS otomatis) tanpa mengubah wireless.
- `--openwrt-only`: lewati flash stock; terapkan ulang konfigurasi + TR-069 ke
  router yang sudah OpenWrt `192.168.1.1`. Pengaturan yang sudah tersimpan untuk
  router yang sama boleh dipakai; nilai yang belum ada akan ditanya/diisi.
- `--non-interactive`: instalasi stock mewajibkan `--wan-port` dan `--acs-url`
  secara eksplisit; VLAN/hotspot memakai default standar kecuali dioverride.
  Mode `--openwrt-only` memakai config/flag yang tersedia dan gagal jika ada
  yang kurang.
- `--reconfigure`: tanya ulang pengaturan dan kredensial; pada password tekan
  Enter untuk mempertahankan nilai tersimpan.

Jika port WAN fisik rusak, pilih **LAN1** (atau LAN lain) saat prompt.
Pilihan disimpan di config lokal untuk `--openwrt-only`; instalasi stock baru
tidak memakai pilihan tersimpan otomatis. Tool mendeteksi interface Ethernet
otomatis; jika router sudah OpenWrt, gunakan `--openwrt-only`.

## Firmware dan Default Publik

Firmware di `assets/firmware/` adalah OpenWrt r14731-b90a4a8e08 yang di-build
ulang dengan default publik (`Asia/Jakarta`, fallback SSID `Openwrt-Bakung`).
Saat instalasi, konfigurasi stock dibaca dari `conf.bin` sehingga PPPoE, WiFi
utama, LAN, dan DHCP pelanggan dipertahankan; VLAN 101/102/300, hotspot
`voucher@bms.id`, firewall, dan TR-069 `eth0.102` diterapkan otomatis. Detail
source dan lisensi ada di `source/README.md` dan `NOTICE.md`.

## Backup

Default: `~/wr840n-installer-backups/` (atau `--backup-dir`):
- `<timestamp>-<mac>-stock/conf.bin`, `stock-info.txt`
- `<timestamp>-<mac>-openwrt/mtd0.bin`, `mtd5.bin`, `new-openwrt-info.txt`

## Catatan Keamanan

- Password/kredensial dan ACS URL sensitif tidak ada di repo; hanya di config
  lokal mode `600`.
- Tool berhenti aman bila model/hardware bukan `TL-WR840N v6 00000007`, firmware
  stock belum didukung, atau checksum asset berubah.
- Jika memilih LAN1–LAN4 sebagai WAN, kabel LAN PC harus dipindah ke port LAN
  lain sebelum konfigurasi diterapkan; tool menunggu koneksi kembali.
- `--dry-run` tidak menulis config dan tidak mengubah router.

## Testing

```bash
python3 -m unittest discover -s tests -v
./wr840n-installer --version
```

CI GitHub Actions menjalankan compile check, unit test, dan dry-run CLI publik
di `.github/workflows/test.yml`.

## Struktur

```
wr840n-installer            wrapper executable
wr840n_installer.py         CLI utama
assets/firmware/            firmware fixed r14731 + checksum
assets/tr069/               easycwmpd, data model, LuCI app, init/hotplug
assets/templates/           template dhcp/firewall/wan-led
assets/SHA256SUMS           manifest checksum asset
source/openwrt-tr069/       source lengkap TR-069 (GPL compliance)
source/README.md            penjelasan source bundle dan rebuild
config.example.json         contoh config lokal
tests/                      unit test mapping/generation/dry-run/dry-run CLI
docs/FLASH-FLOW.md          urutan flash dan recovery
LICENSE                     GPL-2.0
NOTICE.md                   atribusi dan lisensi pihak ketiga
SECURITY.md                 kebijakan pelaporan keamanan
CHANGELOG.md                riwayat perubahan
.github/workflows/test.yml  CI test
```

## Lisensi dan Kredit

GPL-2.0, lihat `LICENSE`. Tool ini menggunakan OpenWrt, EasyCwmp, microxml,
dan komponen komunitas lain; atribusi lengkap ada di `NOTICE.md`.
