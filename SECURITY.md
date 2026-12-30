# Security Policy

## Versi yang didukung

Perbaikan keamanan diberikan untuk rilis terbaru di branch `main` (saat ini
seri `1.0.x`).

## Melaporkan kerentanan

Jangan membuka issue publik untuk masalah keamanan. Laporkan secara privat
melalui **GitHub Security Advisories** pada repo ini, atau hubungi maintainer
melalui kontak yang tertera di profil GitHub repo. Sertakan:

- versi tool dan langkah reproduksi,
- dampak yang mungkin terjadi,
- saran perbaikan bila ada.

Jangan pernah menyertakan password, ACS URL internal, credential router,
backup `conf.bin`/`mtd`, atau data pelanggan dalam laporan/issue.

## Praktik keamanan tool

- Repo tidak menyimpan password, ACS URL, atau credential pengguna.
- Semua pengaturan sensitif dan pengaturan per jaringan diminta saat runtime dan
  disimpan hanya di config lokal (`~/.config/wr840n-installer/config.json` atau
  path `--config`) dengan permission `600`.
- Instalasi stock interaktif mewajibkan input eksplisit untuk port WAN, VLAN
  WAN/TR-069/Hotspot, SSID hotspot, dan ACS URL; tidak ada default yang
  tersimpan diam-diam untuk instalasi stock baru.
- Asset firmware dan paket TR-069 diverifikasi dengan SHA256 sebelum digunakan.
- Tool berhenti aman jika model/hardware tidak sesuai, firmware stock tidak
  dikenali, atau checksum asset berubah.
- `--dry-run` tidak menulis config dan tidak menyentuh router.

## Batasan

Tool ini melakukan flash firmware dan mengubah konfigurasi jaringan. Pastikan
Anda memahami risikonya, memiliki backup, dan hanya menjalankannya pada router
milik Anda atau yang Anda berwenang kelola.
