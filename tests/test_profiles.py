import contextlib
import importlib.util
import io
import json
import os
import stat
import struct
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "wr840n_installer.py"
spec = importlib.util.spec_from_file_location("wr840n_installer", SCRIPT)
inst = importlib.util.module_from_spec(spec)
spec.loader.exec_module(inst)

EXPECTED = {
    "wan": ("6t 1 2 3 4", "6t 0t", "0x01", "0x1e", 0),
    "lan1": ("6t 2 3 4", "6t 1t", "0x02", "0x1c", 1),
    "lan2": ("6t 1 3 4", "6t 2t", "0x04", "0x1a", 2),
    "lan3": ("6t 1 2 4", "6t 3t", "0x08", "0x16", 3),
    "lan4": ("6t 1 2 3", "6t 4t", "0x10", "0x0e", 4),
}


def sample_cfg():
    cfg = dict(inst.DEFAULT_CONFIG)
    cfg.update({
        "wan_port": "lan2",
        "vlan_wan": 201,
        "vlan_tr069": 202,
        "vlan_hotspot": 203,
        "hotspot_ssid": "Hotspot-Example",
        "acs_url": "http://acs.example.test:7547",
        "acs_username": "acs-user",
        "acs_password": "acs-secret",
        "tr069_username": "easycwmp",
        "tr069_password": "local-secret",
        "stock_username": "admin",
        "stock_password": "stock-secret",
    })
    return cfg


class ProfileTests(unittest.TestCase):
    def test_all_profiles(self):
        for name, (vlan1, wan, wan_led, lan_led, port) in EXPECTED.items():
            pr = inst.profile_for(name)
            self.assertEqual(pr["port"], port)
            self.assertEqual(pr["vlan1_ports"], vlan1)
            self.assertEqual(pr["wan_vlan_ports"], wan)
            self.assertEqual(pr["wan_led_mask"], wan_led)
            self.assertEqual(pr["lan_led_mask"], lan_led)

    def test_generated_network_uses_custom_vlans(self):
        cfg = sample_cfg()
        for name, (vlan1, wan, _, _, _) in EXPECTED.items():
            text = inst.generate_network(name, cfg)
            self.assertIn(f"option ports '{vlan1}'", text)
            self.assertIn(f"option ports '{wan}'", text)
            self.assertEqual(text.count(f"option ports '{wan}'"), 3)
            self.assertIn("option ipaddr '192.168.0.1'", text)
            self.assertIn("option proto 'pppoe'", text)
            self.assertIn("option ifname 'eth0.201'", text)
            self.assertIn("option ifname 'eth0.202'", text)
            self.assertIn("option ifname 'eth0.203'", text)
            self.assertIn("option vlan '201'", text)
            self.assertIn("option vlan '202'", text)
            self.assertIn("option vlan '203'", text)
            self.assertNotIn("ula_prefix", text)
            self.assertNotIn("wan6", text)

    def test_vlan_validation_defaults(self):
        cfg = dict(inst.DEFAULT_CONFIG)
        self.assertEqual(cfg["vlan_wan"], 101)
        self.assertEqual(cfg["vlan_tr069"], 102)
        self.assertEqual(cfg["vlan_hotspot"], 300)
        self.assertEqual(cfg["acs_url"], "")
        self.assertEqual(cfg["hotspot_ssid"], "voucher@bms.id")
        self.assertEqual(inst.validated_vlans(cfg), (101, 102, 300))
        bad = sample_cfg()
        bad["vlan_hotspot"] = bad["vlan_wan"]
        with self.assertRaises(inst.InstallerError):
            inst.validated_vlans(bad)
        for bad_val in (0, 1, 4095, "x", None):
            with self.assertRaises(inst.InstallerError):
                inst.parse_vlan(bad_val, "VLAN")

    def test_generated_system(self):
        for name, (_, _, wan_led, lan_led, _) in EXPECTED.items():
            text = inst.generate_system(name)
            self.assertIn(f"option port_mask '{wan_led}'", text)
            self.assertIn(f"option port_mask '{lan_led}'", text)
            self.assertIn("config led 'led_wan_orange'", text)
            self.assertIn("option hostname 'OpenWrt'", text)
            self.assertIn("option zonename 'Asia/Jakarta'", text)
            self.assertIn("option timezone 'WIB-7'", text)
            text_meilya = inst.generate_system(name, {"pppoe_username": "Meilya"})
            self.assertIn("option hostname 'Meilya'", text_meilya)

    def test_generated_wireless(self):
        text = inst.generate_wireless(sample_cfg())
        self.assertIn("option ssid 'Openwrt-Bakung'", text)
        self.assertIn("option ssid 'Hotspot-Example'", text)
        self.assertIn("option network 'lan'", text)
        self.assertIn("option network 'hotspot'", text)
        text_default = inst.generate_wireless(dict(inst.DEFAULT_CONFIG))
        self.assertIn("option ssid 'voucher@bms.id'", text_default)
        profile = dict(inst.default_profile())
        profile.update({"wifi_ssid": "TP-Link_C946", "wifi_encryption": "psk2", "wifi_key": "rahasia123", "wifi_channel": "6"})
        text_stock = inst.generate_wireless(sample_cfg(), profile)
        self.assertIn("option ssid 'TP-Link_C946'", text_stock)
        self.assertIn("option encryption 'psk2'", text_stock)
        self.assertIn("option key 'rahasia123'", text_stock)
        self.assertIn("option channel '6'", text_stock)
        bad_cfg = sample_cfg()
        bad_cfg["hotspot_ssid"] = "x" * 40
        with self.assertRaises(inst.InstallerError):
            inst.generate_wireless(bad_cfg)

    def test_derive_stock_profile(self):
        xml = """<?xml version="1.0"?><DslCpeConfig><InternetGatewayDevice>
        <LANDevice instance="1"><LANHostConfigManagement>
        <IPInterface instance="1"><IPInterfaceIPAddress val="192.168.0.1"/><IPInterfaceSubnetMask val="255.255.255.0"/></IPInterface>
        <DHCPServerEnable val="1"/><MinAddress val="192.168.0.100"/><MaxAddress val="192.168.0.199"/><DHCPLeaseTime val="7200"/>
        </LANHostConfigManagement>
        <WLANConfiguration instance="1"><Enable val="1"/><SSID val="TP-Link_C946"/><Channel val="6"/>
        <BeaconType val="11i"/><BasicEncryptionModes val="None"/><WPAAuthenticationMode val="PSKAuthentication"/>
        <IEEE11iAuthenticationMode val="PSKAuthentication"/><X_TP_PreSharedKey val="17703536"/>
        </WLANConfiguration></LANDevice>
        <WANDevice instance="1"><WANConnectionDevice instance="1"><WANPPPConnection instance="1">
        <Enable val="1"/><Username val="Meilya"/><Password val="secret"/><ConnectionType val="PPPoE"/>
        <MTUSize val="1480"/><DNSServers val="192.168.75.1,192.168.115.2"/></WANPPPConnection></WANConnectionDevice></WANDevice>
        </InternetGatewayDevice></DslCpeConfig>"""
        raw = inst.parse_tplink_backup_config(xml)
        profile = inst.derive_stock_profile(raw, sample_cfg())
        self.assertEqual(profile["lan_ip"], "192.168.0.1")
        self.assertEqual(profile["dhcp_start"], 100)
        self.assertEqual(profile["dhcp_limit"], 100)
        self.assertEqual(profile["dhcp_leasetime"], "2h")
        self.assertEqual(profile["pppoe_username"], "Meilya")
        self.assertEqual(profile["pppoe_password"], "secret")
        self.assertEqual(profile["pppoe_mtu"], 1480)
        self.assertEqual(profile["pppoe_dns"], ["192.168.75.1", "192.168.115.2"])
        self.assertEqual(profile["wifi_ssid"], "TP-Link_C946")
        self.assertEqual(profile["wifi_encryption"], "psk2")
        self.assertEqual(profile["wifi_key"], "17703536")
        self.assertEqual(profile["wifi_channel"], "6")
        net = inst.generate_network("wan", sample_cfg(), profile)
        self.assertIn("option username 'Meilya'", net)
        self.assertIn("option password 'secret'", net)
        self.assertIn("option ipaddr '192.168.0.1'", net)
        self.assertIn("option peerdns '1'", net)
        self.assertIn("option pppd_options 'mtu 1480 mru 1480'", net)
        self.assertNotIn("list dns", net)
        self.assertNotIn("option mtu", net)
        dhcp = inst.generate_dhcp(profile)
        self.assertIn("option start '100'", dhcp)
        self.assertIn("option limit '100'", dhcp)
        self.assertIn("option leasetime '2h'", dhcp)

    def test_generated_wan_led(self):
        for name, (_, _, _, _, port) in EXPECTED.items():
            text = inst.generate_wan_led(name)
            self.assertIn(f"PORT={port}", text)
            self.assertIn(f"switch port {port}", text)
            self.assertIn("delay_on", text)
            self.assertIn("500", text)

    def test_tr069_generation_and_redaction(self):
        cfg = sample_cfg()
        text = inst.generate_tr069(cfg)
        self.assertIn("option interface 'eth0.202'", text)
        self.assertIn("option password 'local-secret'", text)
        self.assertIn("option password 'acs-secret'", text)
        self.assertIn("option url 'http://acs.example.test:7547'", text)
        red = inst.generate_tr069(cfg, redact=True)
        self.assertNotIn("local-secret", red)
        self.assertNotIn("acs-secret", red)
        self.assertIn("<redacted>", red)

    def test_uci_quote(self):
        self.assertEqual(inst.uci_quote("abc"), "'abc'")
        self.assertIn("\\\"", inst.uci_quote("a'b\"c"))

    def test_config_example_has_no_sensitive_defaults(self):
        data = json.loads((ROOT / "config.example.json").read_text(encoding="utf-8"))
        self.assertIsNone(data["wan_port"])
        self.assertEqual(data["vlan_wan"], 101)
        self.assertEqual(data["vlan_tr069"], 102)
        self.assertEqual(data["vlan_hotspot"], 300)
        for key in ["acs_url", "acs_username", "acs_password", "tr069_password", "stock_password"]:
            self.assertEqual(data[key], "")
        self.assertEqual(data["hotspot_ssid"], "voucher@bms.id")

    def test_save_config_permissions(self):
        with tempfile.TemporaryDirectory() as td:
            path = Path(td) / "nested" / "config.json"
            inst.save_config(path, sample_cfg())
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
            self.assertEqual(stat.S_IMODE(path.parent.stat().st_mode), 0o700)
            self.assertEqual(json.loads(path.read_text())["vlan_wan"], 201)

    def test_assets_manifest(self):
        inst.verify_assets()
        self.assertEqual(inst.sha256_file(inst.FIRMWARE_FILE), inst.EXPECTED_FIRMWARE_SHA256)
        stock = inst.load_stock_asset()
        self.assertEqual(stock["manifest"]["name"], inst.STOCK_FIRMWARE_DIR.joinpath(stock["manifest"]["name"]).name)
        self.assertLessEqual(stock["size"], 0x3e0000)
        self.assertEqual(stock["sha256"], stock["manifest"]["image_sha256"])

    def test_bundle(self):
        cfg = sample_cfg()
        data = inst.build_bundle("lan2", cfg)
        with tarfile.open(fileobj=io.BytesIO(data), mode="r") as tar:
            names = set(tar.getnames())
            for required in [
                "etc/config/network",
                "etc/config/system",
                "etc/config/wireless",
                "etc/config/dhcp",
                "etc/config/firewall",
                "etc/config/tr069",
                "etc/init.d/wan-led",
                "etc/init.d/tr069",
                "etc/hotplug.d/iface/99-tr069",
                "usr/sbin/easycwmpd",
                "usr/share/tr069/datamodel.sh",
                "usr/share/luci/menu.d/luci-app-tr069.json",
                "www/luci-static/resources/view/tr069/status.js",
            ]:
                self.assertIn(required, names)
            net = tar.extractfile("etc/config/network").read().decode()
            self.assertIn("option ports '6t 1 3 4'", net)
            self.assertIn("option ports '6t 2t'", net)
            self.assertIn("option ifname 'eth0.201'", net)
            self.assertIn("option ifname 'eth0.202'", net)
            self.assertIn("option ifname 'eth0.203'", net)
            wireless = tar.extractfile("etc/config/wireless").read().decode()
            self.assertIn("option ssid 'Openwrt-Bakung'", wireless)
            self.assertIn("option ssid 'Hotspot-Example'", wireless)
            firewall = tar.extractfile("etc/config/firewall").read().decode()
            self.assertIn("option name 'tr069'", firewall)
            self.assertIn("Allow-BMS-SSH", firewall)
            self.assertIn("Allow-TR069-ACS", firewall)
            led = tar.extractfile("etc/init.d/wan-led").read().decode()
            self.assertIn("PORT=2", led)
            mode = tar.getmember("usr/sbin/easycwmpd").mode & 0o777
            self.assertEqual(mode, 0o755)


    def test_restore_stock_minimal_config_partition(self):
        sample_xml = """<?xml version="1.0"?>
<DslCpeConfig>
  <InternetGatewayDevice>
    <X_TP_NetCfg>
      <DNSServers val=1.1.1.1,8.8.8.8 />
      <DNSifAliasName val=ewan_pppoe />
    </X_TP_NetCfg>
    <X_TP_AppCfg>
      <HttpCfg>
        <HttpRemoteEnabled val=0 />
      </HttpCfg>
      <RemoteHost val=1.2.3.4 />
    </X_TP_AppCfg>
    <WANDevice instance=1 >
      <WANConnectionDevice instance=1 >
        <WANPPPConnection instance=1 >
          <Enable val=1 />
          <Username val=Meilya />
          <Password val=290691dd />
          <DNSServers val=1.1.1.1,8.8.8.8 />
          <PPPLCPEcho val=2 />
          <PPPLCPEchoRetry val=3 />
        </WANPPPConnection>
      </WANConnectionDevice>
    </WANDevice>
    <X_TP_StatCfg>
      <X_TP_DdosCfg>
        <ForbidWanPing val=1 />
      </X_TP_DdosCfg>
    </X_TP_StatCfg>
    <LANDevice instance=1 >
      <LAN_WLAN>
        <SSID val=TP-Link_C946 />
      </LAN_WLAN>
    </LANDevice>
  </InternetGatewayDevice>
</DslCpeConfig>
"""
        patched = inst.patch_restore_stock_config_xml(sample_xml)
        self.assertIn("<PPPLCPEcho val=3 />", patched)
        self.assertIn("<PPPLCPEchoRetry val=5 />", patched)
        self.assertIn("<HttpRemoteEnabled val=1 />", patched)
        self.assertNotIn("<RemoteHost", patched)
        self.assertIn("<ForbidWanPing val=0 />", patched)
        self.assertIn("<DNSOverrideAllowed val=0 />", patched)
        self.assertIn("<DNSServers val=0.0.0.0,0.0.0.0 />", patched)
        self.assertIn("<Username val=Meilya />", patched)
        self.assertIn("<SSID val=TP-Link_C946 />", patched)
        part = inst.build_restore_stock_config_partition(patched)
        self.assertEqual(len(part), 0x10000)
        length, magic, checksum, _ = struct.unpack("<4I", part[:16])
        self.assertEqual(magic, 0x98765432)
        self.assertEqual(length, len(patched.encode("utf-8")) + 1)
        words = (length + 16) // 4
        total = sum(int.from_bytes(part[i:i + 4], "little") for i in range(0, min(words * 4, len(part)), 4)) & 0xFFFFFFFF
        self.assertEqual(total, 0)

    def test_restore_stock_image_combine(self):
        payload = b"\x03\x00\x00\x00" + b"\xff" * (0x3D0000 - 4)
        part = b"\xff" * 0x10000
        img = inst.build_restore_stock_mtd1_image(payload, part)
        self.assertEqual(len(img), 0x3E0000)
        self.assertEqual(img[:0x3D0000], payload)
        self.assertEqual(img[0x3D0000:], part)

    def test_prompt_wan_port_always_asks_and_accepts_default(self):
        buf = io.StringIO()
        with mock.patch("builtins.input", return_value="") as m, contextlib.redirect_stdout(buf):
            self.assertEqual(inst.prompt_wan_port("lan1"), "lan1")
        self.assertIn("Pilih port WAN", buf.getvalue())
        self.assertIn("LAN1 (port 1)", buf.getvalue())
        self.assertIn("Enter = LAN1", m.call_args[0][0])
        with mock.patch("builtins.input", return_value="4"), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(inst.prompt_wan_port("lan1"), "lan3")
        with mock.patch("builtins.input", return_value="5"), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(inst.prompt_wan_port("lan1"), "lan4")
        with mock.patch("builtins.input", return_value="2"), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(inst.prompt_wan_port(None), "lan1")

    def test_prompt_secret_defaults(self):
        with mock.patch.object(inst.getpass, "getpass", return_value=""):
            self.assertEqual(inst.prompt_secret("pw", existing="saved"), "saved")
            self.assertEqual(inst.prompt_secret("pw", default="easycwmp"), "easycwmp")
        with mock.patch.object(inst.getpass, "getpass", return_value="newpass"):
            self.assertEqual(inst.prompt_secret("pw", existing="saved"), "newpass")

    def test_prompts_with_defaults(self):
        with mock.patch("builtins.input", side_effect=["", "201"]), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(inst.prompt_vlan_required("VLAN WAN"), 201)
        with mock.patch("builtins.input", return_value=""), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(inst.prompt_vlan_required("VLAN WAN", 101), 101)
        with mock.patch("builtins.input", side_effect=["Hotspot-X"]), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(inst.prompt_hotspot_ssid_required(), "Hotspot-X")
        with mock.patch("builtins.input", return_value=""), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(inst.prompt_hotspot_ssid_required(), "voucher@bms.id")
        with mock.patch("builtins.input", side_effect=["", "http://acs.example.test:7547"]), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(inst.prompt_acs_url_required(), "http://acs.example.test:7547")
        with mock.patch("builtins.input", side_effect=["201"]), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(inst.prompt_vlan_required("VLAN WAN"), 201)

    def test_stock_noninteractive_requires_explicit_wan_port(self):
        with tempfile.TemporaryDirectory() as td:
            cfg_path = os.path.join(td, "config.json")
            Path(cfg_path).write_text('{"wan_port": "lan1"}\n', encoding="utf-8")
            r = subprocess.run(
                [sys.executable, str(SCRIPT), "--dry-run", "--non-interactive", "--config", cfg_path],
                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
            )
            self.assertNotEqual(r.returncode, 0)
            self.assertIn("--wan-port", r.stderr)

    def test_dry_run_cli(self):
        with tempfile.TemporaryDirectory() as td:
            cfg = os.path.join(td, "config.json")
            r = subprocess.run(
                [
                    sys.executable, str(SCRIPT), "--dry-run", "--non-interactive",
                    "--wan-port", "lan3",
                    "--vlan-wan", "201", "--vlan-tr069", "202", "--vlan-hotspot", "203",
                    "--hotspot-ssid", "Hotspot-Example",
                    "--acs-url", "http://acs.example.test:7547",
                    "--config", cfg,
                ],
                stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
            )
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertIn("LAN3 (port 3)", r.stdout)
            self.assertIn("option ports '6t 1 2 4'", r.stdout)
            self.assertIn("option ports '6t 3t'", r.stdout)
            self.assertIn("0x08", r.stdout)
            self.assertIn("0x16", r.stdout)
            self.assertIn("VLAN WAN/TR069/Hotspot: 201 / 202 / 203", r.stdout)
            self.assertIn("Openwrt-Bakung / Hotspot-Example", r.stdout)
            self.assertIn("option ifname 'eth0.201'", r.stdout)
            self.assertIn("option ifname 'eth0.202'", r.stdout)
            self.assertIn("option ifname 'eth0.203'", r.stdout)
            self.assertFalse(os.path.exists(cfg))


if __name__ == "__main__":
    unittest.main()
