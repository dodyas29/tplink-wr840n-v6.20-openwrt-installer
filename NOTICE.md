# Notices and Third-Party Attributions

Repo ini adalah proyek komunitas independen dan **tidak berafiliasi dengan,
tidak disponsori oleh, dan tidak didukung oleh** TP-Link, OpenWrt, PIVA
Software, GenieACS, atau produsen perangkat lainnya. Semua merek dagang milik
pemilik masing-masing.

## Lisensi proyek

Kode tool installer, dokumentasi, dan skrip dalam repo ini dilisensikan di
bawah **GNU General Public License versi 2 (GPL-2.0)**. Salinan lisensi ada di
`LICENSE`.

## Komponen pihak ketiga

### OpenWrt

Firmware yang dibundel adalah image OpenWrt `r14731-b90a4a8e08` untuk target
`ramips/mt76x8`, board `tplink_tl-wr840n-v6.2`, yang di-build ulang dengan
konfigurasi default publik. OpenWrt adalah perangkat lunak bebas dengan lisensi
utama GPL-2.0 dan lisensi lain per paket.

- Source upstream: `https://git.openwrt.org/openwrt/openwrt.git`
- Commit: `b90a4a8e08` (r14731)
- Sumber komponen yang dimodifikasi/dibundel: `source/openwrt-tr069/` dan
  `assets/tr069/`

### EasyCwmp

`easycwmpd` / `easycwmp` versi 1.8.6, © PIVA Software dan kontributor EasyCwmp,
dilisensikan di bawah GPL-2.0. Disalin di
`source/openwrt-tr069/package/tr069-client/src/easycwmp/`.

### microxml

microxml adalah fork Mini-XML, © Michael R Sweet dan Luka Perkov, di bawah
LGPL-2.0 dengan static-link exception. Salinan lisensi ada di
`source/openwrt-tr069/package/tr069-client/src/microxml/COPYING`.

### Data model dan LuCI TR-069

Data model TR-069 (`tr069-datamodel`) dan `tr069-client` merupakan karya proyek
ini dengan lisensi GPL-2.0-only. Aplikasi LuCI (`luci-app-tr069`) dilisensikan
di bawah Apache-2.0. Source lengkap keduanya ada di `source/openwrt-tr069/`.

### GenieACS

Contoh provisioning dan virtual parameter GenieACS di
`source/openwrt-tr069/contrib/genieacs/` disediakan sebagai referensi integrasi.
GenieACS adalah proyek terpisah dengan lisensinya sendiri.

## Kepatuhan source code

Source code untuk komponen GPL yang dibundel dalam repo ini tersedia di
`source/openwrt-tr069/`. Source OpenWrt upstream tersedia pada commit yang
disebutkan di atas. Jika Anda mendistribusikan ulang firmware atau binary dari
repo ini, pertahankan lisensi, atribusi, dan ketersediaan source code sesuai
ketentuan GPL/LGPL/Apache-2.0 yang berlaku.
