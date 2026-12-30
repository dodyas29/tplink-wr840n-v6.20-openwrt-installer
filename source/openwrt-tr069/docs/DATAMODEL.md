# Data model (TR-098 + TR-181)

Both roots remain queryable. TR-181 paths are canonical; TR-098 paths are
translated in `get.sh` (`dm_098_to_canon`) to the same getters/setters so
provisioning either through GenieACS presets using TR-098 or TR-181 works on
the same device. To make GenieACS select the TR-098 data model used by ONT
dashboards, Inform and root GetParameterNames advertise only
`InternetGatewayDevice.`; direct `Device.*` requests remain supported. Each
root only lists its own subtree.

## Objects

### Shared management/system (both roots, same leaf names)

- `DeviceInfo.` Manufacturer, ManufacturerOUI, ModelName, Description,
  ProductClass, SerialNumber, HardwareVersion, SoftwareVersion,
  ProvisioningCode (RW), UpTime, MemoryStatus.{Total,Free}.
- `ManagementServer.` URL (RW), Username (RW), Password (RW),
  PeriodicInformEnable (RW), PeriodicInformInterval (RW),
  PeriodicInformTime (RW), ParameterKey (RW), ConnectionRequestURL (RO),
  ConnectionRequestUsername (RW), ConnectionRequestPassword (RW),
  UpgradesManaged (RO), KickURL (RO).
- `Time.` Enable, Status, CurrentLocalTime, CurrentUTCTime, LocalTimeZone (RW),
  LocalTimeZoneName (RW), DaylightSavingUsed, TimeSource.
- `UserInterface.` PasswordRequired, PasswordUserSelectable, UpgradeAvailable,
  AvailableLanguages ("en,id").
- `RootDataModelVersion` = "2.13" (Device) / "1.7" (TR-098).

ManagementServer writes map to `/etc/config/tr069` (`acs.*`, `local.*`), commit
with `config_load=1` so easycwmpd reloads URL/credentials/timers after the
session; sysupgrade keeps `/etc/config/tr069`.

### TR-181 objects (`Device.`)

- `Hosts.Host.N.` IPAddress, MACAddress, HostName, Active, InterfaceType,
  LeaseTimeRemaining (from `/tmp/dhcp.leases` + `/proc/net/arp`).
- `Ethernet.Interface.N.` Enable, Status, Name, MACAddress, Speed, Duplex,
  `Stats.*` (sysfs). `InterfaceNumberOfEntries`.
- `Bridging.Bridge.N.` Enable, Status, Name, PortNumberOfEntries,
  `Port.M.{Enable,Status,Name,LowerLayers}` (sysfs brif).
- `IP.Interface.N.` Enable, Status, Name, Type, IPv4Enable, IPv6Enable,
  IPv4AddressNumberOfEntries, `IPv4Address.1.{Enable,Status,AddressingType,IPAddress,SubnetMask}`,
  IPv6Address.1.{IPAddress,PrefixLength}, `Stats.*` (ubus dump + sysfs stats).
- `DHCPv4.Client.N.` Enable, Status, Interface, IPAddress, SubnetMask,
  DNSServers (for `proto dhcp` network interfaces).
- `DHCPv4.Server.Pool.N.` Enable (RW), Status, Interface, LeaseTime (RW, seconds
  or 4294967295=infinite), MinAddress/MaxAddress (RW computed from OpenWrt
  `start`/`limit` offsets), SubnetMask, IPRouters, DNSServers, DomainName,
  `StaticAddress.M.{Enable,MACAddress(RW),IPAddress(RW),HostName(RW)}`.
  `PoolNumberOfEntries`.
- `DHCPv6.Server.Pool.1.` Enable, Status, Interface (from dhcp `ra`/`dhcpv6`).
- `NAT.PortMapping.N.` Enable (RW), Status, Description (RW), Protocol (RW),
  ExternalPort/ExternalPortEndRange (RW), InternalPort (RW), InternalClient
  (RW), RemoteHost (RW). Backed by UCI firewall `redirect` DNAT sections.
  `PortMappingNumberOfEntries`.
- `Routing.Router.1.` Enable, `IPv4ForwardingNumberOfEntries`,
  `IPv4Forwarding.N.{Enable,Status,DestIPAddress,DestSubnetMask,GatewayIPAddress,Interface,Metric}`
  from `ip -4 route show`.
- `Firewall.` Enable, Version (fw3/fw4), Config.
- `WiFi.Radio.N.` Enable (RW), Status, Name, OperatingFrequencyBand,
  SupportedFrequencyBands, CurrentOperatingChannel, Channel (RW),
  AutoChannelEnable (RW), OperatingChannelBandwidth (RW),
  CountryCode (RW), TransmitPower (RW).
- `WiFi.SSID.N.` Enable (RW), Status, Name (UCI section), SSID (RW),
  MACAddress, BSSID, LowerLayers (radio path).
- `WiFi.AccessPoint.N.` Enable (RW), Status, SSIDReference,
  SSIDAdvertisementEnabled (RW), `Security.{ModeEnabled(RW),KeyPassphrase(RW),WEPKey(RW)}`,
  AssociatedDeviceNumberOfEntries, `AssociatedDevice.M.{MACAddress,SignalStrength,LastDataDownlinkRate,LastDataUplinkRate,Active}`
  (from `iw dev <if> station dump`).
- Diagnostics: `IPPingDiagnostics.`, `TraceRouteDiagnostics.` (with
  `RouteHops.N.{HopHost,HopHostAddress,HopRTTimes}`), `DownloadDiagnostics.`,
  `UploadDiagnostics.`, `NSLookupDiagnostics.` — see below.

### TR-098 objects (`InternetGatewayDevice.`)

- `LANDevice.1.LANHostConfigManagement.` DHCPServerEnable (RW), MinAddress (RW),
  MaxAddress (RW), SubnetMask, IPRouters, DomainName, DNSServers,
  DHCPLeaseTime (RW) — maps to `DHCPv4.Server.Pool.<lan>`.
- `LANDevice.1.LANEthernetInterfaceConfig.N.` Enable, Status, MACAddress,
  MaxBitRate, Stats → `Ethernet.Interface.N`.
- `LANDevice.1.WLANConfiguration.N.` Enable (RW), Status, SSID (RW), BSSID,
  MACAddress, Channel (RW), AutoChannelEnable (RW), RadioEnabled (RW),
  SSIDAdvertisementEnabled (RW), BeaconType (RW), BasicEncryptionModes,
  BasicAuthenticationMode, WPAEncryptionModes, WPAAuthenticationMode,
  IEEE11iEncryptionModes, IEEE11iAuthenticationMode,
  PreSharedKeyNumberOfEntries, `PreSharedKey.1.{KeyPassphrase(RW),PreSharedKey(RW)}`,
  AssociatedDeviceNumberOfEntries, `AssociatedDevice.M.*`.
- `LANDevice.1.Hosts.Host.N.` HostName, IPAddress, MACAddress, Active,
  InterfaceType, LeaseTimeRemaining → `Hosts.Host.N`.
- `WANDevice.1.WANConnectionDevice.1.WANIPConnection.1.` (non-PPP WAN:
  dhcp/static) or `WANPPPConnection.1.` (pppoe/ppp): Enable, ConnectionStatus,
  ExternalIPAddress, SubnetMask, DefaultGateway, DNSServers, MACAddress, Name,
  ConnectionType ("IP_Routed"), AddressingType, Username/Password (PPP, RW),
  `PortMapping.N.*` (alias to NAT PortMapping), `Stats.*`.
  `WANIPConnectionNumberOfEntries` / `WANPPPConnectionNumberOfEntries` reflect
  the active WAN protocol.
- `Layer3Forwarding.Forwarding.N.*` → `Routing.Router.1.IPv4Forwarding.N.*`.
- `DeviceInfo`, `ManagementServer`, `Time`, `UserInterface`, all diagnostics,
  `Firewall.`, `RootDataModelVersion`.

## Writable parameters

ManagementServer URL/credentials/periodic/ParameterKey/CR credentials,
DeviceInfo.ProvisioningCode, Time.LocalTimeZone/LocalTimeZoneName,
DHCPv4 pool Enable/LeaseTime/MinAddress/MaxAddress and StaticAddress fields,
NAT PortMapping fields, WiFi Radio Enable/Channel/AutoChannelEnable/
OperatingChannelBandwidth/CountryCode/TransmitPower, WiFi SSID Enable/SSID,
AccessPoint Enable/SSIDAdvertisementEnabled/Security ModeEnabled/KeyPassphrase/
WEPKey, TR-098 WLANConfiguration Enable/SSID/Channel/AutoChannelEnable/
RadioEnabled/SSIDAdvertisementEnabled/BeaconType/PreSharedKey, and diagnostics
configuration + DiagnosticsState=Requested/None.

Read-only objects still return fault 9008 on set attempts; unknown paths return
9005; invalid types/values return 9007; apply failures (e.g. URL not
http/https, invalid pool range) return 9007.

## Writes and composite behaviour

- `Radio.N.OperatingChannelBandwidth` accepts 20/40/80/160/320MHz, preserves
  VHT/HE/EHT prefix when raising bandwidth, rejects >40MHz on 2.4GHz.
- `PreSharedKey`/`KeyPassphrase` setters auto-select `psk2` only when the
  interface is currently open (`none`) and no `BeaconType`/`ModeEnabled` is
  staged in the same batch; an explicit mode always wins.
- NAT range endpoints are resolved together using staged overrides.
- DHCP MinAddress/MaxAddress are resolved together against the pool subnet
  base/mask; `start=min-base`, `limit=max-min+1`.

## Notifications

- `/etc/tr069/notifications` stores `<0|1|2> <parameter or object-prefix.>`.
  Object-prefix entries ending in `.` apply to all descendant leaf getters.
- GetParameterAttributes returns exact or longest-prefix attribute.
- SetParameterAttributes validates existence, accepts 0/1/2, rewrites the file
  on apply notification and resets baselines.
- `update_value_change` (on daemon config load) initializes baselines;
  `check_value_change` (60 s timer and hotplug notify) emits changed leaves as
  `{parameter,value,notification,type}` JSON. Notification 2 triggers an
  immediate Inform; 1 queues a VALUE CHANGE event for the next session.

## Diagnostics flow

- Setting `DiagnosticsState=Requested` (with Host/URL/HostName) launches a
  background probe and returns status 1; state is `Requested` until done, then
  `Complete` or `Error_MissingArgument`/`Error_InternalError`; the background
  job calls `ubus call tr069 inform '{"event":"8 diagnostics complete"}'`.
- IPPing: `ping -c reps -W timeout -s size [-I iface]`, parses transmitted/
  received and min/avg/max RTT.
- TraceRoute: `traceroute -m max -q tries -w timeout`, stores hop table.
- Download/Upload: `curl` with HTTP(S)-only protocols and timeouts; totals and
  BOM/EOM times recorded. Upload creates a bounded zero file (FileSize,
  default 64 KiB, max 10 MiB).
- NSLookup: `nslookup` repeated NumberOfRepetitions times.

## Hosts / Wi-Fi specifics

- Physical ethernet list = `/sys/class/net/*` filtered to `eth*`, `lan*`,
  `wan`, `sw*`, excluding bridges/batman/wlan/VLAN/ppp/etc.
- Wi-Fi radios/ifaces follow UCI `wifi-device`/`wifi-iface` order; ifname is
  resolved from UCI `ifname` or `iw dev` (matching radio `phy`/SSID). Mesh
  interfaces use `mesh_id` as SSID.
- Interface numbering for `Device.IP.Interface.N` follows
  `network.interface dump` order; hosts follow lease then ARP order; routes
  follow `ip -4 route show` order.

## TR-098 compatibility notes

- TR-098 has no direct WPA3 fields; WPA3-SAE maps to `BeaconType=11i`,
  `IEEE11iAuthenticationMode=Personal`, `IEEE11iEncryptionModes=AESEncryption`;
  setting `BeaconType` maps to `none`/`psk`/`psk2`/`psk-mixed`.
- SIM/voice/USB/ATM/PTM objects are not applicable to generic OpenWrt routers
  and are not exposed.
