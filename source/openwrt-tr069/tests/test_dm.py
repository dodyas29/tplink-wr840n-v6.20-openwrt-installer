#!/usr/bin/env python3
"""Host-side protocol tests for tr069-datamodel external script."""
import json, os, shutil, subprocess, sys, tempfile, time

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
SHARE = os.path.join(REPO, "package/tr069-datamodel/files/usr/share/tr069")
EXTERNAL = os.path.join(REPO, "package/tr069-datamodel/files/usr/sbin/easycwmp")
STUBS = os.path.join(HERE, "stubs")
JSHN_BIN = os.environ.get("JSHN_BIN", STUBS)
JSHN_SH = os.environ.get("JSHN_SH", os.path.join(STUBS, "jshn.sh"))
BUSYBOX = shutil.which("busybox") or "/usr/bin/busybox"

failures = []

def check(cond, msg):
    if not cond:
        failures.append(msg)
        print("FAIL:", msg)
    else:
        print("ok:", msg)

class Env:
    def __init__(self):
        self.tmp = tempfile.mkdtemp(prefix="tr069test.")
        self.uci = os.path.join(self.tmp, "uci")
        self.state = os.path.join(self.tmp, "state")
        self.run = os.path.join(self.tmp, "run")
        self.sysfs = os.path.join(self.tmp, "sysfs")
        self.dl = os.path.join(self.tmp, "download")
        os.makedirs(self.state)
        os.makedirs(os.path.join(self.state, "notify_base"))
        os.makedirs(os.path.join(self.run, "diag"))
        os.makedirs(os.path.join(self.run, "notify_base"))
        shutil.copytree(os.path.join(HERE, "fixtures/uci"), self.uci)
        shutil.copytree(os.path.join(HERE, "fixtures/sysfs"), self.sysfs)
        shutil.copy(os.path.join(HERE, "fixtures/state/notifications"), os.path.join(self.state, "notifications"))
        self.leases = os.path.join(self.tmp, "leases")
        self.arp = os.path.join(self.tmp, "arp")
        shutil.copy(os.path.join(HERE, "fixtures/leases"), self.leases)
        shutil.copy(os.path.join(HERE, "fixtures/arp"), self.arp)
        self.ubus_json = os.path.join(HERE, "fixtures/ubus/network_interface_dump.json")
        self.log = os.path.join(self.tmp, "test.log")
        self.model = os.path.join(self.tmp, "model")
        open(self.model, "w").write("TOTOLINK X2000T\n")
        self.env = os.environ.copy()
        self.env.update({
            "PATH": STUBS + ":" + JSHN_BIN + ":" + self.env.get("PATH", ""),
            "TR069_SHARE_DIR": SHARE,
            "TR069_JSHN": JSHN_SH,
            "TR069_RUN_DIR": self.run,
            "TR069_STATE_DIR": self.state,
            "TR069_NOTIFY_FILE": os.path.join(self.state, "notifications"),
            "TR069_DOWNLOAD_DIR": self.dl,
            "TR069_SYSFS": self.sysfs,
            "TR069_LEASES": self.leases,
            "TR069_ARP": self.arp,
            "TR069_MODEL_FILE": self.model,
            "UCI_FIXTURE_DIR": self.uci,
            "UBUS_NET_DUMP": self.ubus_json,
            "UBUS_STUB_LOG": self.log,
            "TEST_LOG": self.log,
            "TR069_UCI": os.path.join(STUBS, "uci"),
            "TR069_UBUS": os.path.join(STUBS, "ubus"),
            "TR069_IP": os.path.join(STUBS, "ip"),
            "TR069_IW": os.path.join(STUBS, "iw"),
            "TR069_CURL": os.path.join(STUBS, "curl"),
            "TR069_PING": os.path.join(STUBS, "ping"),
            "TR069_TRACEROUTE": os.path.join(STUBS, "traceroute"),
            "TR069_NSLOOKUP": os.path.join(STUBS, "nslookup"),
            "TR069_SYSUPGRADE": os.path.join(STUBS, "sysupgrade"),
            "TR069_REBOOT": os.path.join(STUBS, "reboot"),
            "TR069_FIRSTBOOT": os.path.join(STUBS, "firstboot"),
            "TR069_WIFI": os.path.join(STUBS, "nonexistent-wifi"),
            "TR069_X2000T_WIFI": os.path.join(STUBS, "nonexistent-x2000t-wifi"),
            "TR069_DNSMASQ_INIT": os.path.join(STUBS, "nonexistent-dnsmasq"),
            "TR069_FIREWALL_INIT": os.path.join(STUBS, "nonexistent-firewall"),
            "TR069_SYSTEM_INIT": os.path.join(STUBS, "nonexistent-system"),
            "TR069_UPGRADE_WAIT": "0",
        })
        # fresh run dirs per process? persist run dir across processes (diag/notify baseline)

    def start(self, extra_env=None):
        env = self.env
        if extra_env:
            env = self.env.copy(); env.update(extra_env)
        p = subprocess.Popen([BUSYBOX, "ash", EXTERNAL, "--json-input"],
                             stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, env=env, text=True, bufsize=1)
        prompt = p.stdout.readline()
        if prompt.strip() != "easycwmp>":
            err = p.stderr.read()
            raise RuntimeError(f"no initial prompt: {prompt!r} err={err}")
        return p

    def call(self, p, obj):
        p.stdin.write(json.dumps(obj) + "\n")
        p.stdin.write(json.dumps({"command": "end"}) + "\n")
        p.stdin.flush()
        out = []
        while True:
            line = p.stdout.readline()
            if line == "":
                err = p.stderr.read()
                raise RuntimeError(f"script died waiting prompt; stderr={err}")
            line = line.strip()
            if line == "easycwmp>":
                break
            if line:
                try:
                    out.append(json.loads(line))
                except Exception as e:
                    raise RuntimeError(f"bad json line {line!r}: {e}")
        return out

    def one(self, obj, extra_env=None):
        p = self.start(extra_env)
        try:
            res = self.call(p, obj)
            p.stdin.write(json.dumps({"command": "exit"}) + "\n")
            p.stdin.flush()
            p.wait(timeout=5)
            return res
        finally:
            if p.poll() is None:
                p.kill()

    def get(self, name, p=None, root="Device."):
        if p is not None:
            res = self.call(p, {"command": "get", "class": "value", "parameter": name})
            return res[0] if res else None
        res = self.one({"command": "get", "class": "value", "parameter": name})
        return res[0] if res else None

    def log_text(self):
        return open(self.log).read() if os.path.exists(self.log) else ""

def jget(obj, key="value"):
    return obj.get(key) if isinstance(obj, dict) else None

def note_get(env, p, path):
    r = env.call(p, {"command": "get", "class": "notification", "parameter": path})
    return r[0].get("notification") if r else None

def test_basic():
    env = Env()
    p = env.start()
    r = env.call(p, {"command": "inform", "class": "device_id"})
    check(len(r) == 1 and r[0].get("manufacturer") == "TOTOLINK" and r[0].get("oui") == "AABBCC"
          and r[0].get("product_class") == "TOTOLINK_X2000T" and r[0].get("serial_number") == "AABBCCDDEEFF",
          f"inform device_id {r}")
    r = env.call(p, {"command": "inform", "class": "parameter"})
    d = {x["parameter"]: x["value"] for x in r}
    check(d.get("InternetGatewayDevice.DeviceInfo.Manufacturer") == "TOTOLINK", "inform parameter manufacturer")
    check(d.get("InternetGatewayDevice.DeviceInfo.ModelName") == "TOTOLINK X2000T", "inform model name")
    check(d.get("InternetGatewayDevice.DeviceInfo.ProvisioningCode") == "TESTPROV", "inform provisioning code")
    check(d.get("InternetGatewayDevice.ManagementServer.ConnectionRequestURL") == "http://10.20.30.40:7547/", f"inform CR URL {d.get('InternetGatewayDevice.ManagementServer.ConnectionRequestURL')!r}")
    check(d.get("InternetGatewayDevice.ManagementServer.ConnectionRequestUsername") == "easycwmp", "inform CR username")
    check(d.get("InternetGatewayDevice.ManagementServer.ConnectionRequestPassword") == "secret", "inform CR password")
    check(d.get("InternetGatewayDevice.DeviceInfo.SerialNumber") == "AABBCCDDEEFF", "inform IGD serial")
    check(d.get("InternetGatewayDevice.RootDataModelVersion") == "1.7", "inform IGD root version")
    check("Device.RootDataModelVersion" not in d, "inform advertises IGD root only")

    checks = {
        "Device.DeviceInfo.Manufacturer": "TOTOLINK",
        "Device.DeviceInfo.ManufacturerOUI": "AABBCC",
        "Device.DeviceInfo.ModelName": "TOTOLINK X2000T",
        "Device.DeviceInfo.ProductClass": "TOTOLINK_X2000T",
        "Device.DeviceInfo.SerialNumber": "AABBCCDDEEFF",
        "Device.DeviceInfo.HardwareVersion": "1.0",
        "Device.DeviceInfo.SoftwareVersion": "OpenWrt 21.02.7",
        "Device.DeviceInfo.ProvisioningCode": "TESTPROV",
        "Device.ManagementServer.URL": "http://acs.example.test:7547/",
        "Device.ManagementServer.PeriodicInformEnable": "1",
        "Device.ManagementServer.PeriodicInformInterval": "300",
        "Device.ManagementServer.ConnectionRequestURL": "http://10.20.30.40:7547/",
        "Device.ManagementServer.ConnectionRequestUsername": "easycwmp",
        "Device.ManagementServer.ConnectionRequestPassword": "secret",
        "Device.Time.Enable": "1",
        "Device.Time.LocalTimeZoneName": "Asia/Jakarta",
        "Device.Time.TimeSource": "Network",
        "Device.Hosts.HostNumberOfEntries": "2",
        "Device.Hosts.Host.1.MACAddress": "02:aa:bb:cc:dd:22",
        "Device.Hosts.Host.1.IPAddress": "192.168.1.55",
        "Device.Hosts.Host.1.HostName": "android-phone",
        "Device.Hosts.Host.1.Active": "1",
        "Device.Hosts.Host.2.MACAddress": "02:11:22:33:44:77",
        "Device.Hosts.Host.2.IPAddress": "192.168.1.77",
        "Device.Ethernet.InterfaceNumberOfEntries": "2",
        "Device.Ethernet.Interface.1.Name": "eth0",
        "Device.Ethernet.Interface.1.MACAddress": "02:11:22:33:44:55",
        "Device.Ethernet.Interface.1.Status": "Up",
        "Device.Ethernet.Interface.1.Speed": "1000",
        "Device.Ethernet.Interface.1.Enable": "1",
        "Device.Ethernet.Interface.1.Stats.BytesSent": "123456789",
        "Device.Ethernet.Interface.1.Stats.BytesReceived": "987654321",
        "Device.Ethernet.Interface.2.Name": "eth1",
        "Device.Bridging.BridgeNumberOfEntries": "1",
        "Device.Bridging.Bridge.1.Name": "br-lan",
        "Device.Bridging.Bridge.1.Status": "Up",
        "Device.Bridging.Bridge.1.PortNumberOfEntries": "1",
        "Device.Bridging.Bridge.1.Port.1.Name": "eth0",
        "Device.Bridging.Bridge.1.Port.1.LowerLayers": "Device.Ethernet.Interface.1.",
        "Device.IP.InterfaceNumberOfEntries": "3",
        "Device.IP.Interface.3.Name": "wan",
        "Device.IP.Interface.3.Status": "Up",
        "Device.IP.Interface.3.IPv4AddressNumberOfEntries": "1",
        "Device.IP.Interface.3.IPv4Address.1.IPAddress": "10.20.30.40",
        "Device.IP.Interface.3.IPv4Address.1.SubnetMask": "255.255.255.0",
        "Device.IP.Interface.3.IPv4Address.1.AddressingType": "DHCP",
        "Device.IP.Interface.3.Stats.BytesSent": "123456789",
        "Device.DHCPv4.ClientNumberOfEntries": "1",
        "Device.DHCPv4.Client.1.IPAddress": "10.20.30.40",
        "Device.DHCPv4.Client.1.SubnetMask": "255.255.255.0",
        "Device.DHCPv4.Client.1.Interface": "Device.IP.Interface.3.",
        "Device.DHCPv4.Server.PoolNumberOfEntries": "2",
        "Device.DHCPv4.Server.Pool.1.Enable": "1",
        "Device.DHCPv4.Server.Pool.1.Status": "Enabled",
        "Device.DHCPv4.Server.Pool.1.Interface": "Device.IP.Interface.2.",
        "Device.DHCPv4.Server.Pool.1.LeaseTime": "43200",
        "Device.DHCPv4.Server.Pool.1.MinAddress": "192.168.1.10",
        "Device.DHCPv4.Server.Pool.1.MaxAddress": "192.168.1.249",
        "Device.DHCPv4.Server.Pool.1.SubnetMask": "255.255.255.0",
        "Device.DHCPv4.Server.Pool.1.IPRouters": "192.168.1.1",
        "Device.DHCPv4.Server.Pool.1.DomainName": "lan",
        "Device.DHCPv4.Server.Pool.1.StaticAddressNumberOfEntries": "1",
        "Device.DHCPv4.Server.Pool.1.StaticAddress.1.MACAddress": "02:11:22:33:44:88",
        "Device.DHCPv4.Server.Pool.1.StaticAddress.1.IPAddress": "192.168.1.88",
        "Device.DHCPv4.Server.Pool.1.StaticAddress.1.HostName": "nas",
        "Device.DHCPv4.Server.Pool.2.Enable": "0",
        "Device.DHCPv4.Server.Pool.2.Status": "Disabled",
        "Device.DHCPv6.Server.Pool.1.Enable": "0",
        "Device.NAT.PortMappingNumberOfEntries": "1",
        "Device.NAT.PortMapping.1.Description": "Web",
        "Device.NAT.PortMapping.1.Enable": "1",
        "Device.NAT.PortMapping.1.Protocol": "TCP",
        "Device.NAT.PortMapping.1.ExternalPort": "8080",
        "Device.NAT.PortMapping.1.InternalPort": "80",
        "Device.NAT.PortMapping.1.InternalClient": "192.168.1.10",
        "Device.Routing.RouterNumberOfEntries": "1",
        "Device.Routing.Router.1.IPv4ForwardingNumberOfEntries": "3",
        "Device.Routing.Router.1.IPv4Forwarding.1.DestIPAddress": "0.0.0.0",
        "Device.Routing.Router.1.IPv4Forwarding.1.DestSubnetMask": "0.0.0.0",
        "Device.Routing.Router.1.IPv4Forwarding.1.GatewayIPAddress": "10.20.30.1",
        "Device.Routing.Router.1.IPv4Forwarding.1.Interface": "eth1",
        "Device.Routing.Router.1.IPv4Forwarding.2.DestSubnetMask": "255.255.255.0",
        "Device.Firewall.Enable": "1",
        "Device.WiFi.RadioNumberOfEntries": "2",
        "Device.WiFi.Radio.1.Name": "radio0",
        "Device.WiFi.Radio.1.Enable": "0",
        "Device.WiFi.Radio.1.Status": "Down",
        "Device.WiFi.Radio.1.OperatingFrequencyBand": "5GHz",
        "Device.WiFi.Radio.1.CurrentOperatingChannel": "36",
        "Device.WiFi.Radio.1.AutoChannelEnable": "0",
        "Device.WiFi.Radio.2.Name": "radio1",
        "Device.WiFi.Radio.2.Enable": "1",
        "Device.WiFi.Radio.2.Status": "Up",
        "Device.WiFi.Radio.2.OperatingFrequencyBand": "2.4GHz",
        "Device.WiFi.Radio.2.OperatingChannelBandwidth": "20MHz",
        "Device.WiFi.Radio.2.CountryCode": "ID",
        "Device.WiFi.SSIDNumberOfEntries": "2",
        "Device.WiFi.SSID.1.Name": "default_radio0",
        "Device.WiFi.SSID.1.SSID": "friday",
        "Device.WiFi.SSID.1.Status": "Down",
        "Device.WiFi.SSID.1.LowerLayers": "Device.WiFi.Radio.1.",
        "Device.WiFi.SSID.2.SSID": "OpenWrt",
        "Device.WiFi.SSID.2.Status": "Up",
        "Device.WiFi.SSID.2.BSSID": "02:aa:bb:cc:dd:11",
        "Device.WiFi.AccessPoint.1.Security.ModeEnabled": "WPA3-Personal",
        "Device.WiFi.AccessPoint.1.Security.KeyPassphrase": "test-wifi-key",
        "Device.WiFi.AccessPoint.2.Security.ModeEnabled": "None",
        "Device.WiFi.AccessPoint.2.SSIDAdvertisementEnabled": "1",
        "Device.WiFi.AccessPoint.2.AssociatedDeviceNumberOfEntries": "1",
        "Device.WiFi.AccessPoint.2.AssociatedDevice.1.MACAddress": "02:aa:bb:cc:dd:22",
        "Device.WiFi.AccessPoint.2.AssociatedDevice.1.SignalStrength": "-55",
        "InternetGatewayDevice.DeviceInfo.Manufacturer": "TOTOLINK",
        "InternetGatewayDevice.ManagementServer.PeriodicInformInterval": "300",
        "InternetGatewayDevice.LANDeviceNumberOfEntries": "1",
        "InternetGatewayDevice.LANDevice.1.LANHostConfigManagement.DHCPServerEnable": "1",
        "InternetGatewayDevice.LANDevice.1.LANHostConfigManagement.MinAddress": "192.168.1.10",
        "InternetGatewayDevice.LANDevice.1.LANHostConfigManagement.MaxAddress": "192.168.1.249",
        "InternetGatewayDevice.LANDevice.1.LANHostConfigManagement.DHCPLeaseTime": "43200",
        "InternetGatewayDevice.LANDevice.1.LANHostConfigManagement.MACAddress": "02:aa:bb:cc:dd:ee",
        "InternetGatewayDevice.LANDevice.1.LANEthernetInterfaceConfigNumberOfEntries": "2",
        "InternetGatewayDevice.LANDevice.1.LANEthernetInterfaceConfig.1.MACAddress": "02:11:22:33:44:55",
        "InternetGatewayDevice.LANDevice.1.WLANConfigurationNumberOfEntries": "2",
        "InternetGatewayDevice.LANDevice.1.WLANConfiguration.2.SSID": "OpenWrt",
        "InternetGatewayDevice.LANDevice.1.WLANConfiguration.2.Channel": "1",
        "InternetGatewayDevice.LANDevice.1.WLANConfiguration.2.BeaconType": "Basic",
        "InternetGatewayDevice.LANDevice.1.WLANConfiguration.1.BeaconType": "11i",
        "InternetGatewayDevice.LANDevice.1.WLANConfiguration.1.PreSharedKey.1.KeyPassphrase": "test-wifi-key",
        "InternetGatewayDevice.LANDevice.1.WLANConfiguration.1.AssociatedDeviceNumberOfEntries": "1",
        "InternetGatewayDevice.LANDevice.1.WLANConfiguration.1.TotalAssociations": "1",
        "InternetGatewayDevice.LANDevice.1.Hosts.HostNumberOfEntries": "2",
        "InternetGatewayDevice.LANDevice.1.Hosts.Host.1.HostName": "android-phone",
        "InternetGatewayDevice.WANDeviceNumberOfEntries": "1",
        "InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANIPConnectionNumberOfEntries": "1",
        "InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANPPPConnectionNumberOfEntries": "0",
        "InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANIPConnection.1.ConnectionStatus": "Connected",
        "InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANIPConnection.1.ExternalIPAddress": "10.20.30.40",
        "InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANIPConnection.1.SubnetMask": "255.255.255.0",
        "InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANIPConnection.1.DefaultGateway": "10.20.30.1",
        "InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANIPConnection.1.DNSServers": "1.1.1.1,8.8.8.8",
        "InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANIPConnection.1.MACAddress": "02:11:22:33:44:66",
        "InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANIPConnection.1.Uptime": "1234",
        "InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANIPConnection.1.PortMapping.1.ExternalPort": "8080",
        "InternetGatewayDevice.Layer3Forwarding.ForwardingNumberOfEntries": "3",
        "InternetGatewayDevice.RootDataModelVersion": "1.7",
    }
    bad = []
    for k, v in checks.items():
        r = env.get(k, p=p)
        got = r.get("value") if isinstance(r, dict) else None
        if got != v:
            bad.append((k, v, got, r))
    check(not bad, f"get values ({len(checks)} checks)" + ("" if not bad else f" bad={bad[:10]}"))

    # types spot check
    r = env.get("Device.DeviceInfo.UpTime", p=p)
    check(r and r.get("type") == "xsd:unsignedInt" and r.get("value", "").isdigit(), f"uptime type/value {r}")
    r = env.get("Device.Ethernet.Interface.1.Stats.BytesSent", p=p)
    check(r and r.get("type") == "xsd:unsignedLong", f"stats type {r}")
    r = env.get("Device.DeviceInfo.MemoryStatus.Total", p=p)
    check(r and r.get("type") == "xsd:unsignedInt" and int(r.get("value")) > 0, f"mem total {r}")
    r = env.get("Device.Time.CurrentLocalTime", p=p)
    check(r and r.get("type") == "xsd:dateTime" and "T" in r.get("value", ""), f"local time {r}")

    # Unknown param fault
    r = env.get("Device.NoSuchParam", p=p)
    check(r and r.get("fault_code") == "9005", f"unknown get fault {r}")
    r = env.get("InternetGatewayDevice.NoSuch", p=p)
    check(r and r.get("fault_code") == "9005", f"unknown IGD get fault {r}")

    # GetParameterNames behavior
    r = env.call(p, {"command": "get", "class": "name", "parameter": "Device.", "argument": "true"})
    names = [x["parameter"] for x in r]
    check("Device.DeviceInfo." in names and "Device.WiFi." in names and "Device.DeviceInfo.Manufacturer" not in names,
          f"get names Device. level1 ({len(names)} names)")
    r = env.call(p, {"command": "get", "class": "name", "parameter": "Device.DeviceInfo.", "argument": "true"})
    names = [x["parameter"] for x in r]
    check("Device.DeviceInfo.Manufacturer" in names and "Device.DeviceInfo.MemoryStatus." in names, f"get names DeviceInfo level1 {names[:5]}")
    r = env.call(p, {"command": "get", "class": "name", "parameter": "Device.DeviceInfo.", "argument": "false"})
    names = [x["parameter"] for x in r]
    check("Device.DeviceInfo.MemoryStatus.Total" in names and "Device.DeviceInfo." not in names, f"get names DeviceInfo all ({len(names)})")
    r = env.call(p, {"command": "get", "class": "name", "parameter": "InternetGatewayDevice.LANDevice.1.WLANConfiguration.1.", "argument": "true"})
    names = [x["parameter"] for x in r]
    check("InternetGatewayDevice.LANDevice.1.WLANConfiguration.1.SSID" in names and "InternetGatewayDevice.LANDevice.1.WLANConfiguration.1.PreSharedKey." in names, f"get names WLAN {names[:5]}")
    r = env.call(p, {"command": "get", "class": "name", "parameter": "InternetGatewayDevice.", "argument": "true"})
    names = [x["parameter"] for x in r]
    check("InternetGatewayDevice.LANDevice." in names and "InternetGatewayDevice.WANDevice." in names,
          f"get names IGD level1 includes LAN/WAN devices ({len(names)} names)")
    r = env.call(p, {"command": "get", "class": "name", "parameter": "", "argument": "true"})
    names = [x["parameter"] for x in r]
    check(names == ["InternetGatewayDevice."], f"get names root {names}")
    r = env.call(p, {"command": "get", "class": "name", "parameter": "Device.DeviceInfo.Manufacturer", "argument": "true"})
    check(r and r[0].get("parameter") == "Device.DeviceInfo.Manufacturer" and r[0].get("writable") == "0", f"get names leaf {r}")
    r = env.call(p, {"command": "get", "class": "name", "parameter": "Bogus.", "argument": "true"})
    check(r and r[0].get("fault_code") == "9005", f"get names bogus {r}")

    # Notification default/get
    check(note_get(env, p, "Device.DeviceInfo.SoftwareVersion") == "0", "notification default 0")

    # SetParameterValues + apply
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.ManagementServer.PeriodicInformInterval", "argument": "600"})
    check(r == [], f"set interval staged {r}")
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.WiFi.SSID.2.SSID", "argument": "TestNet"})
    check(r == [], f"set ssid staged {r}")
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.WiFi.Radio.2.Channel", "argument": "6"})
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.DHCPv4.Server.Pool.1.Enable", "argument": "true"})
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.NAT.PortMapping.1.InternalClient", "argument": "192.168.1.20"})
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.NAT.PortMapping.1.ExternalPort", "argument": "9090"})
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.NAT.PortMapping.1.ExternalPortEndRange", "argument": "9095"})
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.ManagementServer.ConnectionRequestPassword", "argument": "n3w'pass"})
    check(r == [], f"set more staged {r}")
    r = env.call(p, {"command": "apply", "class": "value"})
    check(r == [{"status": "1", "config_load": "1"}], f"apply value status {r}")
    # verify UCI fixture changes
    tr = open(os.path.join(env.uci, "tr069")).read()
    check("option periodic_interval '600'" in tr, "UCI tr069 periodic_interval updated")
    check("option password 'n3w'\\''pass'" in tr, f"UCI tr069 CR password quoted updated")
    wl = open(os.path.join(env.uci, "wireless")).read()
    check("option ssid 'TestNet'" in wl and "option channel '6'" in wl, "UCI wireless updated")
    fw = open(os.path.join(env.uci, "firewall")).read()
    check("option dest_ip '192.168.1.20'" in fw and "option src_dport '9090-9095'" in fw, f"UCI firewall updated")
    # get updated values in same process (cache invalidated)
    r = env.get("Device.WiFi.SSID.2.SSID", p=p)
    check(r.get("value") == "TestNet", f"get SSID after set {r}")
    r = env.get("Device.ManagementServer.PeriodicInformInterval", p=p)
    check(r.get("value") == "600", f"get interval after set {r}")
    r = env.get("Device.NAT.PortMapping.1.ExternalPortEndRange", p=p)
    check(r.get("value") == "9095", f"get endrange after set {r}")
    r = env.get("Device.Time.LocalTimeZone", p=p)
    check(r.get("value") == "+07:00", f"local timezone {r}")

    # Read-only / unknown / invalid fault checks
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.DeviceInfo.SerialNumber", "argument": "X"})
    check(r and r[0].get("fault_code") == "9008", f"set read-only fault {r}")
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.Bogus.Param", "argument": "X"})
    check(r and r[0].get("fault_code") == "9005", f"set unknown fault {r}")
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.ManagementServer.PeriodicInformInterval", "argument": "abc"})
    check(r and r[0].get("fault_code") == "9007", f"set invalid unsigned fault {r}")
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.ManagementServer.PeriodicInformInterval", "argument": "0"})
    check(r == [], "queue valid set for fault abort test")
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.ManagementServer.URL", "argument": "ftp://bad"})
    check(r == [], f"set invalid URL staged until apply {r}")
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.ManagementServer.URL", "argument": "ftp://bad2"})
    # value type string passes tree validation; apply should fail 9007
    r = env.call(p, {"command": "apply", "class": "value"})
    check(r and r[0].get("fault_code") == "9007", f"apply invalid URL fault {r}")

    # Notifications set/apply
    r = env.call(p, {"command": "set", "class": "notification", "parameter": "Device.WiFi.SSID.2.SSID", "argument": "2"})
    check(r == [], "set notification staged")
    r = env.call(p, {"command": "apply", "class": "notification"})
    check(r == [{"status": "1"}], f"apply notification {r}")
    check(note_get(env, p, "Device.WiFi.SSID.2.SSID") == "2", "notification persists 2")
    nf = open(os.path.join(env.state, "notifications")).read()
    check("2 Device.WiFi.SSID.2.SSID" in nf, f"notify file content {nf!r}")

    # AddObject NAT PortMapping
    r = env.call(p, {"command": "add", "parameter": "Device.NAT.PortMapping."})
    check(r and r[0].get("status") == "1" and r[0].get("instance") == "2", f"add portmapping {r}")
    r = env.call(p, {"command": "apply", "class": "object", "argument": "k"})
    check(r == [], "apply object silent")
    r = env.call(p, {"command": "get", "class": "value", "parameter": "Device.NAT.PortMappingNumberOfEntries"})
    check(r and r[0].get("value") == "2", f"portmapping count after add {r}")
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.NAT.PortMapping.2.Description", "argument": "SSH"})
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.NAT.PortMapping.2.ExternalPort", "argument": "2222"})
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.NAT.PortMapping.2.InternalPort", "argument": "22"})
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.NAT.PortMapping.2.InternalClient", "argument": "192.168.1.30"})
    r = env.call(p, {"command": "apply", "class": "value"})
    check(r and r[0].get("status") == "1", f"configure new portmapping {r}")
    fw = open(os.path.join(env.uci, "firewall")).read()
    check("config redirect 'tr069_1'" in fw and "option src_dport '2222'" in fw and "option dest_port '22'" in fw, f"new redirect in UCI")
    r = env.call(p, {"command": "get", "class": "value", "parameter": "Device.NAT.PortMapping.2.Description"})
    check(r and r[0].get("value") == "SSH", f"get new portmapping description {r}")
    r = env.call(p, {"command": "delete", "parameter": "Device.NAT.PortMapping.2."})
    check(r and r[0].get("status") == "1", f"delete portmapping {r}")
    env.call(p, {"command": "apply", "class": "object", "argument": "k"})
    r = env.call(p, {"command": "get", "class": "value", "parameter": "Device.NAT.PortMappingNumberOfEntries"})
    check(r and r[0].get("value") == "1", f"portmapping count after delete {r}")

    # AddObject DHCP StaticAddress
    r = env.call(p, {"command": "add", "parameter": "Device.DHCPv4.Server.Pool.1.StaticAddress."})
    check(r and r[0].get("status") == "1" and r[0].get("instance") == "2", f"add static address {r}")
    env.call(p, {"command": "apply", "class": "object", "argument": "k"})
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.DHCPv4.Server.Pool.1.StaticAddress.2.MACAddress", "argument": "02:11:22:33:44:99"})
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.DHCPv4.Server.Pool.1.StaticAddress.2.IPAddress", "argument": "192.168.1.99"})
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.DHCPv4.Server.Pool.1.StaticAddress.2.HostName", "argument": "printer"})
    r = env.call(p, {"command": "apply", "class": "value"})
    check(r and r[0].get("status") == "1", f"configure static address {r}")
    dh = open(os.path.join(env.uci, "dhcp")).read()
    check("config host 'tr069_1'" in dh and "option ip '192.168.1.99'" in dh and "option name 'printer'" in dh, "static host in UCI")
    r = env.call(p, {"command": "get", "class": "value", "parameter": "Device.DHCPv4.Server.Pool.1.StaticAddressNumberOfEntries"})
    check(r and r[0].get("value") == "2", f"static count after add {r}")

    # TR-098 set tests
    env.call(p, {"command": "set", "class": "value", "parameter": "InternetGatewayDevice.ManagementServer.PeriodicInformInterval", "argument": "120"})
    env.call(p, {"command": "set", "class": "value", "parameter": "InternetGatewayDevice.LANDevice.1.WLANConfiguration.2.SSID", "argument": "IgdNet"})
    env.call(p, {"command": "set", "class": "value", "parameter": "InternetGatewayDevice.LANDevice.1.WLANConfiguration.2.PreSharedKey.1.KeyPassphrase", "argument": "supersecret"})
    r = env.call(p, {"command": "apply", "class": "value"})
    check(r and r[0].get("status") == "1", f"IGD apply {r}")
    tr = open(os.path.join(env.uci, "tr069")).read()
    wl = open(os.path.join(env.uci, "wireless")).read()
    check("option periodic_interval '120'" in tr, "IGD interval updated")
    check("option ssid 'IgdNet'" in wl and "option key 'supersecret'" in wl and "option encryption 'psk2'" in wl, "IGD WLAN updated with auto psk2")

    # Diagnostics: ping
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.IPPingDiagnostics.Host", "argument": "127.0.0.1"})
    r = env.call(p, {"command": "set", "class": "value", "parameter": "Device.IPPingDiagnostics.DiagnosticsState", "argument": "Requested"})
    r = env.call(p, {"command": "apply", "class": "value"})
    check(r and r[0].get("status") == "1", f"ping apply {r}")
    state = "Requested"
    for _ in range(50):
        r = env.call(p, {"command": "get", "class": "value", "parameter": "Device.IPPingDiagnostics.DiagnosticsState"})
        state = r[0].get("value") if r else ""
        if state and state != "Requested":
            break
        time.sleep(0.1)
    check(state == "Complete", f"ping state {state}")
    for path, exp in [("Device.IPPingDiagnostics.SuccessCount", "3"), ("Device.IPPingDiagnostics.FailureCount", "0"),
                      ("Device.IPPingDiagnostics.MinimumResponseTime", "1"), ("Device.IPPingDiagnostics.AverageResponseTime", "2"),
                      ("Device.IPPingDiagnostics.MaximumResponseTime", "3")]:
        r = env.call(p, {"command": "get", "class": "value", "parameter": path})
        check(r and r[0].get("value") == exp, f"ping {path} = {r[0].get('value') if r else r}")

    # TraceRoute
    env.call(p, {"command": "set", "class": "value", "parameter": "Device.TraceRouteDiagnostics.Host", "argument": "8.8.8.8"})
    env.call(p, {"command": "set", "class": "value", "parameter": "Device.TraceRouteDiagnostics.DiagnosticsState", "argument": "Requested"})
    r = env.call(p, {"command": "apply", "class": "value"})
    for _ in range(50):
        r = env.call(p, {"command": "get", "class": "value", "parameter": "Device.TraceRouteDiagnostics.DiagnosticsState"})
        if r and r[0].get("value") != "Requested": break
        time.sleep(0.1)
    check(r and r[0].get("value") == "Complete", f"trace state {r}")
    r = env.call(p, {"command": "get", "class": "value", "parameter": "Device.TraceRouteDiagnostics.RouteHopsNumberOfEntries"})
    check(r and r[0].get("value") == "2", f"trace hops count {r}")
    r = env.call(p, {"command": "get", "class": "value", "parameter": "Device.TraceRouteDiagnostics.RouteHops.2.HopHostAddress"})
    check(r and r[0].get("value") == "8.8.8.8", f"trace hop2 {r}")

    # DownloadDiagnostics
    env.call(p, {"command": "set", "class": "value", "parameter": "Device.DownloadDiagnostics.URL", "argument": "http://speed.example.test/file"})
    env.call(p, {"command": "set", "class": "value", "parameter": "Device.DownloadDiagnostics.DiagnosticsState", "argument": "Requested"})
    r = env.call(p, {"command": "apply", "class": "value"})
    for _ in range(50):
        r = env.call(p, {"command": "get", "class": "value", "parameter": "Device.DownloadDiagnostics.DiagnosticsState"})
        if r and r[0].get("value") != "Requested": break
        time.sleep(0.1)
    check(r and r[0].get("value") == "Complete", f"dl diag state {r}")
    r = env.call(p, {"command": "get", "class": "value", "parameter": "Device.DownloadDiagnostics.TotalBytesReceived"})
    check(r and r[0].get("value") == "16", f"dl diag bytes {r}")

    # NSLookup via IGD path
    env.call(p, {"command": "set", "class": "value", "parameter": "InternetGatewayDevice.NSLookupDiagnostics.HostName", "argument": "example.org"})
    env.call(p, {"command": "set", "class": "value", "parameter": "InternetGatewayDevice.NSLookupDiagnostics.DiagnosticsState", "argument": "Requested"})
    r = env.call(p, {"command": "apply", "class": "value"})
    for _ in range(50):
        r = env.call(p, {"command": "get", "class": "value", "parameter": "Device.NSLookupDiagnostics.DiagnosticsState"})
        if r and r[0].get("value") != "Requested": break
        time.sleep(0.1)
    check(r and r[0].get("value") == "Complete", f"ns diag state {r}")
    r = env.call(p, {"command": "get", "class": "value", "parameter": "Device.NSLookupDiagnostics.SuccessCount"})
    check(r and r[0].get("value") == "3", f"ns diag success {r}")

    # Firmware download disabled (allow_firmware_upgrade=0)
    r = env.call(p, {"command": "download", "url": "http://fw.example.test/fw.bin", "file_type": "1 Firmware Upgrade Image"})
    check(r and r[0].get("fault_code") == "9003", f"download disabled fault {r}")
    # Enable firmware upgrade by editing fixture + new process
    tr = open(os.path.join(env.uci, "tr069")).read().replace("option allow_firmware_upgrade '0'", "option allow_firmware_upgrade '1'")
    open(os.path.join(env.uci, "tr069"), "w").write(tr)
    r = env.call(p, {"command": "download", "url": "http://fw.example.test/fw.bin", "file_type": "2 Web Content"})
    check(r and r[0].get("fault_code") == "9003", f"download wrong filetype fault {r}")
    r = env.one({"command": "download", "url": "ftp://fw.example.test/fw.bin", "file_type": "1 Firmware Upgrade Image"})
    check(r and r[0].get("fault_code") == "9013", f"download bad proto fault {r}")
    env.call(p, {"command": "download", "url": "http://fw.example.test/fw.bin", "file_type": "1 Firmware Upgrade Image", "file_size": "0", "user_name": "u", "password": "p"})
    # p cached old tr069 allow_firmware_upgrade=0 (same process cache) -> 9003; use fresh process
    r = env.one({"command": "download", "url": "http://fw.example.test/fw.bin", "file_type": "1 Firmware Upgrade Image", "file_size": "", "user_name": "u", "password": "p"})
    check(r and r[0].get("status") == "1", f"download enabled status {r}")
    check(os.path.exists(os.path.join(env.dl, "firmware.bin")), "firmware.bin exists")
    r = env.one({"command": "apply", "class": "download", "argument": "1 Firmware Upgrade Image"})
    check(r and r[0].get("status") == "1", f"apply download status {r}")
    log = env.log_text()
    check("sysupgrade -T" in log, "sysupgrade -T validation invoked")
    check("sysupgrade " in log and " -n " not in log, "apply download runs keep-config sysupgrade")
    # Stage2 handoff signature: sysupgrade CLI prints the marker, then ubus
    # reports connection failure (rc=10). Must still be treated as success.
    r = env.one({"command": "apply", "class": "download", "argument": "1 Firmware Upgrade Image"},
                extra_env={"STUB_SYSUPGRADE_RUN_RC": "10", "STUB_SYSUPGRADE_RUN_MARKER": "1"})
    check(r and r[0].get("status") == "1", f"apply download stage2 marker rc10 treated as success {r}")
    # Genuine stage1 failure (no marker, rc=1) must report fault 9010.
    r = env.one({"command": "apply", "class": "download", "argument": "1 Firmware Upgrade Image"},
                extra_env={"STUB_SYSUPGRADE_RUN_RC": "1", "STUB_SYSUPGRADE_RUN_MARKER": "0"})
    check(r and r[0].get("fault_code") == "9010", f"apply download genuine failure fault 9010 {r}")
    # clean-upgrade mode passes -n
    tr = open(os.path.join(env.uci, "tr069")).read().replace("option firmware_keep_config '1'", "option firmware_keep_config '0'")
    open(os.path.join(env.uci, "tr069"), "w").write(tr)
    env.one({"command": "download", "url": "http://fw.example.test/fw.bin", "file_type": "1 Firmware Upgrade Image"})
    r = env.one({"command": "apply", "class": "download", "argument": "1 Firmware Upgrade Image"})
    check(r and r[0].get("status") == "1", f"apply download clean status {r}")
    check("sysupgrade -n " in env.log_text(), "clean upgrade passes -n")

    # Upload config backup
    r = env.one({"command": "upload", "url": "http://acs.example.test/upload", "file_type": "1 Vendor Configuration File", "user_name": "u", "password": "p"})
    check(r and r[0].get("status") == "1", f"upload config status {r}")
    log = env.log_text()
    check("sysupgrade -b" in log and "curl" in log and " -T " in log, "upload invokes backup + curl -T")

    # Reboot / factory reset
    r = env.one({"command": "reboot"})
    check(r and r[0].get("status") == "1", f"reboot status {r}")
    r = env.one({"command": "factory_reset"})
    check(r and r[0].get("status") == "1", f"factory_reset status {r}")
    time.sleep(1.5)
    log = env.log_text()
    check("reboot" in log and "firstboot -y" in log, "reboot/firstboot stubs invoked")

    # clean shutdown
    p.stdin.write(json.dumps({"command": "exit"}) + "\n"); p.stdin.flush(); p.wait(timeout=5)
    return env

def test_value_change():
    env = Env()
    p = env.start()
    env.call(p, {"command": "set", "class": "notification", "parameter": "Device.WiFi.SSID.2.SSID", "argument": "2"})
    env.call(p, {"command": "apply", "class": "notification"})
    # initialize baseline
    r = env.call(p, {"command": "update_value_change"})
    check(r == [], "update_value_change silent")
    p.stdin.write(json.dumps({"command": "exit"}) + "\n"); p.stdin.flush(); p.wait(timeout=5)
    # no change -> empty
    r = env.one({"command": "check_value_change"})
    check(r == [], f"check_value_change no change {r}")
    # modify fixture wifi ssid
    wl = open(os.path.join(env.uci, "wireless")).read().replace("option ssid 'OpenWrt'", "option ssid 'ChangedNet'")
    open(os.path.join(env.uci, "wireless"), "w").write(wl)
    r = env.one({"command": "check_value_change"})
    check(len(r) == 1 and r[0].get("parameter") == "Device.WiFi.SSID.2.SSID"
          and r[0].get("value") == "ChangedNet" and r[0].get("notification") == "2"
          and r[0].get("type") == "xsd:string", f"check_value_change detects change {r}")

def main():
    if not os.path.exists(JSHN_SH):
        print("missing jshn.sh", JSHN_SH); return 2
    print("=== basic data model / protocol tests ===")
    test_basic()
    print("=== value change tests ===")
    test_value_change()
    print()
    if failures:
        print(f"{len(failures)} FAILURES")
        return 1
    print("ALL TESTS PASSED")
    return 0

if __name__ == "__main__":
    sys.exit(main())
