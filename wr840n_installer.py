#!/usr/bin/env python3
import argparse
import base64
import getpass
import hashlib
import html
import http.client
import io
import json
import os
import re
import shutil
import signal
import socket
import stat
import struct
import subprocess
import sys
import tarfile
import tempfile
import time
from pathlib import Path

APP = "wr840n-installer"
VERSION = "1.2.2"
WIFI_SSID = "Openwrt-Bakung"
HOTSPOT_SSID = "voucher@bms.id"
DEFAULT_VLAN_WAN = 101
DEFAULT_VLAN_TR069 = 102
DEFAULT_VLAN_HOTSPOT = 300
ROOT = Path(__file__).resolve().parent
ASSETS = ROOT / "assets"
TEMPLATES = ASSETS / "templates"
TR069_ASSETS = ASSETS / "tr069"
FIRMWARE_FILE = ASSETS / "firmware" / "openwrt-ramips-mt76x8-tplink_tl-wr840n-v6.2-squashfs-sysupgrade.bin"
EXPECTED_FIRMWARE_SHA256 = "e6dc53ad1aeef29882ceadee057b3268e2c6fec3c277b9811900a9e7e0815a92"
STOCK_FIRMWARE_DIR = ASSETS / "stock-firmware"
STOCK_FIRMWARE_MANIFEST = STOCK_FIRMWARE_DIR / "manifest.json"

STOCK_HOST = "192.168.0.1"
OPENWRT_HOST = "192.168.1.1"
ACTIVE_OPENWRT_HOST = OPENWRT_HOST
DEFAULT_CONFIG_PATH = Path.home() / ".config" / APP / "config.json"
DEFAULT_BACKUP_BASE = Path.home() / "wr840n-installer-backups"

WAN_PORTS = {
    "wan": 0,
    "lan1": 1,
    "lan2": 2,
    "lan3": 3,
    "lan4": 4,
}
WAN_LABELS = {
    "wan": "WAN (port 0)",
    "lan1": "LAN1 (port 1)",
    "lan2": "LAN2 (port 2)",
    "lan3": "LAN3 (port 3)",
    "lan4": "LAN4 (port 4)",
}
WAN_ORDER = ["wan", "lan1", "lan2", "lan3", "lan4"]

DEFAULT_CONFIG = {
    "wan_port": None,
    "vlan_wan": DEFAULT_VLAN_WAN,
    "vlan_tr069": DEFAULT_VLAN_TR069,
    "vlan_hotspot": DEFAULT_VLAN_HOTSPOT,
    "wifi_ssid": WIFI_SSID,
    "hotspot_ssid": HOTSPOT_SSID,
    "acs_url": "",
    "acs_username": "",
    "acs_password": "",
    "tr069_username": "easycwmp",
    "tr069_password": "",
    "stock_username": "admin",
    "stock_password": "",
}

SSH_OPTS = [
    "-o", "StrictHostKeyChecking=no",
    "-o", "UserKnownHostsFile=/dev/null",
    "-o", "HostKeyAlgorithms=+ssh-ed25519",
    "-o", "HostKeyAlgorithms=+ssh-rsa",
    "-o", "PubkeyAcceptedAlgorithms=+ssh-rsa",
    "-o", "PreferredAuthentications=none",
    "-o", "PubkeyAuthentication=no",
    "-o", "ConnectTimeout=5",
]


class InstallerError(Exception):
    pass


def log(msg):
    print(msg, flush=True)


def run_cmd(cmd, input_data=None, timeout=30):
    return subprocess.run(
        cmd,
        input=input_data,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        timeout=timeout,
    )


def uci_quote(value):
    value = str(value).replace("\r", "").replace("\n", "")
    if "'" not in value:
        return "'" + value + "'"
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def load_template(name):
    path = TEMPLATES / name
    if not path.is_file():
        raise InstallerError(f"Template tidak ditemukan: {path}")
    return path.read_text(encoding="utf-8")


def profile_for(port_name):
    if port_name not in WAN_PORTS:
        raise InstallerError(f"Pilihan port WAN tidak dikenal: {port_name}")
    p = WAN_PORTS[port_name]
    lan_ports = [i for i in range(1, 5) if i != p]
    return {
        "name": port_name,
        "port": p,
        "vlan1_ports": " ".join(["6t"] + [str(x) for x in lan_ports]),
        "wan_vlan_ports": f"6t {p}t",
        "wan_led_mask": f"0x{(1 << p):02x}",
        "lan_led_mask": f"0x{(0x1e & ~(1 << p)):02x}",
        "wan_led": f"/sys/class/leds/orange:wan",
    }


def parse_vlan(value, label):
    try:
        n = int(str(value).strip())
    except Exception:
        raise InstallerError(f"{label} harus angka 2-4094.")
    if not 2 <= n <= 4094:
        raise InstallerError(f"{label} harus antara 2 dan 4094.")
    return n


def validated_vlans(cfg):
    vw = parse_vlan(cfg.get("vlan_wan"), "VLAN WAN")
    vt = parse_vlan(cfg.get("vlan_tr069"), "VLAN TR-069")
    vh = parse_vlan(cfg.get("vlan_hotspot"), "VLAN Hotspot")
    if len({vw, vt, vh}) != 3:
        raise InstallerError("VLAN WAN, TR-069, dan Hotspot harus berbeda satu sama lain.")
    return vw, vt, vh


def validate_hotspot_ssid(value):
    value = str(value or "")
    if not value:
        raise InstallerError("SSID hotspot wajib diisi.")
    if len(value.encode("utf-8")) > 32:
        raise InstallerError("SSID hotspot maksimal 32 byte.")
    if "\n" in value or "\r" in value:
        raise InstallerError("SSID hotspot tidak valid.")
    return value


def validate_acs_url(value):
    value = str(value or "").strip()
    m = re.match(r"^https?://[^\s/]+", value)
    if not m:
        raise InstallerError("ACS URL wajib diisi dan harus diawali http:// atau https://.")
    return value


def valid_ipv4(value):
    parts = str(value or "").split(".")
    if len(parts) != 4:
        return False
    return all(part.isdigit() and 0 <= int(part) <= 255 for part in parts)


def parse_ipv4_last(value):
    if not valid_ipv4(value):
        return None
    return int(value.split(".")[-1])


def normalize_lease(value):
    raw = (value or "").strip().lower()
    if not raw:
        return ""
    if re.fullmatch(r"\d+[smhdw]", raw):
        return raw
    if not raw.isdigit():
        # TP-Link XML kadang menyimpan detik (mis. 7200) atau menit
        m = re.fullmatch(r"(\d+)\s*(s|sec|secs|m|min|mins|h|hour|hours)?", raw)
        if not m:
            return ""
        raw = m.group(1)
    number = int(raw)
    if number <= 0:
        return ""
    if number >= 3600 and number % 3600 == 0:
        return f"{number // 3600}h"
    if number >= 60 and number % 60 == 0:
        return f"{number // 60}m"
    return f"{number}s"


def find_wifi_key(wlan):
    candidates = []
    for key, value in (wlan or {}).items():
        if str(key).startswith("__") or not isinstance(value, str) or not value.strip():
            continue
        kl = str(key).lower()
        if "passphrase" in kl or "presharedkey" in kl or kl.endswith("psk") or "wpapsk" in kl or "keypassphrase" in kl:
            if "mode" in kl or "number" in kl or "entry" in kl:
                continue
            candidates.append((0 if "passphrase" in kl else 1, key, value.strip()))
    candidates.sort()
    return candidates[0][2] if candidates else ""


# ---------------------------------------------------------------------------
# Backup config stock TP-Link (conf.bin) decrypt + parser
# ---------------------------------------------------------------------------

def _lztp_uncompress(src):
    if len(src) < 5:
        return None
    max_size = 4 * 1024 * 1024
    for size_endian in (">I", "<I"):
        size = struct.unpack_from(size_endian, src, 0)[0]
        if not (0 < size <= max_size):
            continue
        for bit_endian in ("<H", ">H"):
            block16_countdown = 0
            block16_dict_bits = 0
            s_p = 5

            def get_bit():
                nonlocal block16_countdown, block16_dict_bits, s_p
                if block16_countdown:
                    block16_countdown -= 1
                else:
                    if s_p + 2 > len(src):
                        raise ValueError("eof")
                    block16_dict_bits = struct.unpack_from(bit_endian, src, s_p)[0]
                    s_p += 2
                    block16_countdown = 0xF
                block16_dict_bits <<= 1
                return 1 if block16_dict_bits & 0x10000 else 0

            def get_dict_ld():
                bits = 1
                while True:
                    bits = (bits << 1) + get_bit()
                    if not get_bit():
                        break
                    if bits > max_size:
                        raise ValueError("dict overflow")
                return bits

            dst = bytearray(size)
            try:
                dst[0] = src[4]
                d_p = 1
                guard = 0
                while d_p < size:
                    guard += 1
                    if guard > size * 4 + 100:
                        raise ValueError("runaway")
                    if get_bit():
                        num_chars = get_dict_ld() + 2
                        msb = (get_dict_ld() - 2) << 8
                        lsb = src[s_p]
                        s_p += 1
                        offset = d_p - (lsb + 1 + msb)
                        if offset < 0:
                            raise ValueError("bad offset")
                        for _ in range(num_chars):
                            if d_p >= size:
                                break
                            dst[d_p] = dst[offset]
                            d_p += 1
                            offset += 1
                    else:
                        dst[d_p] = src[s_p]
                        s_p += 1
                        d_p += 1
                return bytes(dst)
            except Exception:
                continue
    return None


def decrypt_tplink_backup(data):
    xml_bytes = None
    stripped = data.lstrip(b"\xef\xbb\xbf \t\r\n")
    if stripped.startswith(b"<?xml") or b"<InternetGatewayDevice" in stripped[:4096]:
        xml_bytes = stripped
    else:
        if not data or len(data) % 8 != 0:
            raise InstallerError("Backup config stock bukan format TP-Link klasik (ukuran tidak valid)")
        try:
            from Crypto.Cipher import DES
        except Exception as error:
            raise InstallerError(f"Library dekripsi backup tidak tersedia (pip install pycryptodome): {error}")
        keys = (
            bytes.fromhex("478DA50BF9E3D2CF"),
            bytes.fromhex("478DA50FF9E3D2CB"),
        )
        for key in keys:
            plain = DES.new(key, DES.MODE_ECB).decrypt(data)
            bodies = []
            for pad in range(8):
                end = len(plain) - pad if pad else len(plain)
                if end <= 16:
                    continue
                body = plain[16:end]
                if hashlib.md5(body).digest() == plain[:16]:
                    bodies.append(body)
                    break
            if not bodies:
                bodies.append(plain[16:])
            for body in bodies:
                if body.lstrip().startswith(b"<?xml"):
                    xml_bytes = body
                    break
                out = _lztp_uncompress(body)
                if out and (out.lstrip().startswith(b"<?xml") or b"<InternetGatewayDevice" in out[:4096]):
                    xml_bytes = out
                    break
            if xml_bytes:
                break
    if not xml_bytes:
        raise InstallerError("Gagal dekripsi backup config stock (format tidak dikenali)")
    text = xml_bytes.decode("utf-8", "replace").replace("\x00", "")
    if "<InternetGatewayDevice" not in text:
        raise InstallerError("Backup config stock tidak berisi data InternetGatewayDevice")
    return text


def _xml_blocks(text, tag):
    blocks = []
    pattern = rf"<{re.escape(tag)}\b([^>]*)>(.*?)</{re.escape(tag)}>"
    for match in re.finditer(pattern, text, re.S):
        attrs = match.group(1)
        if attrs.rstrip().endswith("/"):
            continue
        blocks.append((attrs, match.group(2)))
    return blocks


def _xml_instance(attrs):
    match = re.search(r"(?:^|\s)instance\s*=\s*(?:\"(\d+)\"|'(\d+)'|(\d+))", attrs or "")
    if not match:
        return None
    return int(next(g for g in match.groups() if g is not None))


def _xml_attr_val(attrs):
    match = re.search(r"\bval\s*=\s*(?:\"([^\"]*)\"|'([^']*)'|([^\s/>]+))", attrs or "")
    if not match:
        return ""
    raw = next((g for g in match.groups() if g is not None), "")
    return html.unescape(raw).strip()


def _xml_value(block, *tags):
    for tag in tags:
        match = re.search(rf"<{re.escape(tag)}\b([^>]*)>", block or "")
        if match:
            value = _xml_attr_val(match.group(1))
            if value != "":
                return value
    return ""


def _xml_main_block(blocks, preferred_instance=1):
    if not blocks:
        return ""
    for attrs, body in blocks:
        if _xml_instance(attrs) == preferred_instance:
            return body
    return blocks[0][1]


def parse_tplink_backup_config(text):
    lan_body = _xml_main_block(_xml_blocks(text, "LANDevice"))
    if not lan_body:
        raise InstallerError("Struktur LANDevice tidak ditemukan di backup config stock")
    host_blocks = _xml_blocks(lan_body, "LANHostConfigManagement")
    host_body = host_blocks[0][1] if host_blocks else lan_body
    ip_body = _xml_main_block(_xml_blocks(host_body, "IPInterface"))
    lan_ip = _xml_value(ip_body or host_body, "IPInterfaceIPAddress", "IPAddress")
    netmask = _xml_value(ip_body or host_body, "IPInterfaceSubnetMask", "SubnetMask") or "255.255.255.0"
    dhcp_row = {
        "DHCPServerEnable": _xml_value(host_body, "DHCPServerEnable"),
        "MinAddress": _xml_value(host_body, "MinAddress"),
        "MaxAddress": _xml_value(host_body, "MaxAddress"),
        "DHCPLeaseTime": _xml_value(host_body, "DHCPLeaseTime"),
    }
    wlan_body = _xml_main_block(_xml_blocks(lan_body, "WLANConfiguration"))
    wlan_row = {
        "Enable": _xml_value(wlan_body, "Enable") or "1",
        "SSID": _xml_value(wlan_body, "SSID"),
        "Channel": _xml_value(wlan_body, "Channel"),
        "BeaconType": _xml_value(wlan_body, "BeaconType"),
        "BasicEncryptionModes": _xml_value(wlan_body, "BasicEncryptionModes"),
        "WPAAuthenticationMode": _xml_value(wlan_body, "WPAAuthenticationMode"),
        "IEEE11iAuthenticationMode": _xml_value(wlan_body, "IEEE11iAuthenticationMode"),
        "WPAEncryptionModes": _xml_value(wlan_body, "WPAEncryptionModes"),
        "IEEE11iEncryptionModes": _xml_value(wlan_body, "IEEE11iEncryptionModes"),
        "WEPEncryptionModes": _xml_value(wlan_body, "WEPEncryptionModes"),
        "X_TP_PreSharedKey": _xml_value(
            wlan_body, "X_TP_PreSharedKey", "PreSharedKey.1.KeyPassphrase",
            "PreSharedKey.1.PreSharedKey", "KeyPassphrase", "WPAPSK",
        ),
    }
    wan_candidates = []
    for _, body in _xml_blocks(text, "WANPPPConnection"):
        wan_candidates.append({
            "enable": _xml_value(body, "Enable") or "1",
            "name": _xml_value(body, "Name"),
            "username": _xml_value(body, "Username", "User", "PPPUsername"),
            "password": _xml_value(body, "Password", "Passwd", "PPPPassword"),
            "transportType": _xml_value(body, "ConnectionType", "TransportType", "X_TP_ConnectionType") or "PPPoE",
            "mtuSize": _xml_value(body, "MTUSize", "MTU", "MaxMRU"),
            "DNSServers": _xml_value(body, "DNSServers", "X_TP_DNSServers", "DNS"),
            "MACAddress": _xml_value(body, "MACAddress", "X_TP_MACAddress"),
        })
    enabled_with_user = [
        row for row in wan_candidates
        if row.get("username") and row.get("enable", "1") not in ("0", "false", "False")
    ]
    with_user = [row for row in wan_candidates if row.get("username")]
    wan_row = (enabled_with_user or with_user or wan_candidates[:1] or [{}])[0]
    return {
        "source": "backup-xml",
        "LAN_IP_INTF": [{
            "IPInterfaceIPAddress": lan_ip,
            "IPInterfaceSubnetMask": netmask,
            "X_TP_MACAddress": wan_row.get("MACAddress") or "",
        }],
        "LAN_HOST_CFG": [dhcp_row],
        "WAN_PPP_CONN": [wan_row],
        "LAN_WLAN": [wlan_row],
    }


def _row(row, *names):
    lowered = {str(k).lower(): str(v).strip() for k, v in (row or {}).items() if not str(k).startswith("__")}
    for name in names:
        if name.lower() in lowered:
            return lowered[name.lower()]
    return ""


def default_profile(cfg=None):
    cfg = cfg or {}
    return {
        "lan_ip": "192.168.0.1",
        "lan_netmask": "255.255.255.0",
        "dhcp_start": 100,
        "dhcp_limit": 100,
        "dhcp_leasetime": "2h",
        "pppoe_username": "",
        "pppoe_password": "",
        "pppoe_mtu": 1480,
        "pppoe_dns": [],
        "wifi_ssid": cfg.get("wifi_ssid") or WIFI_SSID,
        "wifi_key": "",
        "wifi_encryption": "none",
        "wifi_channel": "6",
    }


def derive_stock_profile(raw, cfg=None):
    """Ambil kredensial & setting utama dari config firmware stock (conf.bin)."""
    profile = default_profile(cfg)
    lan_row = (raw.get("LAN_IP_INTF") or [{}])[0]
    lan_ip = _row(lan_row, "IPInterfaceIPAddress", "IPAddress")
    netmask = _row(lan_row, "IPInterfaceSubnetMask", "SubnetMask")
    if valid_ipv4(lan_ip):
        profile["lan_ip"] = lan_ip
    if valid_ipv4(netmask):
        profile["lan_netmask"] = netmask

    host_row = (raw.get("LAN_HOST_CFG") or [{}])[0]
    start_last = parse_ipv4_last(_row(host_row, "MinAddress"))
    end_last = parse_ipv4_last(_row(host_row, "MaxAddress"))
    if start_last is not None and end_last is not None and end_last >= start_last:
        profile["dhcp_start"] = start_last
        profile["dhcp_limit"] = end_last - start_last + 1
    lease = normalize_lease(_row(host_row, "DHCPLeaseTime"))
    if lease:
        profile["dhcp_leasetime"] = lease

    wan_row = (raw.get("WAN_PPP_CONN") or [{}])[0]
    profile["pppoe_username"] = _row(wan_row, "username", "user", "pppusername")
    profile["pppoe_password"] = _row(wan_row, "password", "passwd", "ppppassword")
    try:
        mtu = int(re.sub(r"[^0-9]", "", _row(wan_row, "mtuSize", "mtu")) or "1480")
    except Exception:
        mtu = 1480
    profile["pppoe_mtu"] = mtu if 576 <= mtu <= 1492 else 1480
    dns_values = []
    for token in re.split(r"[,\s]+", _row(wan_row, "DNSServers", "X_TP_DNSServers", "DNS")):
        token = token.strip()
        if valid_ipv4(token) and token != "0.0.0.0" and token not in dns_values:
            dns_values.append(token)
    profile["pppoe_dns"] = dns_values[:2]

    wlan_row = (raw.get("LAN_WLAN") or [{}])[0]
    ssid = _row(wlan_row, "SSID", "ssid")
    if ssid:
        profile["wifi_ssid"] = ssid
    key = find_wifi_key(wlan_row)
    beacon = _row(wlan_row, "BeaconType").lower()
    basic = _row(wlan_row, "BasicEncryptionModes").lower()
    wpa = _row(wlan_row, "WPAAuthenticationMode").lower()
    rsn = _row(wlan_row, "IEEE11iAuthenticationMode").lower()
    auth_psk = ("psk" in rsn) or ("psk" in wpa) or (not rsn and not wpa)
    wep = "wep" in basic or "wep" in _row(wlan_row, "WEPEncryptionModes").lower()
    if wep:
        encryption = "none"
        key = ""
    elif beacon in ("basic", "none", "") and basic in ("none", "") and not auth_psk:
        encryption = "none"
        key = ""
    elif "11i" in beacon and auth_psk:
        encryption = "psk2"
    elif "wpaand11i" in beacon and auth_psk:
        encryption = "psk-mixed"
    elif beacon == "wpa" and auth_psk:
        encryption = "psk"
    elif auth_psk:
        encryption = "psk2"
    else:
        encryption = "none"
        key = ""
    profile["wifi_encryption"] = encryption
    profile["wifi_key"] = key
    channel = _row(wlan_row, "Channel")
    if channel.isdigit() and 1 <= int(channel) <= 14:
        profile["wifi_channel"] = channel
    return profile


def sanitize_hostname(username):
    hostname = re.sub(r"[^A-Za-z0-9-]+", "-", str(username or "").strip()).strip("-")[:63]
    return hostname or "OpenWrt"


def generate_network(port_name, cfg, profile=None):
    pr = profile_for(port_name)
    profile = profile or default_profile(cfg)
    vw, vt, vh = validated_vlans(cfg)
    pppoe = {
        "username": profile.get("pppoe_username") or "",
        "password": profile.get("pppoe_password") or "",
        "mtu": int(profile.get("pppoe_mtu") or 1480),
        "dns": [d for d in (profile.get("pppoe_dns") or []) if valid_ipv4(d)],
    }
    # DNS WAN mengikuti PPPoE server; jangan menyalin custom DNS dari stock.
    wan_extra = "\toption peerdns '1'\n"
    pppd_options = f"mtu {pppoe['mtu']} mru {pppoe['mtu']}"
    wan_extra += f"\toption pppd_options {uci_quote(pppd_options)}\n"
    return f"""config interface 'loopback'
\toption ifname 'lo'
\toption proto 'static'
\toption ipaddr '127.0.0.1'
\toption netmask '255.0.0.0'

config interface 'lan'
\toption type 'bridge'
\toption ifname 'eth0.1'
\toption proto 'static'
\toption ipaddr {uci_quote(profile.get('lan_ip') or '192.168.1.1')}
\toption netmask {uci_quote(profile.get('lan_netmask') or '255.255.255.0')}
\toption delegate '0'

config interface 'wan'
\toption proto 'pppoe'
\toption username {uci_quote(pppoe['username'])}
\toption password {uci_quote(pppoe['password'])}
\toption ipv6 '0'
{wan_extra}\toption ifname 'eth0.{vw}'

config switch
\toption name 'switch0'
\toption reset '1'
\toption enable_vlan '1'

config switch_vlan
\toption device 'switch0'
\toption vlan '1'
\toption ports '{pr["vlan1_ports"]}'

config switch_vlan
\toption device 'switch0'
\toption ports '{pr["wan_vlan_ports"]}'
\toption vlan '{vw}'
\toption description 'PPPoE'

config switch_vlan
\toption device 'switch0'
\toption ports '{pr["wan_vlan_ports"]}'
\toption vlan '{vt}'
\toption description 'TR069'

config switch_vlan
\toption device 'switch0'
\toption ports '{pr["wan_vlan_ports"]}'
\toption vlan '{vh}'
\toption description 'Hotspot'

config interface 'tr069'
\toption proto 'dhcp'
\toption ifname 'eth0.{vt}'
\toption delegate '0'

config interface 'hotspot'
\toption proto 'none'
\toption ifname 'eth0.{vh}'
\toption delegate '0'
\toption type 'bridge'
"""


def generate_system(port_name, profile=None):
    pr = profile_for(port_name)
    profile = profile or {}
    hostname = sanitize_hostname(profile.get("pppoe_username"))
    return f"""config system
\toption ttylogin '0'
\toption log_size '64'
\toption urandom_seed '0'
\toption hostname {uci_quote(hostname)}
\toption zonename 'Asia/Jakarta'
\toption timezone 'WIB-7'
\toption log_proto 'udp'
\toption conloglevel '8'
\toption cronloglevel '5'

config timeserver 'ntp'
\tlist server '0.openwrt.pool.ntp.org'
\tlist server '1.openwrt.pool.ntp.org'
\tlist server '2.openwrt.pool.ntp.org'
\tlist server '3.openwrt.pool.ntp.org'

config led
\toption name 'wlan'
\toption sysfs 'green:wlan'
\toption trigger 'netdev'
\toption dev 'wlan0'
\tlist mode 'link'
\tlist mode 'tx'
\tlist mode 'rx'

config led
\toption name 'wan'
\toption trigger 'switch0'
\toption port_mask '{pr["wan_led_mask"]}'
\toption sysfs 'green:power'

config led
\toption sysfs 'green:lan'
\toption default '0'
\toption trigger 'switch0'
\toption port_mask '{pr["lan_led_mask"]}'
\toption name 'lan'

config led 'led_wan_orange'
\toption name 'wan-orange'
\toption sysfs 'orange:wan'
\toption trigger 'none'
\toption default '0'
"""


def generate_wan_led(port_name):
    pr = profile_for(port_name)
    script = load_template("wan-led")
    script = script.replace("switch port 0", f"switch port {pr['port']}")
    script = script.replace("PORT=0", f"PORT={pr['port']}")
    return script


def generate_wireless(cfg, profile=None):
    profile = profile or default_profile(cfg)
    hotspot = validate_hotspot_ssid(cfg.get("hotspot_ssid") or HOTSPOT_SSID)
    encryption = profile.get("wifi_encryption") or "none"
    key = profile.get("wifi_key") or ""
    key_line = f"\toption key {uci_quote(key)}\n" if encryption != "none" and key else ""
    channel = str(profile.get("wifi_channel") or "6")
    return f"""config wifi-device 'radio0'
\toption type 'mac80211'
\toption channel {uci_quote(channel)}
\toption hwmode '11g'
\toption path 'platform/10300000.wmac'
\toption htmode 'HT20'
\toption legacy_rates '0'
\toption noscan '1'

config wifi-iface 'default_radio0'
\toption device 'radio0'
\toption network 'lan'
\toption mode 'ap'
\toption ssid {uci_quote(profile.get('wifi_ssid') or WIFI_SSID)}
\toption encryption {uci_quote(encryption)}
{key_line}
config wifi-iface 'wifinet1'
\toption device 'radio0'
\toption mode 'ap'
\toption ssid {uci_quote(hotspot)}
\toption encryption 'none'
\toption network 'hotspot'
"""


def generate_dhcp(profile=None):
    profile = profile or {}
    start = int(profile.get("dhcp_start") or 100)
    limit = int(profile.get("dhcp_limit") or 100)
    leasetime = profile.get("dhcp_leasetime") or "2h"
    return f"""config dnsmasq
\toption domainneeded '1'
\toption boguspriv '1'
\toption filterwin2k '0'
\toption localise_queries '1'
\toption rebind_protection '1'
\toption rebind_localhost '1'
\toption local '/lan/'
\toption domain 'lan'
\toption expandhosts '1'
\toption nonegcache '0'
\toption authoritative '1'
\toption readethers '1'
\toption leasefile '/tmp/dhcp.leases'
\toption resolvfile '/tmp/resolv.conf.d/resolv.conf.auto'
\toption nonwildcard '1'
\toption localservice '1'

config dhcp 'lan'
\toption interface 'lan'
\toption start {uci_quote(str(start))}
\toption limit {uci_quote(str(limit))}
\toption leasetime {uci_quote(leasetime)}

config dhcp 'wan'
\toption interface 'wan'
\toption ignore '1'
"""


def generate_tr069(cfg, redact=False):
    vw, vt, vh = validated_vlans(cfg)
    def val(key):
        if redact:
            return "<redacted>"
        return cfg.get(key, "")

    return f"""config local 'local'
\toption enable '1'
\toption interface 'eth0.{vt}'
\toption port '7547'
\toption ubus_socket '/var/run/ubus.sock'
\toption authentication 'Digest'
\toption logging_level '3'
\toption datamodel 'both'
\toption allow_firmware_upgrade '0'
\toption firmware_keep_config '1'
\toption username {uci_quote(val('tr069_username'))}
\toption password {uci_quote(val('tr069_password'))}

config acs 'acs'
\toption periodic_enable '1'
\toption periodic_interval '200'
\toption http100continue_disable '1'
\toption ssl_verify '1'
\toption ssl_cacert '/etc/ssl/certs/ca-certificates.crt'
\toption url {uci_quote(val('acs_url'))}
\toption username {uci_quote(val('acs_username'))}
\toption password {uci_quote(val('acs_password'))}

config device 'device'
\toption manufacturer 'OpenWrt'
\toption hardware_version '1.0'
\toption product_class 'TP-Link_TL-WR840N_v6.2'
\toption oui 'FFFFFF'
\toption serial_number ''
\toption software_version ''
"""


def verify_assets():
    manifest = ASSETS / "SHA256SUMS"
    if not manifest.is_file():
        raise InstallerError(f"Manifest asset tidak ditemukan: {manifest}")
    errors = []
    for line in manifest.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        parts = line.split("  ", 1)
        if len(parts) != 2:
            continue
        expected, rel = parts
        path = ASSETS / rel
        if not path.is_file():
            errors.append(f"hilang: {rel}")
            continue
        got = sha256_file(path)
        if got != expected:
            errors.append(f"checksum beda: {rel}")
    if errors:
        raise InstallerError("Verifikasi asset gagal: " + "; ".join(errors))
    if not FIRMWARE_FILE.is_file():
        raise InstallerError("Firmware asset tidak ditemukan")
    if sha256_file(FIRMWARE_FILE) != EXPECTED_FIRMWARE_SHA256:
        raise InstallerError("SHA256 firmware tidak sesuai ekspektasi")


def load_config(path):
    cfg = dict(DEFAULT_CONFIG)
    if path.is_file():
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except Exception as e:
            raise InstallerError(f"Config tidak bisa dibaca: {path}: {e}")
        if isinstance(data, dict):
            cfg.update(data)
    return cfg


def save_config(path, cfg):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        os.chmod(path.parent, 0o700)
    except OSError:
        pass
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
    os.chmod(tmp, 0o600)
    os.replace(tmp, path)


def prompt_wan_port(current=None):
    print("\nPilih port WAN:")
    for i, name in enumerate(WAN_ORDER, 1):
        print(f"  [{i}] {WAN_LABELS[name]}")
    hint = ""
    if current in WAN_PORTS:
        hint = f" (Enter = {WAN_LABELS[current]} tersimpan)"
    while True:
        ans = input(f"Pilihan [1-5]{hint}: ").strip().lower()
        if ans == "" and current in WAN_PORTS:
            return current
        if ans in WAN_PORTS:
            return ans
        if ans.isdigit() and 1 <= int(ans) <= 5:
            return WAN_ORDER[int(ans) - 1]
        print("Pilihan tidak valid.")


def prompt_text(label, existing=None, default=None):
    cur = existing or default
    hint = f" [{cur}]" if cur else ""
    value = input(f"{label}{hint}: ").strip()
    if value:
        return value
    if existing:
        return existing
    if default:
        return default
    return ""


def prompt_secret(label, existing=None, default=None):
    hint = ""
    if existing:
        hint = " [Enter = pakai nilai tersimpan]"
    elif default:
        hint = f" [Enter = default {default}]"
    while True:
        value = getpass.getpass(f"{label}{hint}: ")
        if value:
            return value
        if existing:
            return existing
        if default:
            return default
        print("Nilai tidak boleh kosong.")


def prompt_required_text(label):
    while True:
        value = input(f"{label}: ").strip()
        if value:
            return value
        print("Nilai tidak boleh kosong.")


def prompt_vlan_required(label, default=None):
    hint = f" [{default}]" if default is not None else ""
    while True:
        value = input(f"{label} (2-4094){hint}: ").strip()
        if not value and default is not None:
            return parse_vlan(default, label)
        try:
            return parse_vlan(value, label)
        except InstallerError as e:
            print(e)


def prompt_hotspot_ssid_required(default=HOTSPOT_SSID):
    while True:
        value = input(f"SSID hotspot (maks 32 karakter) [{default}]: ").strip() or default
        try:
            return validate_hotspot_ssid(value)
        except InstallerError as e:
            print(e)


def prompt_acs_url_required():
    while True:
        value = input("ACS URL (wajib, http:// atau https://): ").strip()
        try:
            return validate_acs_url(value)
        except InstallerError as e:
            print(e)


def ensure_credentials(cfg, path, noninteractive=False, reconfigure=False, dry_run=False):
    required = [
        "tr069_username", "tr069_password",
        "acs_username", "acs_password",
        "stock_username", "stock_password",
    ]
    if dry_run:
        for k in required:
            if not cfg.get(k):
                cfg[k] = f"<{k.upper()}>"
        return cfg
    missing = [k for k in required if not cfg.get(k)]
    if noninteractive:
        if missing or reconfigure:
            raise InstallerError(
                "Config non-interaktif belum lengkap: " + ", ".join(missing or required) +
                f". Lengkapi {path} terlebih dahulu."
            )
        return cfg
    if not missing and not reconfigure:
        return cfg
    log("\n[Kredensial TR-069 / ACS / Stock]")
    log("TR-069 local = autentikasi Connection Request dari ACS (bukan login web GenieACS).")
    log("Username default 'easycwmp'; password bebas / default pabrik easycwmp adalah 'easycwmp'.")
    cfg["tr069_username"] = prompt_text("TR-069 local username", cfg.get("tr069_username"), "easycwmp")
    cfg["tr069_password"] = prompt_secret("TR-069 local password", cfg.get("tr069_password"), "easycwmp")
    if reconfigure or not cfg.get("acs_username"):
        if cfg.get("acs_username"):
            cfg["acs_username"] = prompt_text("ACS username", cfg.get("acs_username"))
        else:
            cfg["acs_username"] = prompt_required_text("ACS username")
    if reconfigure or not cfg.get("acs_password"):
        cfg["acs_password"] = prompt_secret("ACS password", cfg.get("acs_password"))
    log("\n[Login web stock TP-Link]")
    cfg["stock_username"] = prompt_text("Stock username", cfg.get("stock_username"), "admin")
    cfg["stock_password"] = prompt_secret("Stock admin password", cfg.get("stock_password"))
    save_config(path, cfg)
    return cfg


def add_tar_file(tar, path, data, mode=0o644, dirs=None):
    path = path.lstrip("/")
    parts = path.split("/")
    if dirs is None:
        dirs = set()
    cur = ""
    for part in parts[:-1]:
        cur = f"{cur}/{part}" if cur else part
        if cur not in dirs:
            info = tarfile.TarInfo(cur)
            info.type = tarfile.DIRTYPE
            info.mode = 0o755
            info.uid = 0
            info.gid = 0
            info.uname = "root"
            info.gname = "root"
            info.mtime = int(time.time())
            tar.addfile(info)
            dirs.add(cur)
    info = tarfile.TarInfo(path)
    info.mode = mode
    info.uid = 0
    info.gid = 0
    info.uname = "root"
    info.gname = "root"
    info.mtime = int(time.time())
    if isinstance(data, str):
        data = data.encode("utf-8")
    info.size = len(data)
    tar.addfile(info, io.BytesIO(data))


def build_bundle(port_name, cfg, profile=None):
    profile = profile or default_profile(cfg)
    buf = io.BytesIO()
    dirs = set()
    with tarfile.open(fileobj=buf, mode="w") as tar:
        add_tar_file(tar, "etc/config/network", generate_network(port_name, cfg, profile), 0o600, dirs)
        add_tar_file(tar, "etc/config/system", generate_system(port_name, profile), 0o600, dirs)
        add_tar_file(tar, "etc/config/tr069", generate_tr069(cfg), 0o600, dirs)
        add_tar_file(tar, "etc/config/wireless", generate_wireless(cfg, profile), 0o600, dirs)
        add_tar_file(tar, "etc/config/dhcp", generate_dhcp(profile), 0o600, dirs)
        add_tar_file(tar, "etc/config/firewall", load_template("firewall"), 0o600, dirs)
        add_tar_file(tar, "etc/init.d/wan-led", generate_wan_led(port_name), 0o755, dirs)
        for path in sorted(TR069_ASSETS.rglob("*")):
            if not path.is_file():
                continue
            rel = path.relative_to(TR069_ASSETS).as_posix()
            mode = stat.S_IMODE(path.stat().st_mode)
            add_tar_file(tar, rel, path.read_bytes(), mode, dirs)
    return buf.getvalue()


class SimpleWebSocket:
    def __init__(self, url, timeout=20):
        m = re.match(r"^ws://([^/:]+):(\d+)(/.*)$", url)
        if not m:
            raise InstallerError(f"URL WebSocket tidak valid: {url}")
        host, port, path = m.group(1), int(m.group(2)), m.group(3)
        self.sock = socket.create_connection((host, port), timeout=timeout)
        self.sock.settimeout(timeout)
        self.buf = b""
        key = base64.b64encode(os.urandom(16)).decode("ascii")
        req = (
            f"GET {path} HTTP/1.1\r\n"
            f"Host: {host}:{port}\r\n"
            "Upgrade: websocket\r\n"
            "Connection: Upgrade\r\n"
            f"Sec-WebSocket-Key: {key}\r\n"
            "Sec-WebSocket-Version: 13\r\n\r\n"
        )
        self.sock.sendall(req.encode("ascii"))
        while b"\r\n\r\n" not in self.buf:
            chunk = self.sock.recv(4096)
            if not chunk:
                raise InstallerError("Koneksi WebSocket ditutup saat handshake")
            self.buf += chunk
        head, self.buf = self.buf.split(b"\r\n\r\n", 1)
        if b" 101 " not in head.split(b"\r\n", 1)[0]:
            raise InstallerError("Handshake WebSocket CDP gagal")

    def _read_exact(self, n):
        while len(self.buf) < n:
            chunk = self.sock.recv(max(4096, n - len(self.buf)))
            if not chunk:
                raise InstallerError("Koneksi WebSocket CDP terputus")
            self.buf += chunk
        out, self.buf = self.buf[:n], self.buf[n:]
        return out

    def _send_frame(self, opcode, payload=b""):
        if isinstance(payload, str):
            payload = payload.encode("utf-8")
        b1 = 0x80 | (opcode & 0x0F)
        mask = os.urandom(4)
        n = len(payload)
        header = bytes([b1])
        if n < 126:
            header += bytes([0x80 | n])
        elif n < 65536:
            header += bytes([0x80 | 126]) + struct.pack(">H", n)
        else:
            header += bytes([0x80 | 127]) + struct.pack(">Q", n)
        masked = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
        self.sock.sendall(header + mask + masked)

    def send_text(self, text):
        self._send_frame(0x1, text)

    def recv_text(self):
        while True:
            b1, b2 = self._read_exact(2)
            opcode = b1 & 0x0F
            masked = bool(b2 & 0x80)
            n = b2 & 0x7F
            if n == 126:
                n = struct.unpack(">H", self._read_exact(2))[0]
            elif n == 127:
                n = struct.unpack(">Q", self._read_exact(8))[0]
            mask = self._read_exact(4) if masked else None
            payload = self._read_exact(n)
            if mask:
                payload = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
            if opcode == 0x9:
                self._send_frame(0xA, payload)
                continue
            if opcode == 0x8:
                raise InstallerError("WebSocket CDP ditutup")
            if opcode in (0x1, 0x2):
                return payload.decode("utf-8", errors="replace")

    def close(self):
        try:
            self.sock.close()
        except OSError:
            pass


class CDPClient:
    def __init__(self, ws):
        self.ws = ws
        self.next_id = 1

    def call(self, method, params=None, timeout=20):
        msg_id = self.next_id
        self.next_id += 1
        self.ws.send_text(json.dumps({"id": msg_id, "method": method, "params": params or {}}))
        deadline = time.time() + timeout
        while time.time() < deadline:
            msg = json.loads(self.ws.recv_text())
            if msg.get("id") != msg_id:
                continue
            if "error" in msg:
                raise InstallerError(f"CDP error {method}: {msg['error']}")
            return msg.get("result", {})
        raise InstallerError(f"CDP timeout: {method}")

    def evaluate(self, expression, await_promise=False):
        res = self.call(
            "Runtime.evaluate",
            {
                "expression": expression,
                "returnByValue": True,
                "awaitPromise": await_promise,
                "userGesture": True,
            },
        )
        if res.get("exceptionDetails"):
            raise InstallerError("CDP JS exception: " + str(res["exceptionDetails"])[:300])
        return res.get("result", {}).get("value")


def find_chrome():
    candidates = [
        os.environ.get("CHROME_BIN"),
        "/opt/google/chrome/chrome",
        shutil.which("google-chrome"),
        shutil.which("chromium"),
        shutil.which("chromium-browser"),
        "/usr/bin/google-chrome",
    ]
    for c in candidates:
        if c and Path(c).is_file() and os.access(c, os.X_OK):
            return c
    raise InstallerError(
        "Chrome/Chromium tidak ditemukan. Stock firmware UI baru membutuhkan Chrome "
        "headless; install google-chrome/chromium atau set CHROME_BIN."
    )


def free_local_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    return port


def local_json(port, path, timeout=2):
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=timeout)
    try:
        conn.request("GET", path)
        resp = conn.getresponse()
        data = resp.read()
        return resp.status, data
    finally:
        conn.close()


def browser_stock_login(username, password, host=STOCK_HOST, timeout=25):
    chrome = find_chrome()
    profile = tempfile.mkdtemp(prefix="wr8400-chrome-")
    port = free_local_port()
    env = os.environ.copy()
    for key in ("DISPLAY", "WAYLAND_DISPLAY", "XAUTHORITY"):
        env.pop(key, None)
    cmd = [
        chrome,
        "--headless=new", "--no-sandbox", "--disable-gpu",
        "--disable-dev-shm-usage", "--no-first-run", "--ozone-platform=headless",
        f"--remote-debugging-port={port}", "--remote-allow-origins=*",
        f"--user-data-dir={profile}", "--window-size=1280,900", "about:blank",
    ]
    proc = subprocess.Popen(
        cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL, env=env, start_new_session=True,
    )
    ws = None
    try:
        target = None
        deadline = time.time() + 12
        while time.time() < deadline:
            try:
                st, data = local_json(port, "/json/list")
                if st == 200:
                    targets = json.loads(data.decode("utf-8"))
                    for t in targets:
                        if t.get("type") == "page" and t.get("webSocketDebuggerUrl"):
                            target = t
                            break
                if target:
                    break
            except Exception:
                pass
            time.sleep(0.3)
        if not target:
            raise InstallerError("Gagal menjalankan Chrome headless untuk login stock.")
        ws = SimpleWebSocket(target["webSocketDebuggerUrl"], timeout=timeout)
        cdp = CDPClient(ws)
        cdp.call("Page.enable")
        cdp.call("Runtime.enable")
        cdp.call("Network.enable")
        cdp.call("Network.clearBrowserCookies")
        cdp.call("Page.navigate", {"url": f"http://{host}/"})
        deadline = time.time() + 15
        while time.time() < deadline:
            try:
                if cdp.evaluate('document.readyState === "complete" && !!document.getElementById("userName")'):
                    break
            except Exception:
                pass
            time.sleep(0.3)
        expr = f"""(() => {{
            const u = document.getElementById('userName');
            const p = document.getElementById('pcPassword');
            if (!u || !p) return false;
            u.value = {json.dumps(username)};
            p.value = {json.dumps(password)};
            u.dispatchEvent(new Event('input', {{bubbles: true}}));
            p.dispatchEvent(new Event('input', {{bubbles: true}}));
            if (typeof PCSubWin === 'function') PCSubWin();
            else {{ const b = document.getElementById('loginBtn'); if (b) b.click(); }}
            return true;
        }})()"""
        if not cdp.evaluate(expr):
            raise InstallerError("Form login stock UI baru tidak ditemukan.")
        deadline = time.time() + 15
        session_id = None
        while time.time() < deadline:
            try:
                res = cdp.call("Network.getAllCookies")
                for ck in res.get("cookies", []):
                    if ck.get("name") == "JSESSIONID" and ck.get("value"):
                        session_id = ck["value"]
                        break
            except Exception:
                pass
            if session_id:
                break
            time.sleep(0.4)
        if not session_id:
            raise InstallerError(
                "Login stock UI baru gagal. Periksa username/password stock "
                "atau jalankan dengan --reconfigure."
            )
        return session_id
    finally:
        if ws:
            ws.close()
        try:
            os.killpg(proc.pid, signal.SIGTERM)
        except Exception:
            pass
        try:
            proc.wait(timeout=3)
        except Exception:
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except Exception:
                pass
        shutil.rmtree(profile, ignore_errors=True)


class StockClient:
    def __init__(self, host, username, password, timeout=15):
        self.host = host
        self.timeout = timeout
        token = base64.b64encode(f"{username}:{password}".encode("utf-8")).decode("ascii")
        self.cookie = f"Authorization=Basic {token}"

    def use_session(self, session_id):
        self.cookie = f"JSESSIONID={session_id}"

    def is_new_ui(self):
        status, data = self.request("GET", "/", timeout=10)
        if status != 200:
            return False
        return b"cryptoJS.min.js" in data or b"tpEncrypt.js" in data

    def request(self, method, path, body=None, headers=None, timeout=30):
        conn = http.client.HTTPConnection(self.host, 80, timeout=timeout)
        h = {
            "Cookie": self.cookie,
            "User-Agent": "Mozilla/5.0 (wr840n-installer)",
            "Referer": f"http://{self.host}/",
        }
        if headers:
            h.update(headers)
        try:
            conn.request(method, path, body=body, headers=h)
            resp = conn.getresponse()
            data = resp.read()
            return resp.status, data
        finally:
            conn.close()

    def device_info(self):
        body = (
            "[IGD_DEV_INFO#0,0,0,0,0,0#0,0,0,0,0,0]0,2\r\n"
            "softwareVersion=\r\nhardwareVersion=\r\nupTime="
        ).encode("utf-8")
        status, data = self.request(
            "POST",
            "/cgi?1=IGD_DEV_INFO",
            body=body,
            headers={
                "Content-Type": "text/plain",
                "Referer": f"http://{self.host}/main/status.htm",
            },
            timeout=10,
        )
        text = data.decode("utf-8", errors="replace")
        if status != 200 or "hardwareVersion=" not in text:
            raise InstallerError(
                "Login web stock gagal atau firmware stock belum didukung (respons status %s)." % status
            )
        sw = re.search(r"^softwareVersion=(.*)$", text, re.M)
        hw = re.search(r"^hardwareVersion=(.*)$", text, re.M)
        if not sw or not hw:
            raise InstallerError("Tidak bisa membaca versi stock.")
        return hw.group(1).strip(), sw.group(1).strip()

    def backup_config(self):
        status, data = self.request(
            "GET",
            "/cgi/conf.bin",
            headers={"Referer": f"http://{self.host}/main/backNRestore.htm"},
            timeout=20,
        )
        if status != 200 or not data:
            raise InstallerError("Gagal backup config stock.")
        return data

    def upload_firmware(self, fw_path):
        boundary = "----wr8400installer" + hashlib.md5(os.urandom(16)).hexdigest()
        fname = Path(fw_path).name
        fw = Path(fw_path).read_bytes()
        pre = (
            f"--{boundary}\r\n"
            f'Content-Disposition: form-data; name="filename"; filename="{fname}"\r\n'
            "Content-Type: application/octet-stream\r\n\r\n"
        ).encode("utf-8")
        body = pre + fw + f"\r\n--{boundary}--\r\n".encode("utf-8")
        status, data = self.request(
            "POST",
            "/cgi/softup",
            body=body,
            headers={
                "Content-Type": f"multipart/form-data; boundary={boundary}",
                "Referer": f"http://{self.host}/main/softup.htm",
            },
            timeout=150,
        )
        text = data.decode("utf-8", errors="replace")
        if status != 200 or "OK" not in text:
            raise InstallerError(f"Upload firmware ditolak stock (status {status}): {text[:200]}")
        return text

    def trigger_burn(self):
        try:
            self.request(
                "GET",
                "/cgi/softburn",
                headers={"Referer": f"http://{self.host}/main/softup.htm"},
                timeout=6,
            )
        except (socket.timeout, TimeoutError, http.client.HTTPException, OSError):
            pass

    def restore_config(self, conf_bytes):
        boundary = "----wr840nconf" + hashlib.md5(os.urandom(16)).hexdigest()
        pre = (
            f"--{boundary}\r\n"
            'Content-Disposition: form-data; name="filename"; filename="conf.bin"\r\n'
            "Content-Type: application/octet-stream\r\n\r\n"
        ).encode("utf-8")
        body = pre + conf_bytes + f"\r\n--{boundary}--\r\n".encode("utf-8")
        status, data = self.request(
            "POST",
            "/cgi/confup",
            body=body,
            headers={
                "Content-Type": f"multipart/form-data; boundary={boundary}",
                "Referer": f"http://{self.host}/main/backNRestore.htm",
            },
            timeout=60,
        )
        if status != 200:
            raise InstallerError(f"Restore conf.bin ditolak stock (HTTP {status}): {data[:160]!r}")
        return True


def iface_ipv4(iface):
    out = run_cmd(["ip", "-4", "-o", "addr", "show", "dev", iface], timeout=5).stdout.decode("utf-8", errors="replace")
    ips = []
    for line in out.splitlines():
        m = re.search(r"\binet\s+(\d+\.\d+\.\d+\.\d+)/", line)
        if m:
            ips.append(m.group(1))
    return ips


def iface_carrier(iface):
    try:
        return (Path("/sys/class/net") / iface / "carrier").read_text().strip() == "1"
    except OSError:
        return False


def default_route_iface():
    out = run_cmd(["ip", "route", "show", "default"], timeout=5).stdout.decode("utf-8", errors="replace")
    m = re.search(r"\bdev\s+(\S+)", out)
    return m.group(1) if m else None


def ethernet_interfaces():
    out = []
    for p in sorted(Path("/sys/class/net").iterdir()):
        name = p.name
        try:
            typ = (p / "type").read_text().strip()
        except OSError:
            continue
        if typ != "1":
            continue
        if name.startswith(("wl", "wlan", "docker", "veth")):
            continue
        out.append(name)
    return out


def route_dev_for(ip):
    out = run_cmd(["ip", "route", "get", ip], timeout=5).stdout.decode("utf-8", errors="replace")
    m = re.search(r"\bdev\s+(\S+)", out)
    return m.group(1) if m else None


def interface_inventory():
    parts = []
    for name in ethernet_interfaces():
        ips = iface_ipv4(name)
        parts.append(f"{name} ip={','.join(ips) or '-'} carrier={'up' if iface_carrier(name) else 'down'}")
    return "; ".join(parts) or "(tidak ada Ethernet)"


def detect_interface(explicit=None, target="stock"):
    if explicit:
        if not Path("/sys/class/net", explicit).exists():
            raise InstallerError(f"Interface tidak ditemukan: {explicit}")
        return explicit
    all_eth = ethernet_interfaces()
    default_dev = default_route_iface()
    if target == "openwrt":
        for name in all_eth:
            if any(ip.startswith("192.168.1.") for ip in iface_ipv4(name)):
                return name
        rdev = route_dev_for(OPENWRT_HOST)
        if rdev in all_eth and iface_carrier(rdev):
            return rdev
    for name in all_eth:
        if any(ip.startswith("192.168.0.") for ip in iface_ipv4(name)):
            return name
    non_default = [n for n in all_eth if n != default_dev]
    up_nond = [n for n in non_default if iface_carrier(n)]
    if len(up_nond) == 1:
        return up_nond[0]
    if len(non_default) == 1:
        return non_default[0]
    if len(up_nond) > 1:
        for name in up_nond:
            log(f"[*] Mencoba mendeteksi router di {name} ...")
            renew_dhcp_once(name)
            deadline = time.time() + 10
            while time.time() < deadline:
                if any(ip.startswith("192.168.0.") for ip in iface_ipv4(name)):
                    return name
                time.sleep(1)
        raise InstallerError(
            "Tidak ada kandidat yang mendapat DHCP 192.168.0.x. Inventaris: " + interface_inventory()
        )
    if default_dev in all_eth and iface_carrier(default_dev) and (
        len(all_eth) == 1 or any(ip.startswith("192.168.0.") for ip in iface_ipv4(default_dev))
    ):
        return default_dev
    if len(all_eth) == 1:
        return all_eth[0]
    if not all_eth:
        raise InstallerError("Tidak ada interface Ethernet yang terdeteksi. Gunakan --iface.")
    raise InstallerError(
        "Tidak bisa menentukan interface otomatis. Inventaris: " + interface_inventory() +
        ". Gunakan --iface untuk memilih."
    )


def tcp_open(host, port, timeout=1.0):
    try:
        with socket.create_connection((host, port), timeout=timeout):
            return True
    except OSError:
        return False


def http_status_path(path, timeout=5):
    conn = http.client.HTTPConnection(ACTIVE_OPENWRT_HOST, 80, timeout=timeout)
    try:
        conn.request("GET", path)
        resp = conn.getresponse()
        resp.read()
        return resp.status
    finally:
        conn.close()


def wait_http_status(path, expected=200, timeout=15):
    deadline = time.time() + timeout
    last = None
    while time.time() < deadline:
        try:
            st = http_status_path(path, timeout=3)
            last = st
            if st == expected:
                return st
        except Exception as e:
            last = e
        time.sleep(1)
    if isinstance(last, Exception):
        raise last
    return last


def renew_dhcp_once(iface):
    if shutil.which("nmcli"):
        try:
            run_cmd(["nmcli", "device", "disconnect", iface], timeout=10)
        except Exception:
            pass
        time.sleep(1)
        try:
            run_cmd(["nmcli", "device", "connect", iface], timeout=25)
            return
        except subprocess.TimeoutExpired:
            return
        except Exception:
            pass
    if shutil.which("dhclient"):
        try:
            run_cmd(["dhclient", "-r", iface], timeout=10)
        except Exception:
            pass
        try:
            run_cmd(["dhclient", "-1", iface], timeout=30)
            return
        except Exception:
            pass
    if shutil.which("udhcpc"):
        try:
            run_cmd(["udhcpc", "-i", iface, "-n", "-q"], timeout=30)
        except Exception:
            pass


def ensure_subnet(iface, prefix, timeout=45):
    deadline = time.time() + timeout
    last_renew = 0
    printed = False
    while True:
        ips = iface_ipv4(iface)
        for ip in ips:
            if ip.startswith(prefix):
                return ip
        if time.time() >= deadline:
            break
        if not printed:
            log(f"[*] Menunggu DHCP {prefix}x di {iface} ...")
            printed = True
        if iface_carrier(iface) and time.time() - last_renew > 12:
            renew_dhcp_once(iface)
            last_renew = time.time()
        time.sleep(2)
    raise InstallerError(
        f"Interface {iface} tidak mendapat IP DHCP {prefix}x "
        f"(IP sekarang: {','.join(iface_ipv4(iface)) or 'tidak ada'}). "
        f"Pastikan kabel Ethernet terhubung ke LAN router dan router menyala. Inventaris: {interface_inventory()}"
    )


def ssh_cmd(command, input_data=None, timeout=30, check=True):
    cmd = ["ssh"] + SSH_OPTS + [f"root@{ACTIVE_OPENWRT_HOST}", command]
    try:
        r = subprocess.run(cmd, input=input_data, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=timeout)
    except subprocess.TimeoutExpired:
        raise InstallerError(f"SSH timeout: {command[:60]}")
    if check and r.returncode != 0:
        err = r.stderr.decode("utf-8", errors="replace").strip()
        raise InstallerError(f"SSH gagal ({r.returncode}): {command[:80]} {err[-200:]}")
    return r


def ssh_text(command, input_data=None, timeout=30, check=True):
    return ssh_cmd(command, input_data=input_data, timeout=timeout, check=check).stdout.decode("utf-8", errors="replace")


def ssh_ready():
    try:
        r = ssh_cmd("cat /etc/openwrt_release", timeout=8, check=False)
        return r.returncode == 0 and "OpenWrt" in r.stdout.decode("utf-8", errors="replace")
    except Exception:
        return False


def wait_for_openwrt(iface, timeout=180, require_version=True):
    deadline = time.time() + timeout
    last_renew = 0
    while time.time() < deadline:
        if iface_carrier(iface):
            ips = iface_ipv4(iface)
            if not any(ip.startswith("192.168.1.") for ip in ips) and time.time() - last_renew > 15:
                log("[*] Memperbarui DHCP untuk jaringan OpenWrt ...")
                renew_dhcp_once(iface)
                last_renew = time.time()
            if any(ip.startswith("192.168.1.") for ip in ips) and tcp_open(OPENWRT_HOST, 22, 1.0):
                try:
                    rel = ssh_text("cat /etc/openwrt_release", timeout=10)
                except Exception:
                    time.sleep(2)
                    continue
                if require_version and "r14731-b90a4a8e08" not in rel:
                    raise InstallerError("Router merespons tetapi bukan firmware r14731 yang diharapkan.")
                return
        time.sleep(2)
    raise InstallerError("OpenWrt tidak siap di 192.168.1.1 dalam batas waktu.")


def neighbor_mac(ip, iface):
    out = run_cmd(["ip", "neigh", "show", ip, "dev", iface], timeout=5).stdout.decode("utf-8", errors="replace")
    m = re.search(r"lladdr\s+([0-9a-fA-F:]{17})", out)
    return m.group(1).lower() if m else "unknown"


def make_backup_dir(base, mac, suffix):
    stamp = time.strftime("%Y%m%d-%H%M%S")
    safe = re.sub(r"[^0-9a-fA-F]", "", mac or "") or "unknown"
    d = Path(base) / f"{stamp}-{safe.lower()}-{suffix}"
    d.mkdir(parents=True, exist_ok=True)
    try:
        os.chmod(d, 0o700)
    except OSError:
        pass
    return d


def valid_stock_hardware(hw):
    hw = hw.strip()
    return hw in ("TL-WR840N v6 00000007", "TL-WR840N v6.2") or (
        "TL-WR840N v6" in hw and "00000007" in hw
    )


def backup_openwrt(base):
    mac = ssh_text("cat /sys/class/net/eth0/address", timeout=10).strip()
    bd = make_backup_dir(base, mac, "openwrt")
    cmd = (
        "dd if=/dev/mtd0 of=/tmp/mtd0.bin bs=1024 2>/dev/null; "
        "dd if=/dev/mtd5 of=/tmp/mtd5.bin bs=1024 2>/dev/null; "
        "{ echo '== openwrt_release =='; cat /etc/openwrt_release; echo '== uname =='; uname -a; "
        "echo '== mtd =='; cat /proc/mtd; echo '== board =='; ubus call system board; "
        "echo '== macs =='; for d in eth0 br-lan wlan0; do echo -n \"$d: \"; cat /sys/class/net/$d/address 2>/dev/null; done; "
        "} > /tmp/openwrt-info.txt"
    )
    ssh_cmd(cmd, timeout=20)
    (bd / "mtd0.bin").write_bytes(ssh_cmd("cat /tmp/mtd0.bin", timeout=20).stdout)
    (bd / "mtd5.bin").write_bytes(ssh_cmd("cat /tmp/mtd5.bin", timeout=20).stdout)
    (bd / "new-openwrt-info.txt").write_bytes(ssh_cmd("cat /tmp/openwrt-info.txt", timeout=20).stdout)
    ssh_cmd("rm -f /tmp/mtd0.bin /tmp/mtd5.bin /tmp/openwrt-info.txt", timeout=10)
    return bd, mac


def wait_for_lan_reconnect(iface, timeout=45, host=None):
    global ACTIVE_OPENWRT_HOST
    target_host = host or ACTIVE_OPENWRT_HOST
    prefix = ".".join(target_host.split(".")[:3]) + "."
    deadline = time.time() + timeout
    last_renew = 0
    while time.time() < deadline:
        if iface_carrier(iface):
            ips = iface_ipv4(iface)
            if not any(ip.startswith(prefix) for ip in ips) and time.time() - last_renew > 5:
                renew_dhcp_once(iface)
                last_renew = time.time()
            if any(ip.startswith(prefix) for ip in ips) and tcp_open(target_host, 22, 1.0):
                ACTIVE_OPENWRT_HOST = target_host
                if ssh_ready():
                    return
        time.sleep(2)
    raise InstallerError(f"Koneksi LAN ke OpenWrt ({target_host}) tidak kembali setelah perubahan jaringan.")


def deploy_config(iface, port_name, cfg, profile=None):
    pr = profile_for(port_name)
    bundle = build_bundle(port_name, cfg, profile)
    log("[*] Mengirim konfigurasi lengkap dan paket TR-069 ...")
    ssh_cmd("tar -C / -xf -", input_data=bundle, timeout=45)
    ssh_cmd(
        "ln -sf libubox.so /lib/libubox.so.20210516; "
        "ln -sf libubus.so /lib/libubus.so.20210630; "
        "if [ -f /etc/uci-defaults/99_luci-app-tr069-id ]; then sh /etc/uci-defaults/99_luci-app-tr069-id; fi; "
        "rm -f /etc/uci-defaults/99_luci-app-tr069-id; "
        "/etc/init.d/tr069 enable; /etc/init.d/wan-led enable; "
        "chmod 755 /etc/init.d/wan-led /etc/init.d/tr069 /etc/hotplug.d/iface/99-tr069 /usr/sbin/easycwmpd /usr/sbin/easycwmp",
        timeout=30,
    )
    log(f"[*] Menerapkan network/LED/WiFi untuk WAN di {WAN_LABELS[port_name]} ...")
    try:
        ssh_cmd(
            "/etc/init.d/network reload >/dev/null 2>&1; sleep 1; "
            "wifi reload >/dev/null 2>&1 || true; "
            "/etc/init.d/firewall reload >/dev/null 2>&1 || true; "
            "/etc/init.d/dnsmasq restart >/dev/null 2>&1 || true",
            timeout=25,
            check=False,
        )
    except Exception:
        pass
    time.sleep(2)
    new_host = (profile or {}).get("lan_ip") or ACTIVE_OPENWRT_HOST
    wait_for_lan_reconnect(iface, timeout=60, host=new_host)
    ssh_cmd(
        "/etc/init.d/system reload >/dev/null 2>&1 || true; "
        "/etc/init.d/led restart >/dev/null 2>&1 || true; "
        "/etc/init.d/wan-led restart >/dev/null 2>&1 || true; "
        "/etc/init.d/tr069 restart >/dev/null 2>&1 || true; "
        "rm -rf /tmp/luci-indexcache /tmp/luci-modulecache /tmp/luci-sessions; "
        "/etc/init.d/rpcd restart >/dev/null 2>&1 || true; "
        "sleep 2",
        timeout=35,
    )
    return pr


def verify_router(port_name, cfg):
    pr = profile_for(port_name)
    log("[*] Verifikasi konfigurasi router ...")
    issues = []
    vw, vt, vh = validated_vlans(cfg)
    vlan1 = ssh_text("uci -q get network.@switch_vlan[0].ports", timeout=10).strip()
    vlanwan = ssh_text("uci -q get network.@switch_vlan[1].ports", timeout=10).strip()
    vlanwan_id = ssh_text("uci -q get network.@switch_vlan[1].vlan", timeout=10).strip()
    vlantr_id = ssh_text("uci -q get network.@switch_vlan[2].vlan", timeout=10).strip()
    vlanhot_id = ssh_text("uci -q get network.@switch_vlan[3].vlan", timeout=10).strip()
    wan_if = ssh_text("uci -q get network.wan.ifname", timeout=10).strip()
    tr_if = ssh_text("uci -q get network.tr069.ifname", timeout=10).strip()
    hot_if = ssh_text("uci -q get network.hotspot.ifname", timeout=10).strip()
    if vlan1 != pr["vlan1_ports"]:
        issues.append(f"VLAN1 ports {vlan1!r} != {pr['vlan1_ports']!r}")
    if vlanwan != pr["wan_vlan_ports"]:
        issues.append(f"VLAN WAN ports {vlanwan!r} != {pr['wan_vlan_ports']!r}")
    if vlanwan_id != str(vw) or vlantr_id != str(vt) or vlanhot_id != str(vh):
        issues.append(f"VLAN id mismatch: {vlanwan_id}/{vlantr_id}/{vlanhot_id} != {vw}/{vt}/{vh}")
    if wan_if != f"eth0.{vw}":
        issues.append(f"wan ifname {wan_if!r} != eth0.{vw}")
    if tr_if != f"eth0.{vt}":
        issues.append(f"tr069 ifname {tr_if!r} != eth0.{vt}")
    if hot_if != f"eth0.{vh}":
        issues.append(f"hotspot ifname {hot_if!r} != eth0.{vh}")
    if not ssh_text("ps | grep easycwmpd | grep -v grep", timeout=10, check=False).strip():
        issues.append("easycwmpd tidak berjalan")
    if not ssh_text("ubus list tr069", timeout=10, check=False).strip():
        issues.append("ubus object tr069 tidak ada")
    if not ssh_text("ls /etc/rc.d/S97wan-led", timeout=10, check=False).strip():
        issues.append("service wan-led tidak enabled")
    oui = ssh_text("uci -q get tr069.device.oui", timeout=10).strip()
    serial = ssh_text("uci -q get tr069.device.serial_number", timeout=10).strip()
    prod = ssh_text("uci -q get tr069.device.product_class", timeout=10).strip()
    if not oui or oui == "FFFFFF":
        issues.append("OUI TR-069 belum terisi")
    if not serial:
        issues.append("serial TR-069 belum terisi")
    trigger = ssh_text("cat /sys/class/leds/orange:wan/trigger 2>/dev/null", timeout=10, check=False)
    link = ssh_text(f"swconfig dev switch0 port {pr['port']} get link 2>/dev/null", timeout=10, check=False)
    if "link:down" in link and "[timer]" not in trigger:
        issues.append("LED orange belum mode timer saat port WAN down")
    try:
        status = wait_http_status("/luci-static/resources/view/tr069/status.js", timeout=15)
        if status != 200:
            issues.append(f"LuCI status.js HTTP {status}")
    except Exception as e:
        issues.append(f"LuCI TR-069 tidak bisa diakses: {e}")
    try:
        status = wait_http_status("/", timeout=15)
        if status != 200:
            issues.append(f"LuCI HTTP {status}")
    except Exception as e:
        issues.append(f"LuCI tidak bisa diakses: {e}")
    log(f"[+] WAN port     : {WAN_LABELS[port_name]}")
    log(f"[+] VLAN 1/WAN/TR069/Hotspot: 1 / {vw} / {vt} / {vh}")
    log(f"[+] Switch ports : VLAN1={vlan1} trunk={vlanwan}")
    log(f"[+] TR-069 device: OUI={oui or '-'} serial={serial or '-'} class={prod or '-'}")
    log(f"[+] LED orange   : trigger={trigger.strip() or '-'}; WAN link={link.strip() or '-'}")
    logs = ssh_text("logread | grep -i easycwmpd | tail -6", timeout=10, check=False)
    if logs.strip():
        log("[*] Log TR-069 terakhir:")
        for line in logs.strip().splitlines()[-4:]:
            log("    " + line[:180])
    if issues:
        raise InstallerError("Verifikasi gagal: " + "; ".join(issues))
    return oui, serial


def read_openwrt_profile():
    """Baca konfigurasi yang sedang berjalan di OpenWrt (mode --openwrt-only)."""
    script = (
        "printf 'LAN_IP=%s\\n' \"$(uci -q get network.lan.ipaddr)\"; "
        "printf 'LAN_MASK=%s\\n' \"$(uci -q get network.lan.netmask)\"; "
        "printf 'DHCP_START=%s\\n' \"$(uci -q get dhcp.lan.start)\"; "
        "printf 'DHCP_LIMIT=%s\\n' \"$(uci -q get dhcp.lan.limit)\"; "
        "printf 'DHCP_LEASE=%s\\n' \"$(uci -q get dhcp.lan.leasetime)\"; "
        "printf 'PPP_USER=%s\\n' \"$(uci -q get network.wan.username)\"; "
        "printf 'PPP_PASS=%s\\n' \"$(uci -q get network.wan.password)\"; "
        "printf 'PPP_MTU=%s\\n' \"$(uci -q get network.wan.mtu)\"; "
        "printf 'PPP_DNS=%s\\n' \"$(uci -q get network.wan.dns)\"; "
        "printf 'WIFI_SSID=%s\\n' \"$(uci -q get wireless.default_radio0.ssid)\"; "
        "printf 'WIFI_KEY=%s\\n' \"$(uci -q get wireless.default_radio0.key)\"; "
        "printf 'WIFI_ENC=%s\\n' \"$(uci -q get wireless.default_radio0.encryption)\"; "
        "printf 'WIFI_CHAN=%s\\n' \"$(uci -q get wireless.radio0.channel)\""
    )
    profile = default_profile()
    try:
        res = ssh_cmd(script, timeout=20, check=False)
        text = res.stdout.decode("utf-8", "replace") if isinstance(res.stdout, bytes) else str(res.stdout or "")
        data = {}
        for line in text.splitlines():
            if "=" in line:
                k, v = line.split("=", 1)
                data[k.strip()] = v.strip()
        if valid_ipv4(data.get("LAN_IP")):
            profile["lan_ip"] = data["LAN_IP"]
        if valid_ipv4(data.get("LAN_MASK")):
            profile["lan_netmask"] = data["LAN_MASK"]
        if str(data.get("DHCP_START", "")).isdigit():
            profile["dhcp_start"] = int(data["DHCP_START"])
        if str(data.get("DHCP_LIMIT", "")).isdigit():
            profile["dhcp_limit"] = int(data["DHCP_LIMIT"])
        if data.get("DHCP_LEASE"):
            profile["dhcp_leasetime"] = data["DHCP_LEASE"]
        profile["pppoe_username"] = data.get("PPP_USER", "")
        profile["pppoe_password"] = data.get("PPP_PASS", "")
        try:
            mtu = int(re.sub(r"[^0-9]", "", data.get("PPP_MTU", "")) or "1480")
            profile["pppoe_mtu"] = mtu if 576 <= mtu <= 1492 else 1480
        except Exception:
            pass
        dns = [d for d in (data.get("PPP_DNS", "").split() or []) if valid_ipv4(d)]
        profile["pppoe_dns"] = dns[:2]
        if data.get("WIFI_SSID"):
            profile["wifi_ssid"] = data["WIFI_SSID"]
        profile["wifi_key"] = data.get("WIFI_KEY", "")
        profile["wifi_encryption"] = data.get("WIFI_ENC", "none") or "none"
        if data.get("WIFI_CHAN"):
            profile["wifi_channel"] = data["WIFI_CHAN"]
    except Exception as e:
        log(f"[!] Gagal membaca konfigurasi OpenWrt saat ini: {e}")
    return profile


def print_dry_run(port_name, cfg, args):
    pr = profile_for(port_name)
    profile = default_profile(cfg)
    vw, vt, vh = validated_vlans(cfg)
    log("=== DRY RUN ===")
    log(f"Interface     : {args.iface or '(auto-detect)'}")
    log(f"Pilihan WAN   : {WAN_LABELS[port_name]}")
    log(f"VLAN 1 (LAN)  : {pr['vlan1_ports']}")
    log(f"VLAN WAN/TR069/Hotspot: {vw} / {vt} / {vh}")
    log(f"SSID utama/Hotspot: {profile.get('wifi_ssid')} / {cfg.get('hotspot_ssid')}")
    log(f"ACS URL       : {cfg.get('acs_url')}")
    log(f"LED WAN/LAN   : {pr['wan_led_mask']} / {pr['lan_led_mask']}")
    log(f"wan-led port  : {pr['port']}")
    log("\n--- /etc/config/network ---")
    log(generate_network(port_name, cfg, profile))
    log("--- /etc/config/system ---")
    log(generate_system(port_name, profile))
    log("--- /etc/config/wireless ---")
    log(generate_wireless(cfg, profile))
    log("--- /etc/config/tr069 (redacted) ---")
    log(generate_tr069(cfg, redact=True))
    log("--- /etc/init.d/wan-led ---")
    log(generate_wan_led(port_name))
    log("Template firewall dan paket TR-069 akan disalin dari assets/.")


def run_install(args, cfg, port_name):
    verify_assets()
    iface = detect_interface(args.iface, target="stock")
    log(f"[*] Interface: {iface} (IP: {','.join(iface_ipv4(iface)) or '-'})")
    if not iface_carrier(iface):
        raise InstallerError(f"Link Ethernet {iface} tidak aktif. Periksa kabel ke LAN router stock.")
    if not any(ip.startswith("192.168.0.") for ip in iface_ipv4(iface)):
        if any(ip.startswith("192.168.1.") for ip in iface_ipv4(iface)):
            try:
                if http_status_path("/") == 200:
                    raise InstallerError(
                        f"Interface {iface} terhubung ke OpenWrt ({OPENWRT_HOST}), bukan router TP-Link stock. "
                        "Tool ini menginstall dari stock; gunakan --openwrt-only untuk menerapkan ulang konfigurasi "
                        "ke router yang sudah OpenWrt."
                    )
            except InstallerError:
                raise
            except Exception:
                pass
    ensure_subnet(iface, "192.168.0.", timeout=45)
    log("[*] Membaca informasi router stock ...")
    stock = StockClient(STOCK_HOST, cfg["stock_username"], cfg["stock_password"])
    hw, sw = stock.device_info()
    log(f"    Hardware: {hw}")
    log(f"    Software: {sw}")
    if not valid_stock_hardware(hw):
        raise InstallerError(f"Hardware stock tidak didukung: {hw}")
    if stock.is_new_ui():
        log("[*] Stock UI baru terdeteksi; login lewat Chrome headless ...")
        sid = browser_stock_login(cfg["stock_username"], cfg["stock_password"])
        stock.use_session(sid)
        log("[+] Login stock UI baru berhasil")
    stock_mac = neighbor_mac(STOCK_HOST, iface)
    base = Path(args.backup_dir).expanduser() if args.backup_dir else DEFAULT_BACKUP_BASE
    stock_dir = make_backup_dir(base, stock_mac, "stock")
    log(f"[*] Backup konfigurasi stock -> {stock_dir}")
    conf_bytes = stock.backup_config()
    (stock_dir / "conf.bin").write_bytes(conf_bytes)
    profile = default_profile(cfg)
    try:
        raw_stock = parse_tplink_backup_config(decrypt_tplink_backup(conf_bytes))
        profile = derive_stock_profile(raw_stock, cfg)
        log(f"[*] Config stock terbaca: LAN {profile['lan_ip']}/{profile['lan_netmask']}, "
            f"DHCP {profile['dhcp_start']}+{profile['dhcp_limit']} ({profile['dhcp_leasetime']}), "
            f"WiFi '{profile['wifi_ssid']}' ch {profile['wifi_channel']}, PPPoE user '{profile['pppoe_username']}'")
    except Exception as e:
        log(f"[!] Gagal membaca konfigurasi stock ({e}); memakai default.")
    (stock_dir / "stock-info.txt").write_text(
        f"Model: TL-WR840N\nHardware: {hw}\nSoftware: {sw}\nIP: {STOCK_HOST}\nMAC: {stock_mac}\n",
        encoding="utf-8",
    )
    log("[*] Upload firmware fixed ...")
    stock.upload_firmware(FIRMWARE_FILE)
    log("[*] Trigger upgrade dan tunggu reboot ...")
    stock.trigger_burn()
    time.sleep(6)
    wait_for_openwrt(iface, timeout=args.timeout, require_version=True)
    log("[+] OpenWrt aktif di 192.168.1.1")
    openwrt_dir, mac = backup_openwrt(base)
    log(f"[*] Backup flash OpenWrt -> {openwrt_dir} (MAC {mac})")
    if WAN_PORTS[port_name] != 0:
        if args.non_interactive:
            log(f"[!] Peringatan: pastikan kabel LAN PC tidak terpasang di {WAN_LABELS[port_name]}.")
        else:
            log(f"\n[!] Kabel LAN PC tidak boleh berada di {WAN_LABELS[port_name]}.")
            input("Pindahkan kabel LAN PC ke port LAN lain, lalu tekan Enter setelah siap...")
            wait_for_lan_reconnect(iface, timeout=45)
    deploy_config(iface, port_name, cfg, profile)
    oui, serial = verify_router(port_name, cfg)
    log("\n=== SELESAI ===")
    log(f"LuCI          : http://{OPENWRT_HOST}")
    log(f"WAN port      : {WAN_LABELS[port_name]}")
    log(f"TR-069 device : OUI {oui} / serial {serial}")
    log(f"Backup stock  : {stock_dir}")
    log(f"Backup OpenWrt: {openwrt_dir}")
    log("TR-069 akan mendaftar ke GenieACS setelah jaringan VLAN/ACS aktif.")
    log("Password/kredensial tersimpan di config lokal (0600), tidak di repo.")


def load_stock_asset():
    manifest = {}
    if STOCK_FIRMWARE_MANIFEST.is_file():
        manifest = json.loads(STOCK_FIRMWARE_MANIFEST.read_text(encoding="utf-8"))
    name = manifest.get("name") or "wr840n-v6.2-stock-eu-0.9.1-4.16-180614.bin"
    path = STOCK_FIRMWARE_DIR / name
    if not path.is_file():
        raise InstallerError(f"Firmware stock tidak ditemukan: {path}")
    digest = sha256_file(path)
    expected = manifest.get("image_sha256")
    if expected and digest != expected:
        raise InstallerError("SHA256 firmware stock tidak cocok dengan manifest.")
    data = path.read_bytes()
    if expected and len(data) != int(manifest.get("image_size") or len(data)):
        raise InstallerError("Ukuran firmware stock tidak cocok dengan manifest.")
    payload_name = manifest.get("payload_name") or "wr840n-v6.2-stock-payload-eu-0.9.1-4.16.bin"
    payload_path = STOCK_FIRMWARE_DIR / payload_name
    if not payload_path.is_file():
        raise InstallerError(f"Payload firmware stock tidak ditemukan: {payload_path}")
    payload = payload_path.read_bytes()
    payload_sha = sha256_file(payload_path)
    if manifest.get("payload_sha256") and payload_sha != manifest["payload_sha256"]:
        raise InstallerError("SHA256 payload firmware stock tidak cocok dengan manifest.")
    if len(payload) != 0x3D0000 or payload != data[0x10000:] or payload[:4] != b"\x03\x00\x00\x00":
        raise InstallerError("Payload firmware stock tidak valid: harus image[0x10000:] (0x3d0000 byte) berheader TP-Link di awal.")
    return {
        "path": path, "data": data, "sha256": digest, "size": len(data),
        "payload_path": payload_path, "payload": payload, "payload_sha256": payload_sha, "payload_size": len(payload),
        "manifest": manifest,
    }


def detect_openwrt_host(iface=None):
    candidates = []
    if iface:
        out = run_cmd(["ip", "route", "show", "dev", iface], timeout=5).stdout.decode("utf-8", "replace")
        for line in out.splitlines():
            m = re.search(r"\bdefault via ([0-9.]+)", line)
            if m:
                candidates.append(m.group(1))
        out = run_cmd(["ip", "-4", "-o", "addr", "show", "dev", iface], timeout=5).stdout.decode("utf-8", "replace")
        for m in re.finditer(r"inet ([0-9.]+)/", out):
            parts = m.group(1).split(".")
            candidates.append(".".join(parts[:3] + ["1"]))
    candidates.extend([OPENWRT_HOST, STOCK_HOST])
    seen = []
    for host in candidates:
        if host in seen:
            continue
        seen.append(host)
        if not tcp_open(host, 22, 1.0):
            continue
        global ACTIVE_OPENWRT_HOST
        old = ACTIVE_OPENWRT_HOST
        ACTIVE_OPENWRT_HOST = host
        try:
            rel = ssh_text("cat /etc/openwrt_release", timeout=8, check=False)
        except Exception:
            rel = ""
        if "OpenWrt" in rel:
            return host
        ACTIVE_OPENWRT_HOST = old
    raise InstallerError("Router OpenWrt tidak ditemukan via SSH di jaringan LAN. Pastikan kabel Ethernet ke LAN router.")


def _restore_xml_set_tag(block, tag, value, insert_close=None):
    pat = re.compile(r"<" + re.escape(tag) + r"\b[^>]*>")
    if pat.search(block):
        return pat.sub(f"<{tag} val={value} />", block, count=1)
    if insert_close and insert_close in block:
        idx = block.rfind(insert_close)
        line_start = block.rfind("\n", 0, idx) + 1
        indent_match = re.match(r"[ \t]*", block[line_start:idx])
        indent = indent_match.group(0) if indent_match else ""
        return block[:idx] + f"<{tag} val={value} />\n{indent}" + block[idx:]
    return block


def patch_restore_stock_config_xml(xml):
    """Patch config stock minimum: PPPoE tetap, Echo 3/5, Remote Mgmt 255.255.255.255,
    ForbidWanPing=0, DNS otomatis; wireless tidak disentuh."""
    if isinstance(xml, bytes):
        xml = xml.decode("utf-8", "replace")
    xml = str(xml)
    if "</DslCpeConfig>" not in xml:
        raise InstallerError("Struktur XML config stock tidak memiliki </DslCpeConfig>")
    ppp_pat = re.compile(r"<WANPPPConnection\b[^>]*\binstance=1\b[^>]*>.*?</WANPPPConnection>", re.S)
    pm = ppp_pat.search(xml)
    if not pm:
        raise InstallerError("Backup conf.bin tidak memiliki WANPPPConnection instance=1 (PPPoE)")
    ppp = pm.group(0)
    if not re.search(r"<Username\b[^>]*\bval=(?:\"[^\"]+\"|'[^']+'|[^\s/>]+)", ppp) or not re.search(
        r"<Password\b[^>]*\bval=(?:\"[^\"]+\"|'[^']+'|[^\s/>]+)", ppp
    ):
        raise InstallerError("Backup conf.bin tidak memiliki kredensial PPPoE lengkap")
    ppp = _restore_xml_set_tag(ppp, "PPPLCPEcho", "3", "</WANPPPConnection>")
    ppp = _restore_xml_set_tag(ppp, "PPPLCPEchoRetry", "5", "</WANPPPConnection>")
    ppp = _restore_xml_set_tag(ppp, "DNSServers", "0.0.0.0,0.0.0.0", "</WANPPPConnection>")
    if re.search(r"<DNSOverrideAllowed\b[^>]*>", ppp):
        ppp = _restore_xml_set_tag(ppp, "DNSOverrideAllowed", "0")
    else:
        ppp = re.sub(
            r"(?m)^([ \t]*)(<DNSServers\b[^>]*>)",
            lambda m: f"{m.group(1)}<DNSOverrideAllowed val=0 />\n{m.group(1)}{m.group(2)}",
            ppp, count=1,
        )
    xml = xml[:pm.start()] + ppp + xml[pm.end():]

    def patch_block(text, open_tag, close_tag, modifier):
        pat = re.compile(r"<" + re.escape(open_tag) + r"\b[^>]*>.*?</" + re.escape(close_tag) + r">", re.S)
        m = pat.search(text)
        if not m:
            return text, False
        return text[:m.start()] + modifier(m.group(0)) + text[m.end():], True

    def fix_net(block):
        return _restore_xml_set_tag(block, "DNSServers", "0.0.0.0,0.0.0.0", "</X_TP_NetCfg>")
    xml, _ = patch_block(xml, "X_TP_NetCfg", "X_TP_NetCfg", fix_net)

    def fix_app(block):
        block = re.sub(r"\s*<RemoteHost\b[^>]*>", "", block, flags=re.I)
        block = re.sub(r"<remoteHost\b[^>]*>", "", block, flags=re.I)
        def fix_http(http_block):
            return _restore_xml_set_tag(http_block, "HttpRemoteEnabled", "1", "</HttpCfg>")
        new_block, found = patch_block(block, "HttpCfg", "HttpCfg", fix_http)
        if not found:
            m = re.match(r"<X_TP_AppCfg\b[^>]*>", new_block)
            if not m:
                raise InstallerError("Struktur X_TP_AppCfg tidak ditemukan")
            insert = "\n      <HttpCfg>\n        <HttpRemoteEnabled val=1 />\n      </HttpCfg>"
            new_block = new_block[:m.end()] + insert + new_block[m.end():]
        return new_block
    xml, found_app = patch_block(xml, "X_TP_AppCfg", "X_TP_AppCfg", fix_app)
    if not found_app:
        raise InstallerError("Struktur X_TP_AppCfg tidak ditemukan")

    def fix_stat(block):
        def fix_ddos(ddos_block):
            return _restore_xml_set_tag(ddos_block, "ForbidWanPing", "0", "</X_TP_DdosCfg>")
        new_block, found = patch_block(block, "X_TP_DdosCfg", "X_TP_DdosCfg", fix_ddos)
        if not found:
            idx = new_block.rfind("</X_TP_StatCfg>")
            insert = "      <X_TP_DdosCfg>\n        <ForbidWanPing val=0 />\n      </X_TP_DdosCfg>\n    "
            new_block = new_block[:idx] + insert + new_block[idx:]
        return new_block
    xml, _ = patch_block(xml, "X_TP_StatCfg", "X_TP_StatCfg", fix_stat)
    return xml


def build_restore_stock_config_partition(xml, size=0x10000):
    """Bangun partisi config TP-Link 64KB (header 16 byte + XML + NUL + 0xFF)."""
    xml = patch_restore_stock_config_xml(xml)
    body = xml.encode("utf-8")
    length_field = len(body) + 1
    total = 16 + length_field
    if total > size:
        raise InstallerError(f"Config XML terlalu panjang untuk partisi config 64KB ({total} byte)")
    header_zero = struct.pack("<IIII", length_field, 0x98765432, 0, 0)
    buf = header_zero + body + b"\x00"
    words = (length_field + 16) // 4
    word_sum = 0
    for i in range(0, min(words * 4, len(buf)), 4):
        chunk = buf[i:i + 4]
        if len(chunk) < 4:
            chunk = chunk.ljust(4, b"\x00")
        word_sum = (word_sum + int.from_bytes(chunk, "little")) & 0xFFFFFFFF
    checksum = (-word_sum) & 0xFFFFFFFF
    header = struct.pack("<IIII", length_field, 0x98765432, checksum, 0)
    out = bytearray(b"\xff" * size)
    out[0:16] = header
    out[16:16 + len(body)] = body
    out[16 + len(body)] = 0
    return bytes(out)


def build_restore_stock_mtd1_image(payload, config_partition=None):
    if len(payload) != 0x3D0000:
        raise InstallerError("Payload firmware stock harus 0x3d0000 byte")
    if config_partition is None:
        return payload
    if len(config_partition) != 0x10000:
        raise InstallerError("Partisi config stock harus 64KB")
    return payload + config_partition


def run_restore_stock(args, cfg):
    verify_assets()
    asset = load_stock_asset()
    iface = detect_interface(args.iface, target="openwrt")
    host = detect_openwrt_host(iface)
    log(f"[*] OpenWrt terdeteksi di {host}; memeriksa board & partisi ...")
    board = ssh_text("cat /tmp/sysinfo/board_name 2>/dev/null", timeout=10, check=False).strip()
    if board not in ("tplink,tl-wr840n-v6.2", "tl-wr840n-v6.2"):
        raise InstallerError(f"Board tidak didukung untuk restore stock: {board or 'tidak diketahui'}")
    mtd_raw = ssh_text("cat /proc/mtd", timeout=10)
    mtd = {}
    for line in mtd_raw.splitlines():
        m = re.match(r'(mtd\d+):\s+([0-9a-fA-F]+)\s+[0-9a-fA-F]+\s+"([^"]+)"', line.strip())
        if m:
            mtd[m.group(3)] = int(m.group(2), 16)
    if "firmware" not in mtd:
        raise InstallerError("Partisi mtd 'firmware' tidak ditemukan.")
    if asset["payload_size"] > mtd["firmware"]:
        raise InstallerError(f"Payload firmware stock ({asset['payload_size']}) lebih besar dari partisi firmware ({mtd['firmware']}).")
    if "boot" not in mtd or "factory" not in mtd:
        raise InstallerError("Layout mtd tidak dikenali (boot/factory tidak ditemukan).")
    base = Path(args.backup_dir).expanduser() if args.backup_dir else DEFAULT_BACKUP_BASE
    stamp = time.strftime("%Y%m%d-%H%M%S")
    backup_dir = base / f"{stamp}-{board.split(',')[-1]}-openwrt-before-stock"
    backup_dir.mkdir(parents=True, exist_ok=True)
    try:
        os.chmod(backup_dir, 0o700)
    except OSError:
        pass
    log(f"[*] Backup konfigurasi OpenWrt -> {backup_dir}")
    try:
        r = ssh_cmd("sysupgrade -b /tmp/bms-restore.tar.gz >/dev/null 2>&1 && cat /tmp/bms-restore.tar.gz; rm -f /tmp/bms-restore.tar.gz", timeout=30)
        (backup_dir / "openwrt-config.tar.gz").write_bytes(r.stdout)
    except Exception as e:
        log(f"[!] Backup sysupgrade dilewati: {e}")
    conf_path = Path(args.stock_conf).expanduser() if getattr(args, "stock_conf", None) else None
    conf_partition = None
    restore_stock_host = STOCK_HOST
    if conf_path:
        if not conf_path.is_file():
            raise InstallerError(f"File --stock-conf tidak ditemukan: {conf_path}")
        log(f"[*] Menyiapkan partisi config stock + patch minimum dari {conf_path} ...")
        stock_xml = decrypt_tplink_backup(conf_path.read_bytes())
        try:
            stock_profile = derive_stock_profile(parse_tplink_backup_config(stock_xml), cfg)
            if stock_profile.get("lan_ip"):
                restore_stock_host = stock_profile["lan_ip"]
        except Exception:
            restore_stock_host = STOCK_HOST
        conf_partition = build_restore_stock_config_partition(stock_xml)
    image_bytes = build_restore_stock_mtd1_image(asset["payload"], conf_partition)
    image_sha = hashlib.sha256(image_bytes).hexdigest()
    remote_image = "/tmp/stock-mtd1.bin"
    log(f"[*] Upload image restore stock ({len(image_bytes)} byte, sha256 {image_sha[:16]}…) ...")
    ssh_cmd(f"cat > {remote_image}", input_data=image_bytes, timeout=120)
    sha = ssh_text(f"sha256sum {remote_image} | cut -d' ' -f1; wc -c < {remote_image}", timeout=15).strip().splitlines()
    if not sha or sha[0].lower() != image_sha or (len(sha) > 1 and sha[1].strip() != str(len(image_bytes))):
        raise InstallerError("Verifikasi SHA-256/ukuran image restore stock di router gagal.")
    log("[*] Menyiapkan RAMFS stage2 OpenWrt (pivot root ke RAM) ...")
    if "STAGE2_OK" not in ssh_text("test -x /lib/upgrade/stage2 && command -v mtd >/dev/null && echo STAGE2_OK", timeout=10, check=False):
        raise InstallerError("stage2/mtd tidak tersedia di OpenWrt; restore dibatalkan")
    wrapper = (
        "#!/bin/sh\n"
        f"exec /lib/upgrade/stage2 {remote_image} 'mtd -r write {remote_image} firmware' "
        ">/tmp/stock-restore-stage2.log 2>&1\n"
    )
    launch_cmd = (
        "cat > /tmp/stock-restore-stage2.sh <<'EOF_STAGE2'\n"
        + wrapper
        + "EOF_STAGE2\n"
        "chmod 755 /tmp/stock-restore-stage2.sh; rm -f /tmp/stock-restore-stage2.log; "
        "start-stop-daemon -S -b -x /tmp/stock-restore-stage2.sh; echo STAGE2_LAUNCHED"
    )
    try:
        ssh_cmd(launch_cmd, timeout=12, check=False)
    except Exception:
        pass
    log("[*] stage2 RAMFS dimulai; menulis firmware stock dari RAM lalu reboot ...")
    deadline = time.time() + 180
    stock_up = False
    while time.time() < deadline:
        time.sleep(3)
        try:
            if iface:
                renew_dhcp_once(iface)
        except Exception:
            pass
        if tcp_open(restore_stock_host, 80, 1.0):
            stock_up = True
            break
    if not stock_up:
        raise InstallerError(f"Router belum merespons di web stock {restore_stock_host} setelah 180 dtk. Periksa kabel LAN/DHCP lalu buka http://{restore_stock_host}.")
    log(f"[+] Firmware stock TP-Link aktif di {restore_stock_host}")
    if conf_partition is not None:
        log("[+] Konfigurasi minimum (PPPoE, Echo 3/5, Remote Management 255.255.255.255, Ping WAN, DNS otomatis) sudah ditanam; wireless tidak diubah.")
    else:
        log(f"[*] Selesai. Untuk memulihkan PPPoE/WiFi, buka http://{restore_stock_host} lalu restore file conf.bin (--stock-conf <file> untuk otomatis).")
    log(f"[+] Backup config OpenWrt: {backup_dir}")


def run_apply_openwrt(args, cfg, port_name):
    verify_assets()
    iface = detect_interface(args.iface, target="openwrt")
    log(f"[*] Interface: {iface} (IP: {','.join(iface_ipv4(iface)) or '-'})")
    if not iface_carrier(iface):
        raise InstallerError(f"Link Ethernet {iface} tidak aktif.")
    try:
        ensure_subnet(iface, "192.168.1.", timeout=30)
    except InstallerError:
        if not (tcp_open(OPENWRT_HOST, 22, 1.0) or tcp_open(OPENWRT_HOST, 80, 1.0)):
            raise
    wait_for_openwrt(iface, timeout=30, require_version=True)
    log("[+] OpenWrt r14731 terdeteksi di 192.168.1.1")
    base = Path(args.backup_dir).expanduser() if args.backup_dir else DEFAULT_BACKUP_BASE
    openwrt_dir = None
    try:
        openwrt_dir, mac = backup_openwrt(base)
        log(f"[*] Backup flash OpenWrt -> {openwrt_dir} (MAC {mac})")
    except Exception as e:
        log(f"[!] Backup OpenWrt dilewati: {e}")
    if WAN_PORTS[port_name] != 0:
        if args.non_interactive:
            log(f"[!] Peringatan: pastikan kabel LAN PC tidak terpasang di {WAN_LABELS[port_name]}.")
        else:
            log(f"\n[!] Kabel LAN PC tidak boleh berada di {WAN_LABELS[port_name]}.")
            input("Pindahkan kabel LAN PC ke port LAN lain, lalu tekan Enter setelah siap...")
            wait_for_lan_reconnect(iface, timeout=45)
    profile = read_openwrt_profile()
    deploy_config(iface, port_name, cfg, profile)
    oui, serial = verify_router(port_name, cfg)
    log("\n=== SELESAI (REAPPLY OPENWRT) ===")
    log(f"LuCI          : http://{OPENWRT_HOST}")
    log(f"WAN port      : {WAN_LABELS[port_name]}")
    log(f"TR-069 device : OUI {oui} / serial {serial}")
    if openwrt_dir:
        log(f"Backup OpenWrt: {openwrt_dir}")
    log("TR-069 akan mendaftar ke GenieACS setelah jaringan VLAN/ACS aktif.")


def build_parser():
    p = argparse.ArgumentParser(
        prog=APP,
        description="Auto installer OpenWrt fixed + TR-069 untuk TP-Link TL-WR840N v6.20",
    )
    p.add_argument("--version", action="version", version=f"{APP} {VERSION}")
    p.add_argument("--wan-port", choices=WAN_ORDER, help="Port WAN: wan, lan1, lan2, lan3, lan4")
    p.add_argument("--vlan-wan", help="VLAN WAN/internet (2-4094, wajib untuk instalasi stock)")
    p.add_argument("--vlan-tr069", help="VLAN TR-069 (2-4094, wajib untuk instalasi stock)")
    p.add_argument("--vlan-hotspot", help="VLAN hotspot (2-4094, wajib untuk instalasi stock)")
    p.add_argument("--hotspot-ssid", help="SSID WiFi hotspot (wajib diisi)")
    p.add_argument("--acs-url", help="URL ACS, http:// atau https:// (wajib)")
    p.add_argument("--acs-username", help="Username CWMP ACS")
    p.add_argument("--acs-password", help="Password CWMP ACS")
    p.add_argument("--openwrt-only", action="store_true", help="Lewati flash; terapkan ulang konfigurasi/TR-069 ke router yang sudah OpenWrt")
    p.add_argument("--restore-stock", action="store_true", help="Kembalikan router OpenWrt ke firmware stock TP-Link original (via SSH LAN)")
    p.add_argument("--stock-conf", help="File conf.bin backup stock untuk dipulihkan otomatis setelah restore stock")
    p.add_argument("--iface", help="Interface Ethernet PC yang terhubung ke router stock")
    p.add_argument("--config", default=str(DEFAULT_CONFIG_PATH), help="Path config lokal")
    p.add_argument("--backup-dir", help="Direktori dasar backup")
    p.add_argument("--dry-run", action="store_true", help="Validasi dan tampilkan konfigurasi tanpa menyentuh router")
    p.add_argument("--non-interactive", action="store_true", help="Jangan bertanya; gunakan config/flag")
    p.add_argument("--reconfigure", action="store_true", help="Tanya ulang kredensial dan pengaturan")
    p.add_argument("--timeout", type=int, default=180, help="Timeout tunggu OpenWrt (detik)")
    return p


def apply_cli_settings(args, cfg):
    changed = False
    mapping = {
        "wan_port": "wan_port",
        "vlan_wan": "vlan_wan",
        "vlan_tr069": "vlan_tr069",
        "vlan_hotspot": "vlan_hotspot",
        "hotspot_ssid": "hotspot_ssid",
        "acs_url": "acs_url",
        "acs_username": "acs_username",
        "acs_password": "acs_password",
    }
    for attr, key in mapping.items():
        val = getattr(args, attr)
        if val is not None:
            cfg[key] = val
            changed = True
    return changed


def main(argv=None):
    args = build_parser().parse_args(argv)
    try:
        if not args.dry_run and hasattr(os, "geteuid") and os.geteuid() != 0:
            raise InstallerError("Jalankan dengan sudo/root untuk mengubah jaringan dan flash.")
        cfg_path = Path(args.config).expanduser()
        cfg = load_config(cfg_path)
        if args.restore_stock:
            run_restore_stock(args, cfg)
            return 0
        changed = apply_cli_settings(args, cfg)
        stock_install = not args.openwrt_only
        if stock_install:
            if args.non_interactive:
                missing = []
                if not args.wan_port:
                    missing.append("--wan-port")
                if not args.acs_url:
                    missing.append("--acs-url")
                if missing:
                    raise InstallerError(
                        "Instalasi stock dengan --non-interactive wajib menyertakan: " +
                        ", ".join(missing)
                    )
            else:
                if not args.wan_port:
                    cfg["wan_port"] = prompt_wan_port(None)
                    changed = True
                if args.vlan_wan is None:
                    cfg["vlan_wan"] = prompt_vlan_required("VLAN WAN", cfg.get("vlan_wan") or DEFAULT_VLAN_WAN)
                    changed = True
                if args.vlan_tr069 is None:
                    cfg["vlan_tr069"] = prompt_vlan_required("VLAN TR-069", cfg.get("vlan_tr069") or DEFAULT_VLAN_TR069)
                    changed = True
                if args.vlan_hotspot is None:
                    cfg["vlan_hotspot"] = prompt_vlan_required("VLAN Hotspot", cfg.get("vlan_hotspot") or DEFAULT_VLAN_HOTSPOT)
                    changed = True
                if not args.hotspot_ssid:
                    cfg["hotspot_ssid"] = prompt_hotspot_ssid_required(cfg.get("hotspot_ssid") or HOTSPOT_SSID)
                    changed = True
                if not args.acs_url:
                    cfg["acs_url"] = prompt_acs_url_required()
                    changed = True
        else:
            if args.non_interactive:
                missing = []
                for key in ["wan_port", "acs_url"]:
                    if not cfg.get(key):
                        missing.append(key)
                if missing:
                    raise InstallerError(
                        "Mode --openwrt-only non-interaktif kekurangan config: " + ", ".join(missing)
                    )
            else:
                if not args.wan_port:
                    cfg["wan_port"] = prompt_wan_port(
                        None if args.reconfigure else cfg.get("wan_port")
                    )
                    changed = True
                setting_prompts = [
                    ("vlan_wan", lambda: prompt_vlan_required("VLAN WAN", cfg.get("vlan_wan") or DEFAULT_VLAN_WAN)),
                    ("vlan_tr069", lambda: prompt_vlan_required("VLAN TR-069", cfg.get("vlan_tr069") or DEFAULT_VLAN_TR069)),
                    ("vlan_hotspot", lambda: prompt_vlan_required("VLAN Hotspot", cfg.get("vlan_hotspot") or DEFAULT_VLAN_HOTSPOT)),
                    ("hotspot_ssid", lambda: prompt_hotspot_ssid_required(cfg.get("hotspot_ssid") or HOTSPOT_SSID)),
                    ("acs_url", prompt_acs_url_required),
                ]
                for key, fn in setting_prompts:
                    if args.reconfigure or not cfg.get(key):
                        cfg[key] = fn()
                        changed = True
        cfg["vlan_wan"] = parse_vlan(cfg.get("vlan_wan"), "VLAN WAN")
        cfg["vlan_tr069"] = parse_vlan(cfg.get("vlan_tr069"), "VLAN TR-069")
        cfg["vlan_hotspot"] = parse_vlan(cfg.get("vlan_hotspot"), "VLAN Hotspot")
        validated_vlans(cfg)
        cfg["hotspot_ssid"] = validate_hotspot_ssid(cfg.get("hotspot_ssid"))
        cfg["acs_url"] = validate_acs_url(cfg.get("acs_url"))
        if not args.dry_run and changed:
            save_config(cfg_path, cfg)
        if args.dry_run:
            ensure_credentials(cfg, cfg_path, noninteractive=True, dry_run=True)
            verify_assets()
            print_dry_run(cfg["wan_port"], cfg, args)
            return 0
        ensure_credentials(
            cfg, cfg_path,
            noninteractive=args.non_interactive,
            reconfigure=args.reconfigure,
            dry_run=False,
        )
        save_config(cfg_path, cfg)
        if args.openwrt_only:
            run_apply_openwrt(args, cfg, cfg["wan_port"])
        else:
            run_install(args, cfg, cfg["wan_port"])
        return 0
    except InstallerError as e:
        print(f"[ERROR] {e}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("\nDibatalkan.", file=sys.stderr)
        return 130


if __name__ == "__main__":
    sys.exit(main())
