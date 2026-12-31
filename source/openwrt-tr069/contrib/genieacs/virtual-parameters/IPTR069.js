// TR069 IP: prefer the advertised Connection Request URL, then WAN (PPP/IP)
// ExternalIPAddress, and only then a non-loopback Device.IP.Interface.
function isUsableIp(ip) {
    return !!ip && ip !== "0.0.0.0" && ip !== "::" && ip !== "::1" && !/^127\./.test(ip);
}

let result = "";

// 1) ManagementServer.ConnectionRequestURL is the authoritative management IP.
let cr = declare("InternetGatewayDevice.ManagementServer.ConnectionRequestURL", {value: Date.now()});
if (cr.size && cr.value && cr.value[0]) {
    let m = String(cr.value[0]).match(/^https?:\/\/(\[[^\]]+\]|[^\/:]+)/);
    if (m) {
        let host = m[1].replace(/^\[|\]$/g, "");
        if (isUsableIp(host)) result = host;
    }
}

// 2) WAN PPPoE or IP connection ExternalIPAddress (skip bridge).
if (!result) {
    let keys = [
        'InternetGatewayDevice.WANDevice.*.WANConnectionDevice.*.WANPPPConnection.*.ExternalIPAddress',
        'InternetGatewayDevice.WANDevice.*.WANConnectionDevice.*.WANIPConnection.*.ExternalIPAddress'
    ];
    result = getWanIp(keys);
}

// 3) Last resort: a non-loopback/non-LAN Device.IP.Interface address.
if (!result) {
    result = getDeviceIp();
}

return {writable: false, value: [result, "xsd:string"]};

function getWanIp(keys) {
    for (let key of keys) {
        if (key.includes('ExternalIPAddress')) {
            let connectionTypeKey = key.replace('ExternalIPAddress', 'ConnectionType');
            let connectionType = declare(connectionTypeKey, {value: Date.now()});
            if (connectionType.size && connectionType.value && connectionType.value[0] === 'bridge') {
                continue;
            }
        }

        let d = declare(key, {path: Date.now() - (120 * 1000), value: Date.now()});
        for (let item of d) {
            let ip = item.value && item.value[0];
            if (isUsableIp(ip)) return ip;
        }
    }
    return '';
}

function getDeviceIp() {
    let addrs = declare("Device.IP.Interface.*.IPv4Address.1.IPAddress", {value: Date.now()});
    let candidate = '';
    for (let item of addrs) {
        let ip = item.value && item.value[0];
        if (!isUsableIp(ip)) continue;
        let ifacePath = String(item.path || "").match(/^(Device\.IP\.Interface\.\d+)\./);
        let name = "";
        if (ifacePath) {
            let n = declare(ifacePath[1] + ".Name", {value: Date.now()});
            if (n.size && n.value && n.value[0]) name = String(n.value[0]).toLowerCase();
        }
        if (/(^|[-_])(wan|ppp|tr069|mgmt)/.test(name)) return ip;
        if (name === "lan" || name === "loopback" || name === "lo") continue;
        if (!candidate) candidate = ip;
    }
    return candidate;
}
