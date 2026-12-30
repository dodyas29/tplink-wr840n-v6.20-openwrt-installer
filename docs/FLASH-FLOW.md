# Flash Flow dan Recovery

## Urutan Eksekusi Tool

1. Preflight asset SHA256 dan koneksi interface Ethernet.
2. DHCP PC di subnet stock `192.168.0.0/24`.
3. Query hardware/software stock via `/cgi?1=IGD_DEV_INFO`.
   - UI lama: cookie Basic auth (`Authorization: Basic ...`).
   - UI baru: login terenkripsi via Chrome headless (`PCSubWin`), lalu ambil
     cookie `JSESSIONID`; request `/cgi/*` wajib membawa Referer + JSESSIONID.
4. Backup config stock via `/cgi/conf.bin`.
5. Upload firmware fixed ke `/cgi/softup`, trigger `/cgi/softburn`.
6. Tunggu reboot OpenWrt dan DHCP subnet `192.168.1.0/24`; verifikasi r14731.
7. Backup `mtd0`, `mtd5`, info board.
8. Terapkan `/etc/config/{network,system,wireless,dhcp,firewall,tr069}`,
   `/etc/init.d/wan-led`, dan paket TR-069 + LuCI app sesuai input pengguna
   (port WAN, VLAN WAN/TR-069/Hotspot, SSID hotspot, ACS URL).
9. Enable `tr069` dan `wan-led`, reload network/wifi/firewall/dnsmasq/LED,
   restart rpcd/LuCI cache.
10. Verifikasi VLAN, interface, service TR-069, LuCI, dan LED.

## Pengaturan yang Diminta

- Port WAN: wajib dipilih eksplisit saat instalasi stock (tanpa default).
- VLAN WAN, VLAN TR-069, VLAN Hotspot: wajib diisi, angka 2–4094, bukan 1,
  dan ketiganya unik.
- SSID hotspot: wajib diisi (maks 32 byte). SSID LAN selalu `Openwrt-Bakung`.
- ACS URL: wajib diisi dan harus `http://` atau `https://`.
- Kredensial TR-069 local, ACS, dan login stock diminta saat first-run atau
  `--reconfigure`; tidak ada di repo.

Semua nilai tersebut disimpan di config lokal mode `600`. Instalasi stock
`--non-interactive` mewajibkan flag eksplisit untuk port WAN, ketiga VLAN, SSID
hotspot, dan ACS URL.

## Jika Gagal

- Sebelum `softburn`: config stock belum berubah; perbaiki masalah lalu ulangi.
- Setelah upload tapi sebelum reboot: jangan ulangi upload berulang; cek akses
  web stock.
- Jika OpenWrt tidak muncul dalam timeout: cek link/DHCP PC; coba static
  `192.168.1.2/24` lalu akses `192.168.1.1`; untuk recovery total gunakan
  TFTP recovery TP-Link atau failsafe OpenWrt.
- Backup stock (`conf.bin`) hanya untuk restore ke firmware stock TP-Link.

## Mode OpenWrt-Only

Jika router sudah OpenWrt dan hanya perlu reapply profil WAN/konfigurasi/TR-069
(misalnya ganti WAN ke LAN1 karena port WAN rusak):

```bash
sudo ./wr840n-installer --openwrt-only --wan-port lan1
```

Mode ini melewati flash stock, mendeteksi interface Ethernet otomatis,
mem-backup mtd, menerapkan bundle konfigurasi yang sama, dan memverifikasi
VLAN/LED/LuCI/TR-069. Pengaturan yang sudah tersimpan untuk router yang sama
boleh dipakai; nilai yang belum ada atau saat `--reconfigure` akan ditanya.

## Batasan

- Stock UI lama (`/cgi` Basic auth, firmware 4.16) dan UI baru (login
  terenkripsi + `JSESSIONID`, firmware 4.17) sudah didukung. UI baru
  membutuhkan Chrome/Chromium headless di PC.
- Port WAN yang rusak tidak bisa dideteksi otomatis oleh perangkat lunak;
  pengguna harus memilih LAN1/LANx saat first-run atau lewat `--wan-port`.
- Stock firmware dengan mekanisme login/upload yang sama sekali berbeda akan
  dihentikan aman oleh preflight.
- Tool tidak mengubah stock bootloader; backup `mtd0`/`mtd5` tetap dilakukan
  setelah OpenWrt boot.
