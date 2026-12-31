#!/bin/sh
# Schema emission for TR-181 (Device.) and TR-098 (InternetGatewayDevice.).
# Format per line: <path>|<writable 0|1>|<xsd type or "-" for object>

t_obj() {
	printf '%s.|0|-\n' "$1"
}

t_leaf() {
	printf '%s|%s|%s\n' "$1" "$2" "$3"
}

# --- Shared object schemas --------------------------------------------------

t_deviceinfo() {
	local p="$1"
	t_obj "$p"
	t_leaf "$p.Manufacturer" 0 xsd:string
	t_leaf "$p.ManufacturerOUI" 0 xsd:string
	t_leaf "$p.ModelName" 0 xsd:string
	t_leaf "$p.Description" 0 xsd:string
	t_leaf "$p.ProductClass" 0 xsd:string
	t_leaf "$p.SerialNumber" 0 xsd:string
	t_leaf "$p.HardwareVersion" 0 xsd:string
	t_leaf "$p.SoftwareVersion" 0 xsd:string
	t_leaf "$p.ProvisioningCode" 1 xsd:string
	t_leaf "$p.UpTime" 0 xsd:unsignedInt
	t_obj "$p.MemoryStatus"
	t_leaf "$p.MemoryStatus.Total" 0 xsd:unsignedInt
	t_leaf "$p.MemoryStatus.Free" 0 xsd:unsignedInt
}

t_management() {
	local p="$1"
	t_obj "$p"
	t_leaf "$p.URL" 1 xsd:string
	t_leaf "$p.Username" 1 xsd:string
	t_leaf "$p.Password" 1 xsd:string
	t_leaf "$p.PeriodicInformEnable" 1 xsd:boolean
	t_leaf "$p.PeriodicInformInterval" 1 xsd:unsignedInt
	t_leaf "$p.PeriodicInformTime" 1 xsd:dateTime
	t_leaf "$p.ParameterKey" 1 xsd:string
	t_leaf "$p.ConnectionRequestURL" 0 xsd:string
	t_leaf "$p.ConnectionRequestUsername" 1 xsd:string
	t_leaf "$p.ConnectionRequestPassword" 1 xsd:string
	t_leaf "$p.UpgradesManaged" 0 xsd:boolean
	t_leaf "$p.KickURL" 0 xsd:string
}

t_time() {
	local p="$1"
	t_obj "$p"
	t_leaf "$p.Enable" 0 xsd:boolean
	t_leaf "$p.Status" 0 xsd:string
	t_leaf "$p.CurrentLocalTime" 0 xsd:dateTime
	t_leaf "$p.LocalTimeZone" 1 xsd:string
	t_leaf "$p.LocalTimeZoneName" 1 xsd:string
	t_leaf "$p.DaylightSavingUsed" 0 xsd:boolean
	t_leaf "$p.CurrentUTCTime" 0 xsd:dateTime
	t_leaf "$p.TimeSource" 0 xsd:string
}

t_userinterface() {
	local p="$1"
	t_obj "$p"
	t_leaf "$p.PasswordRequired" 0 xsd:boolean
	t_leaf "$p.PasswordUserSelectable" 0 xsd:boolean
	t_leaf "$p.UpgradeAvailable" 0 xsd:boolean
	t_leaf "$p.AvailableLanguages" 0 xsd:string
}

t_ping() {
	local p="$1"
	t_obj "$p"
	t_leaf "$p.DiagnosticsState" 1 xsd:string
	t_leaf "$p.Host" 1 xsd:string
	t_leaf "$p.NumberOfRepetitions" 1 xsd:unsignedInt
	t_leaf "$p.Timeout" 1 xsd:unsignedInt
	t_leaf "$p.DataBlockSize" 1 xsd:unsignedInt
	t_leaf "$p.DSCP" 1 xsd:unsignedInt
	t_leaf "$p.Interface" 1 xsd:string
	t_leaf "$p.SuccessCount" 0 xsd:unsignedInt
	t_leaf "$p.FailureCount" 0 xsd:unsignedInt
	t_leaf "$p.AverageResponseTime" 0 xsd:unsignedInt
	t_leaf "$p.MinimumResponseTime" 0 xsd:unsignedInt
	t_leaf "$p.MaximumResponseTime" 0 xsd:unsignedInt
}

t_traceroute() {
	local p="$1"
	t_obj "$p"
	t_leaf "$p.DiagnosticsState" 1 xsd:string
	t_leaf "$p.Host" 1 xsd:string
	t_leaf "$p.NumberOfTries" 1 xsd:unsignedInt
	t_leaf "$p.Timeout" 1 xsd:unsignedInt
	t_leaf "$p.DataBlockSize" 1 xsd:unsignedInt
	t_leaf "$p.DSCP" 1 xsd:unsignedInt
	t_leaf "$p.MaxHopCount" 1 xsd:unsignedInt
	t_leaf "$p.Interface" 1 xsd:string
	t_leaf "$p.ResponseTime" 0 xsd:unsignedInt
	t_leaf "$p.RouteHopsNumberOfEntries" 0 xsd:unsignedInt
	dm_diag_trace_hops "$p"
}

t_download_diag() {
	local p="$1"
	t_obj "$p"
	t_leaf "$p.DiagnosticsState" 1 xsd:string
	t_leaf "$p.URL" 1 xsd:string
	t_leaf "$p.Username" 1 xsd:string
	t_leaf "$p.Password" 1 xsd:string
	t_leaf "$p.Timeout" 1 xsd:unsignedInt
	t_leaf "$p.FileSize" 1 xsd:unsignedInt
	t_leaf "$p.TotalBytesReceived" 0 xsd:unsignedLong
	t_leaf "$p.BOMTime" 0 xsd:dateTime
	t_leaf "$p.EOMTime" 0 xsd:dateTime
}

t_upload_diag() {
	local p="$1"
	t_obj "$p"
	t_leaf "$p.DiagnosticsState" 1 xsd:string
	t_leaf "$p.URL" 1 xsd:string
	t_leaf "$p.Username" 1 xsd:string
	t_leaf "$p.Password" 1 xsd:string
	t_leaf "$p.Timeout" 1 xsd:unsignedInt
	t_leaf "$p.FileSize" 1 xsd:unsignedInt
	t_leaf "$p.TotalBytesSent" 0 xsd:unsignedLong
	t_leaf "$p.BOMTime" 0 xsd:dateTime
	t_leaf "$p.EOMTime" 0 xsd:dateTime
}

t_nslookup() {
	local p="$1"
	t_obj "$p"
	t_leaf "$p.DiagnosticsState" 1 xsd:string
	t_leaf "$p.Interface" 1 xsd:string
	t_leaf "$p.HostName" 1 xsd:string
	t_leaf "$p.DNSServer" 1 xsd:string
	t_leaf "$p.Timeout" 1 xsd:unsignedInt
	t_leaf "$p.NumberOfRepetitions" 1 xsd:unsignedInt
	t_leaf "$p.SuccessCount" 0 xsd:unsignedInt
	t_leaf "$p.Status" 0 xsd:string
}

t_stat_leaves() {
	local p="$1"
	t_leaf "$p.BytesSent" 0 xsd:unsignedLong
	t_leaf "$p.BytesReceived" 0 xsd:unsignedLong
	t_leaf "$p.PacketsSent" 0 xsd:unsignedLong
	t_leaf "$p.PacketsReceived" 0 xsd:unsignedLong
	t_leaf "$p.ErrorsSent" 0 xsd:unsignedInt
	t_leaf "$p.ErrorsReceived" 0 xsd:unsignedInt
	t_leaf "$p.UnicastPacketsSent" 0 xsd:unsignedLong
	t_leaf "$p.UnicastPacketsReceived" 0 xsd:unsignedLong
	t_leaf "$p.DiscardPacketsSent" 0 xsd:unsignedInt
	t_leaf "$p.DiscardPacketsReceived" 0 xsd:unsignedInt
	t_leaf "$p.MulticastPacketsSent" 0 xsd:unsignedLong
	t_leaf "$p.MulticastPacketsReceived" 0 xsd:unsignedLong
	t_leaf "$p.BroadcastPacketsSent" 0 xsd:unsignedLong
	t_leaf "$p.BroadcastPacketsReceived" 0 xsd:unsignedLong
}

# --- DHCP helpers ----------------------------------------------------------

# Count DHCP pools (uci dhcp sections of type dhcp) into DM_POOL_COUNT.
dm_pool_count() {
	dm_sec_count dhcp dhcp
	DM_POOL_COUNT="$DM_COUNT"
}

# Find pool index for the LAN interface (section option interface == lan), else 1.
dm_lanpool_index() {
	local f="$DM_CACHE/uci_dhcp/sec_dhcp" i=0 sec iface
	DM_LANPOOL_IDX=1
	[ -f "$f" ] || return 1
	while IFS= read -r sec; do
		i=$((i + 1))
		dm_cfg_var dhcp "$sec" interface; iface="$DM_CFG"
		[ -n "$iface" ] || iface="$sec"
		if [ "$iface" = "lan" ]; then
			DM_LANPOOL_IDX="$i"
			return 0
		fi
	done < "$f"
	return 1
}

# Find pool section by index into DM_POOL_SEC, and interface into DM_POOL_IFACE.
dm_pool_sec() {
	local n="$1"
	if ! dm_sec_nth dhcp dhcp "$n"; then
		return 1
	fi
	DM_POOL_SEC="$DM_SEC"
	dm_cfg_var dhcp "$DM_POOL_SEC" interface
	DM_POOL_IFACE="${DM_CFG:-$DM_POOL_SEC}"
	return 0
}

# Static host (UCI dhcp host) helpers
dm_static_count() {
	dm_sec_count dhcp host
	DM_STATIC_COUNT="$DM_COUNT"
}

dm_static_sec() {
	[ "$1" -ge 1 ] || return 1
	dm_sec_nth dhcp host "$1" || return 1
	DM_STATIC_SEC="$DM_SEC"
	return 0
}

# NAT port mapping (UCI firewall redirect) helpers
dm_portmap_count() {
	dm_sec_count firewall redirect
	DM_PORTMAP_COUNT="$DM_COUNT"
}

dm_portmap_sec() {
	[ "$1" -ge 1 ] || return 1
	dm_sec_nth firewall redirect "$1" || return 1
	DM_PORTMAP_SEC="$DM_SEC"
	return 0
}

# Number of DHCPv4 client interfaces (UCI network interface sections with proto dhcp)
dm_dhcpclient_count() {
	local f="$DM_CACHE/uci_network/sec_interface" sec proto n=0
	: > "$DM_CACHE/dhcpclients"
	[ -f "$f" ] || { DM_CLIENT_COUNT=0; return 0; }
	while IFS= read -r sec; do
		[ -n "$sec" ] || continue
		dm_cfg_var network "$sec" proto; proto="$DM_CFG"
		if [ "$proto" = "dhcp" ]; then
			n=$((n + 1))
			printf '%s\n' "$sec" >> "$DM_CACHE/dhcpclients"
		fi
	done < "$f"
	DM_CLIENT_COUNT="$n"
}

# Prints pool static address schema under p (e.g. Device.DHCPv4.Server.Pool.1)
t_static_addresses() {
	local p="$1" n i
	dm_static_count
	n="$DM_STATIC_COUNT"
	t_leaf "$p.StaticAddressNumberOfEntries" 0 xsd:unsignedInt
	t_obj "$p.StaticAddress"
	i=1
	while [ "$i" -le "$n" ]; do
		t_obj "$p.StaticAddress.$i"
		t_leaf "$p.StaticAddress.$i.Enable" 0 xsd:boolean
		t_leaf "$p.StaticAddress.$i.MACAddress" 1 xsd:string
		t_leaf "$p.StaticAddress.$i.IPAddress" 1 xsd:string
		t_leaf "$p.StaticAddress.$i.HostName" 1 xsd:string
		i=$((i + 1))
	done
}

t_portmapping_leaves() { # $1 = base object path for PortMapping.N (one instance)
	local p="$1"
	t_obj "$p"
	t_leaf "$p.Enable" 1 xsd:boolean
	t_leaf "$p.Status" 0 xsd:string
	t_leaf "$p.Description" 1 xsd:string
	t_leaf "$p.Protocol" 1 xsd:string
	t_leaf "$p.ExternalPort" 1 xsd:unsignedInt
	t_leaf "$p.ExternalPortEndRange" 1 xsd:unsignedInt
	t_leaf "$p.InternalPort" 1 xsd:unsignedInt
	t_leaf "$p.InternalClient" 1 xsd:string
	t_leaf "$p.RemoteHost" 1 xsd:string
}

# --- Protocol / data model detection --------------------------------------

# Sets DM_WAN_PROTO (from network.wan.proto), defaults to dhcp.
dm_wan_proto() {
	dm_uci_preload network
	dm_cfg_var network wan proto
	DM_WAN_PROTO="${DM_CFG:-dhcp}"
}

# --- TR-181 tree -----------------------------------------------------------

dm_emit_181() {
	local p i n idx nl="${DM_QUERY_NL:-0}"
	local do_hosts=1 do_eth=1 do_bridge=1 do_net=1 do_dhcp=1 do_portmap=1 do_routes=1 do_wifi=1 do_assoc=1
	# Scoped GetParameterNames only needs preloads for sections that overlap
	# the prefix; nextLevel=1 ancestors need none, and the heavy iw station
	# dump is reserved for AssociatedDevice/WiFi leaves.
	if [ -n "${DM_QUERY_PREFIX:-}" ]; then
		if [ "$nl" = "1" ]; then
			do_hosts=0; do_eth=0; do_bridge=0; do_net=0; do_dhcp=0; do_portmap=0; do_routes=0; do_wifi=0; do_assoc=0
			dm_q_under "Device.Hosts.Host." && do_hosts=1
			dm_q_under "Device.Ethernet.Interface." && do_eth=1
			dm_q_under "Device.Bridging.Bridge." && do_bridge=1
			dm_q_under "Device.IP.Interface." && do_net=1
			dm_q_under "Device.DHCPv4.Client." && do_dhcp=1
			dm_q_under "Device.DHCPv4.Server.Pool." && do_dhcp=1
			dm_q_under "Device.NAT.PortMapping." && do_portmap=1
			dm_q_under "Device.Routing.Router.1.IPv4Forwarding." && do_routes=1
			dm_q_under "Device.WiFi.Radio." && do_wifi=1
			dm_q_under "Device.WiFi.SSID." && do_wifi=1
			dm_q_under "Device.WiFi.AccessPoint." && do_wifi=1
			if [ "$do_wifi" = "1" ]; then
				case "$DM_QUERY_PREFIX" in
					*AssociatedDevice*) do_assoc=1; DM_SKIP_ASSOC=0; DM_SKIP_IW=0 ;;
				esac
			fi
		else
			dm_q_overlap "Device.Hosts." && do_hosts=1 || do_hosts=0
			dm_q_overlap "Device.Ethernet." && do_eth=1 || do_eth=0
			dm_q_overlap "Device.Bridging." && do_bridge=1 || do_bridge=0
			dm_q_overlap "Device.IP." && do_net=1 || do_net=0
			if dm_q_overlap "Device.DHCPv4." || dm_q_overlap "Device.DHCPv6."; then do_dhcp=1; else do_dhcp=0; fi
			dm_q_overlap "Device.NAT." && do_portmap=1 || do_portmap=0
			dm_q_overlap "Device.Routing." && do_routes=1 || do_routes=0
			dm_q_overlap "Device.WiFi." && do_wifi=1 || do_wifi=0
			[ "$do_wifi" = "1" ] && do_assoc=1 || do_assoc=0
		fi
	fi
	[ "$do_dhcp" = "1" ] && dm_uci_preload network && dm_uci_preload dhcp
	[ "$do_portmap" = "1" ] && dm_uci_preload firewall
	printf 'Device.|0|-\n'
	t_leaf "Device.RootDataModelVersion" 0 xsd:string
	t_deviceinfo "Device.DeviceInfo"
	t_management "Device.ManagementServer"
	t_time "Device.Time"
	t_userinterface "Device.UserInterface"

	# Diagnostics
	t_ping "Device.IPPingDiagnostics"
	t_traceroute "Device.TraceRouteDiagnostics"
	t_download_diag "Device.DownloadDiagnostics"
	t_upload_diag "Device.UploadDiagnostics"
	t_nslookup "Device.NSLookupDiagnostics"

	# Hosts
	[ "$do_hosts" = "1" ] && dm_hosts_preload
	t_obj "Device.Hosts"
	dm_cache_get "$DM_CACHE/hosts_count"; n="${DM_CACHE_VAL:-0}"
	t_leaf "Device.Hosts.HostNumberOfEntries" 0 xsd:unsignedInt
	t_obj "Device.Hosts.Host"
	i=1
	while [ "$i" -le "$n" ]; do
		t_obj "Device.Hosts.Host.$i"
		t_leaf "Device.Hosts.Host.$i.IPAddress" 0 xsd:string
		t_leaf "Device.Hosts.Host.$i.MACAddress" 0 xsd:string
		t_leaf "Device.Hosts.Host.$i.HostName" 0 xsd:string
		t_leaf "Device.Hosts.Host.$i.Active" 0 xsd:boolean
		t_leaf "Device.Hosts.Host.$i.InterfaceType" 0 xsd:string
		t_leaf "Device.Hosts.Host.$i.LeaseTimeRemaining" 0 xsd:int
		i=$((i + 1))
	done

	# Ethernet
	[ "$do_eth" = "1" ] && dm_eth_preload
	t_obj "Device.Ethernet"
	dm_cache_get "$DM_CACHE/eth_count"; n="${DM_CACHE_VAL:-0}"
	t_leaf "Device.Ethernet.InterfaceNumberOfEntries" 0 xsd:unsignedInt
	t_obj "Device.Ethernet.Interface"
	i=1
	while [ "$i" -le "$n" ]; do
		p="Device.Ethernet.Interface.$i"
		t_obj "$p"
		t_leaf "$p.Enable" 0 xsd:boolean
		t_leaf "$p.Status" 0 xsd:string
		t_leaf "$p.Name" 0 xsd:string
		t_leaf "$p.MACAddress" 0 xsd:string
		t_leaf "$p.Speed" 0 xsd:unsignedInt
		t_leaf "$p.Duplex" 0 xsd:boolean
		t_obj "$p.Stats"
		t_stat_leaves "$p.Stats"
		i=$((i + 1))
	done

	# Bridging
	[ "$do_bridge" = "1" ] && dm_bridge_preload
	t_obj "Device.Bridging"
	dm_cache_get "$DM_CACHE/br_count"; n="${DM_CACHE_VAL:-0}"
	t_leaf "Device.Bridging.BridgeNumberOfEntries" 0 xsd:unsignedInt
	t_obj "Device.Bridging.Bridge"
	i=1
	while [ "$i" -le "$n" ]; do
		p="Device.Bridging.Bridge.$i"
		t_obj "$p"
		t_leaf "$p.Enable" 0 xsd:boolean
		t_leaf "$p.Status" 0 xsd:string
		t_leaf "$p.Name" 0 xsd:string
		t_leaf "$p.PortNumberOfEntries" 0 xsd:unsignedInt
		t_obj "$p.Port"
		local pn=0 pline
		if [ -f "$DM_CACHE/br_${i}_ports" ]; then
			while IFS= read -r pline; do [ -n "$pline" ] && pn=$((pn + 1)); done < "$DM_CACHE/br_${i}_ports"
		fi
		local j=1
		while [ "$j" -le "$pn" ]; do
			t_obj "$p.Port.$j"
			t_leaf "$p.Port.$j.Enable" 0 xsd:boolean
			t_leaf "$p.Port.$j.Status" 0 xsd:string
			t_leaf "$p.Port.$j.Name" 0 xsd:string
			t_leaf "$p.Port.$j.LowerLayers" 0 xsd:string
			j=$((j + 1))
		done
		i=$((i + 1))
	done

	# IP interfaces
	[ "$do_net" = "1" ] && dm_net_preload
	t_obj "Device.IP"
	dm_cache_get "$DM_CACHE/net_count"; n="${DM_CACHE_VAL:-0}"
	t_leaf "Device.IP.InterfaceNumberOfEntries" 0 xsd:unsignedInt
	t_obj "Device.IP.Interface"
	i=1
	while [ "$i" -le "$n" ]; do
		p="Device.IP.Interface.$i"
		local addr v6
		dm_net_field "$i" addr; addr="$DM_V"
		dm_net_field "$i" v6; v6="$DM_V"
		t_obj "$p"
		t_leaf "$p.Enable" 0 xsd:boolean
		t_leaf "$p.Status" 0 xsd:string
		t_leaf "$p.Name" 0 xsd:string
		t_leaf "$p.Type" 0 xsd:string
		t_leaf "$p.IPv4Enable" 0 xsd:boolean
		t_leaf "$p.IPv6Enable" 0 xsd:boolean
		t_leaf "$p.IPv4AddressNumberOfEntries" 0 xsd:unsignedInt
		t_leaf "$p.IPv6AddressNumberOfEntries" 0 xsd:unsignedInt
		if [ -n "$addr" ]; then
			t_obj "$p.IPv4Address"
			t_obj "$p.IPv4Address.1"
			t_leaf "$p.IPv4Address.1.Enable" 0 xsd:boolean
			t_leaf "$p.IPv4Address.1.Status" 0 xsd:string
			t_leaf "$p.IPv4Address.1.AddressingType" 0 xsd:string
			t_leaf "$p.IPv4Address.1.IPAddress" 0 xsd:string
			t_leaf "$p.IPv4Address.1.SubnetMask" 0 xsd:string
		fi
		if [ -n "$v6" ]; then
			t_obj "$p.IPv6Address"
			t_obj "$p.IPv6Address.1"
			t_leaf "$p.IPv6Address.1.Enable" 0 xsd:boolean
			t_leaf "$p.IPv6Address.1.Status" 0 xsd:string
			t_leaf "$p.IPv6Address.1.IPAddress" 0 xsd:string
			t_leaf "$p.IPv6Address.1.PrefixLength" 0 xsd:unsignedInt
		fi
		t_obj "$p.Stats"
		t_stat_leaves "$p.Stats"
		i=$((i + 1))
	done

	# DHCPv4
	[ "$do_dhcp" = "1" ] && dm_uci_preload dhcp
	t_obj "Device.DHCPv4"
	dm_dhcpclient_count
	t_leaf "Device.DHCPv4.ClientNumberOfEntries" 0 xsd:unsignedInt
	t_obj "Device.DHCPv4.Client"
	i=1
	while [ "$i" -le "$DM_CLIENT_COUNT" ]; do
		p="Device.DHCPv4.Client.$i"
		t_obj "$p"
		t_leaf "$p.Enable" 0 xsd:boolean
		t_leaf "$p.Status" 0 xsd:string
		t_leaf "$p.Interface" 0 xsd:string
		t_leaf "$p.IPAddress" 0 xsd:string
		t_leaf "$p.SubnetMask" 0 xsd:string
		t_leaf "$p.DNSServers" 0 xsd:string
		i=$((i + 1))
	done
	t_obj "Device.DHCPv4.Server"
	dm_pool_count
	t_leaf "Device.DHCPv4.Server.PoolNumberOfEntries" 0 xsd:unsignedInt
	t_obj "Device.DHCPv4.Server.Pool"
	dm_lanpool_index
	i=1
	while [ "$i" -le "$DM_POOL_COUNT" ]; do
		p="Device.DHCPv4.Server.Pool.$i"
		t_obj "$p"
		t_leaf "$p.Enable" 1 xsd:boolean
		t_leaf "$p.Status" 0 xsd:string
		t_leaf "$p.Interface" 0 xsd:string
		t_leaf "$p.LeaseTime" 1 xsd:unsignedInt
		t_leaf "$p.MinAddress" 1 xsd:string
		t_leaf "$p.MaxAddress" 1 xsd:string
		t_leaf "$p.SubnetMask" 0 xsd:string
		t_leaf "$p.IPRouters" 0 xsd:string
		t_leaf "$p.DNSServers" 0 xsd:string
		t_leaf "$p.DomainName" 0 xsd:string
		if [ "$i" -eq "$DM_LANPOOL_IDX" ]; then
			t_static_addresses "$p"
		else
			t_leaf "$p.StaticAddressNumberOfEntries" 0 xsd:unsignedInt
		fi
		i=$((i + 1))
	done

	# DHCPv6 (minimal)
	t_obj "Device.DHCPv6"
	t_obj "Device.DHCPv6.Server"
	t_leaf "Device.DHCPv6.Server.PoolNumberOfEntries" 0 xsd:unsignedInt
	t_obj "Device.DHCPv6.Server.Pool"
	dm_lanpool_index
	if [ "$DM_LANPOOL_IDX" -ge 1 ]; then
		p="Device.DHCPv6.Server.Pool.1"
		t_obj "$p"
		t_leaf "$p.Enable" 0 xsd:boolean
		t_leaf "$p.Status" 0 xsd:string
		t_leaf "$p.Interface" 0 xsd:string
	fi

	# NAT port mappings
	dm_portmap_count
	t_obj "Device.NAT"
	t_leaf "Device.NAT.PortMappingNumberOfEntries" 0 xsd:unsignedInt
	t_obj "Device.NAT.PortMapping"
	i=1
	while [ "$i" -le "$DM_PORTMAP_COUNT" ]; do
		t_portmapping_leaves "Device.NAT.PortMapping.$i"
		i=$((i + 1))
	done

	# Routing
	[ "$do_routes" = "1" ] && dm_routes_preload
	t_obj "Device.Routing"
	t_leaf "Device.Routing.RouterNumberOfEntries" 0 xsd:unsignedInt
	t_obj "Device.Routing.Router"
	t_obj "Device.Routing.Router.1"
	t_leaf "Device.Routing.Router.1.Enable" 0 xsd:boolean
	dm_cache_get "$DM_CACHE/routes_count"; n="${DM_CACHE_VAL:-0}"
	t_leaf "Device.Routing.Router.1.IPv4ForwardingNumberOfEntries" 0 xsd:unsignedInt
	t_obj "Device.Routing.Router.1.IPv4Forwarding"
	i=1
	while [ "$i" -le "$n" ]; do
		p="Device.Routing.Router.1.IPv4Forwarding.$i"
		t_obj "$p"
		t_leaf "$p.Enable" 0 xsd:boolean
		t_leaf "$p.Status" 0 xsd:string
		t_leaf "$p.DestIPAddress" 0 xsd:string
		t_leaf "$p.DestSubnetMask" 0 xsd:string
		t_leaf "$p.GatewayIPAddress" 0 xsd:string
		t_leaf "$p.Interface" 0 xsd:string
		t_leaf "$p.Metric" 0 xsd:unsignedInt
		i=$((i + 1))
	done

	# Firewall
	t_obj "Device.Firewall"
	t_leaf "Device.Firewall.Enable" 0 xsd:boolean
	t_leaf "Device.Firewall.Version" 0 xsd:string
	t_leaf "Device.Firewall.Config" 0 xsd:string

	# Wi-Fi
	[ "$do_wifi" = "1" ] && dm_wifi_preload
	t_obj "Device.WiFi"
	local rcount icount
	dm_cache_get "$DM_CACHE/wifi_radio_count"; rcount="${DM_CACHE_VAL:-0}"
	dm_cache_get "$DM_CACHE/wifi_iface_count"; icount="${DM_CACHE_VAL:-0}"
	t_leaf "Device.WiFi.RadioNumberOfEntries" 0 xsd:unsignedInt
	t_leaf "Device.WiFi.SSIDNumberOfEntries" 0 xsd:unsignedInt
	t_leaf "Device.WiFi.AccessPointNumberOfEntries" 0 xsd:unsignedInt
	t_obj "Device.WiFi.Radio"
	t_obj "Device.WiFi.SSID"
	t_obj "Device.WiFi.AccessPoint"
	i=1
	while [ "$i" -le "$rcount" ]; do
		p="Device.WiFi.Radio.$i"
		t_obj "$p"
		t_leaf "$p.Enable" 1 xsd:boolean
		t_leaf "$p.Status" 0 xsd:string
		t_leaf "$p.Name" 0 xsd:string
		t_leaf "$p.OperatingFrequencyBand" 0 xsd:string
		t_leaf "$p.SupportedFrequencyBands" 0 xsd:string
		t_leaf "$p.CurrentOperatingChannel" 0 xsd:unsignedInt
		t_leaf "$p.Channel" 1 xsd:unsignedInt
		t_leaf "$p.AutoChannelEnable" 1 xsd:boolean
		t_leaf "$p.OperatingChannelBandwidth" 1 xsd:string
		t_leaf "$p.CountryCode" 1 xsd:string
		t_leaf "$p.TransmitPower" 1 xsd:unsignedInt
		i=$((i + 1))
	done
	i=1
	while [ "$i" -le "$icount" ]; do
		p="Device.WiFi.SSID.$i"
		t_obj "$p"
		t_leaf "$p.Enable" 1 xsd:boolean
		t_leaf "$p.Status" 0 xsd:string
		t_leaf "$p.Name" 0 xsd:string
		t_leaf "$p.SSID" 1 xsd:string
		t_leaf "$p.MACAddress" 0 xsd:string
		t_leaf "$p.BSSID" 0 xsd:string
		t_leaf "$p.LowerLayers" 0 xsd:string
		local ap="Device.WiFi.AccessPoint.$i"
		t_obj "$ap"
		t_leaf "$ap.Enable" 1 xsd:boolean
		t_leaf "$ap.Status" 0 xsd:string
		t_leaf "$ap.SSIDReference" 0 xsd:string
		t_leaf "$ap.SSIDAdvertisementEnabled" 1 xsd:boolean
		t_obj "$ap.Security"
		t_leaf "$ap.Security.ModeEnabled" 1 xsd:string
		t_leaf "$ap.Security.KeyPassphrase" 1 xsd:string
		t_leaf "$ap.Security.WEPKey" 1 xsd:string
		t_leaf "$ap.AssociatedDeviceNumberOfEntries" 0 xsd:unsignedInt
		t_obj "$ap.AssociatedDevice"
		if [ "$do_assoc" = "1" ] && [ "${DM_SKIP_ASSOC:-0}" != "1" ]; then
			dm_wifi_assoc_preload "$i"
		fi
		local an=0 line
		if [ -f "$DM_CACHE/wifi_assoc_$i" ]; then
			while IFS= read -r line; do [ -n "$line" ] && an=$((an + 1)); done < "$DM_CACHE/wifi_assoc_$i"
		fi
		local j=1
		while [ "$j" -le "$an" ]; do
			t_obj "$ap.AssociatedDevice.$j"
			t_leaf "$ap.AssociatedDevice.$j.MACAddress" 0 xsd:string
			t_leaf "$ap.AssociatedDevice.$j.SignalStrength" 0 xsd:int
			t_leaf "$ap.AssociatedDevice.$j.LastDataDownlinkRate" 0 xsd:unsignedInt
			t_leaf "$ap.AssociatedDevice.$j.LastDataUplinkRate" 0 xsd:unsignedInt
			t_leaf "$ap.AssociatedDevice.$j.Active" 0 xsd:boolean
			j=$((j + 1))
		done
		i=$((i + 1))
	done
}

# --- TR-098 tree -----------------------------------------------------------

t_igdn_portmapping_tail() { # $1 = connection base path
	local base="$1" n i
	dm_portmap_count
	n="$DM_PORTMAP_COUNT"
	t_leaf "$base.PortMappingNumberOfEntries" 0 xsd:unsignedInt
	t_obj "$base.PortMapping"
	i=1
	while [ "$i" -le "$n" ]; do
		t_portmapping_leaves "$base.PortMapping.$i"
		i=$((i + 1))
	done
}

t_wan_stats() {
	local p="$1"
	t_obj "$p.Stats"
	t_stat_leaves "$p.Stats"
}

dm_emit_098() {
	local p i n nl="${DM_QUERY_NL:-0}"
	local do_routes=1 do_eth=1 do_wifi=1 do_assoc=1 do_hosts=1 do_wan=1 do_portmap=1
	# Avoid loading every dynamic snapshot for a narrow schema query. For
	# example WLANConfiguration. nextLevel=1 only needs the UCI interface
	# count; skipping iw dev/station dump removes the main latency spike.
	if [ -n "${DM_QUERY_PREFIX:-}" ]; then
		if [ "$nl" = "1" ]; then
			do_routes=0; do_eth=0; do_wifi=0; do_assoc=0; do_hosts=0; do_wan=0; do_portmap=0
			dm_q_under "InternetGatewayDevice.LANDevice.1.LANEthernetInterfaceConfig." && do_eth=1
			dm_q_under "InternetGatewayDevice.LANDevice.1.WLANConfiguration." && do_wifi=1
			dm_q_under "InternetGatewayDevice.LANDevice.1.Hosts.Host." && do_hosts=1
			dm_q_under "InternetGatewayDevice.Layer3Forwarding.Forwarding." && do_routes=1
			dm_q_under "InternetGatewayDevice.WANDevice." && do_wan=1
			if [ "$do_wifi" = "1" ]; then
				case "$DM_QUERY_PREFIX" in
					*AssociatedDevice*) do_assoc=1; DM_SKIP_ASSOC=0; DM_SKIP_IW=0 ;;
				esac
			fi
			case "$DM_QUERY_PREFIX" in
				*WANDevice*PortMapping*) do_portmap=1 ;;
			esac
		else
			dm_q_overlap "InternetGatewayDevice.Layer3Forwarding." && do_routes=1 || do_routes=0
			dm_q_overlap "InternetGatewayDevice.LANDevice.1.LANEthernetInterfaceConfig." && do_eth=1 || do_eth=0
			dm_q_overlap "InternetGatewayDevice.LANDevice.1.WLANConfiguration." && do_wifi=1 || do_wifi=0
			dm_q_overlap "InternetGatewayDevice.LANDevice.1.Hosts." && do_hosts=1 || do_hosts=0
			dm_q_overlap "InternetGatewayDevice.WANDevice." && do_wan=1 || do_wan=0
			[ "$do_wifi" = "1" ] && do_assoc=1 || do_assoc=0
			[ "$do_wan" = "1" ] && do_portmap=1 || do_portmap=0
		fi
	fi
	[ "$do_portmap" = "1" ] && dm_uci_preload firewall
	[ "$do_wan" = "1" ] || DM_WAN_PROTO="${DM_WAN_PROTO:-dhcp}"
	printf 'InternetGatewayDevice.|0|-\n'
	t_leaf "InternetGatewayDevice.RootDataModelVersion" 0 xsd:string
	t_deviceinfo "InternetGatewayDevice.DeviceInfo"
	t_management "InternetGatewayDevice.ManagementServer"
	t_time "InternetGatewayDevice.Time"
	t_userinterface "InternetGatewayDevice.UserInterface"

	t_ping "InternetGatewayDevice.IPPingDiagnostics"
	t_traceroute "InternetGatewayDevice.TraceRouteDiagnostics"
	t_download_diag "InternetGatewayDevice.DownloadDiagnostics"
	t_upload_diag "InternetGatewayDevice.UploadDiagnostics"
	t_nslookup "InternetGatewayDevice.NSLookupDiagnostics"

	# Firewall
	t_obj "InternetGatewayDevice.Firewall"
	t_leaf "InternetGatewayDevice.Firewall.Enable" 0 xsd:boolean
	t_leaf "InternetGatewayDevice.Firewall.Version" 0 xsd:string
	t_leaf "InternetGatewayDevice.Firewall.Config" 0 xsd:string

	# Layer3Forwarding
	[ "$do_routes" = "1" ] && dm_routes_preload
	t_obj "InternetGatewayDevice.Layer3Forwarding"
	dm_cache_get "$DM_CACHE/routes_count"; n="${DM_CACHE_VAL:-0}"
	t_leaf "InternetGatewayDevice.Layer3Forwarding.ForwardingNumberOfEntries" 0 xsd:unsignedInt
	t_obj "InternetGatewayDevice.Layer3Forwarding.Forwarding"
	i=1
	while [ "$i" -le "$n" ]; do
		p="InternetGatewayDevice.Layer3Forwarding.Forwarding.$i"
		t_obj "$p"
		t_leaf "$p.Enable" 0 xsd:boolean
		t_leaf "$p.Status" 0 xsd:string
		t_leaf "$p.DestIPAddress" 0 xsd:string
		t_leaf "$p.DestSubnetMask" 0 xsd:string
		t_leaf "$p.GatewayIPAddress" 0 xsd:string
		t_leaf "$p.Interface" 0 xsd:string
		t_leaf "$p.Metric" 0 xsd:unsignedInt
		i=$((i + 1))
	done

	# LANDevice
	t_leaf "InternetGatewayDevice.LANDeviceNumberOfEntries" 0 xsd:unsignedInt
	t_obj "InternetGatewayDevice.LANDevice"
	t_obj "InternetGatewayDevice.LANDevice.1"
	t_obj "InternetGatewayDevice.LANDevice.1.LANHostConfigManagement"
	p="InternetGatewayDevice.LANDevice.1.LANHostConfigManagement"
	t_leaf "$p.DHCPServerEnable" 1 xsd:boolean
	t_leaf "$p.MinAddress" 1 xsd:string
	t_leaf "$p.MaxAddress" 1 xsd:string
	t_leaf "$p.SubnetMask" 0 xsd:string
	t_leaf "$p.IPRouters" 0 xsd:string
	t_leaf "$p.DomainName" 0 xsd:string
	t_leaf "$p.DNSServers" 0 xsd:string
	t_leaf "$p.DHCPLeaseTime" 1 xsd:unsignedInt
	t_leaf "$p.MACAddress" 0 xsd:string

	# LAN Ethernet
	[ "$do_eth" = "1" ] && dm_eth_preload
	p="InternetGatewayDevice.LANDevice.1"
	dm_cache_get "$DM_CACHE/eth_count"; n="${DM_CACHE_VAL:-0}"
	t_leaf "$p.LANEthernetInterfaceConfigNumberOfEntries" 0 xsd:unsignedInt
	t_obj "$p.LANEthernetInterfaceConfig"
	i=1
	while [ "$i" -le "$n" ]; do
		local q="$p.LANEthernetInterfaceConfig.$i"
		t_obj "$q"
		t_leaf "$q.Enable" 0 xsd:boolean
		t_leaf "$q.Status" 0 xsd:string
		t_leaf "$q.MACAddress" 0 xsd:string
		t_leaf "$q.MaxBitRate" 0 xsd:unsignedInt
		t_obj "$q.Stats"
		t_stat_leaves "$q.Stats"
		i=$((i + 1))
	done

	# WLANConfiguration
	[ "$do_wifi" = "1" ] && dm_wifi_preload
	dm_cache_get "$DM_CACHE/wifi_iface_count"; n="${DM_CACHE_VAL:-0}"
	t_leaf "$p.WLANConfigurationNumberOfEntries" 0 xsd:unsignedInt
	t_obj "$p.WLANConfiguration"
	i=1
	while [ "$i" -le "$n" ]; do
		local w="$p.WLANConfiguration.$i"
		t_obj "$w"
		t_leaf "$w.Enable" 1 xsd:boolean
		t_leaf "$w.Status" 0 xsd:string
		t_leaf "$w.SSID" 1 xsd:string
		t_leaf "$w.BSSID" 0 xsd:string
		t_leaf "$w.MACAddress" 0 xsd:string
		t_leaf "$w.Channel" 1 xsd:unsignedInt
		t_leaf "$w.AutoChannelEnable" 1 xsd:boolean
		t_leaf "$w.RadioEnabled" 1 xsd:boolean
		t_leaf "$w.SSIDAdvertisementEnabled" 1 xsd:boolean
		t_leaf "$w.BeaconType" 1 xsd:string
		t_leaf "$w.BasicEncryptionModes" 0 xsd:string
		t_leaf "$w.BasicAuthenticationMode" 0 xsd:string
		t_leaf "$w.WPAEncryptionModes" 0 xsd:string
		t_leaf "$w.WPAAuthenticationMode" 0 xsd:string
		t_leaf "$w.IEEE11iEncryptionModes" 0 xsd:string
		t_leaf "$w.IEEE11iAuthenticationMode" 0 xsd:string
		t_leaf "$w.PreSharedKeyNumberOfEntries" 0 xsd:unsignedInt
		t_obj "$w.PreSharedKey"
		t_obj "$w.PreSharedKey.1"
		t_leaf "$w.PreSharedKey.1.KeyPassphrase" 1 xsd:string
		t_leaf "$w.PreSharedKey.1.PreSharedKey" 1 xsd:string
		t_leaf "$w.AssociatedDeviceNumberOfEntries" 0 xsd:unsignedInt
		t_leaf "$w.TotalAssociations" 0 xsd:unsignedInt
		t_obj "$w.AssociatedDevice"
		if [ "$do_assoc" = "1" ] && [ "${DM_SKIP_ASSOC:-0}" != "1" ]; then
			dm_wifi_assoc_preload "$i"
		fi
		local an=0 line
		if [ -f "$DM_CACHE/wifi_assoc_$i" ]; then
			while IFS= read -r line; do [ -n "$line" ] && an=$((an + 1)); done < "$DM_CACHE/wifi_assoc_$i"
		fi
		local j=1
		while [ "$j" -le "$an" ]; do
			t_obj "$w.AssociatedDevice.$j"
			t_leaf "$w.AssociatedDevice.$j.MACAddress" 0 xsd:string
			t_leaf "$w.AssociatedDevice.$j.SignalStrength" 0 xsd:int
			t_leaf "$w.AssociatedDevice.$j.LastDataDownlinkRate" 0 xsd:unsignedInt
			t_leaf "$w.AssociatedDevice.$j.LastDataUplinkRate" 0 xsd:unsignedInt
			t_leaf "$w.AssociatedDevice.$j.Active" 0 xsd:boolean
			j=$((j + 1))
		done
		i=$((i + 1))
	done

	# Hosts
	[ "$do_hosts" = "1" ] && dm_hosts_preload
	t_obj "$p.Hosts"
	dm_cache_get "$DM_CACHE/hosts_count"; n="${DM_CACHE_VAL:-0}"
	t_leaf "$p.Hosts.HostNumberOfEntries" 0 xsd:unsignedInt
	t_obj "$p.Hosts.Host"
	i=1
	while [ "$i" -le "$n" ]; do
		local h="$p.Hosts.Host.$i"
		t_obj "$h"
		t_leaf "$h.HostName" 0 xsd:string
		t_leaf "$h.IPAddress" 0 xsd:string
		t_leaf "$h.MACAddress" 0 xsd:string
		t_leaf "$h.Active" 0 xsd:boolean
		t_leaf "$h.InterfaceType" 0 xsd:string
		t_leaf "$h.LeaseTimeRemaining" 0 xsd:int
		i=$((i + 1))
	done

	# WANDevice
	t_leaf "InternetGatewayDevice.WANDeviceNumberOfEntries" 0 xsd:unsignedInt
	t_obj "InternetGatewayDevice.WANDevice"
	t_obj "InternetGatewayDevice.WANDevice.1"
	t_leaf "InternetGatewayDevice.WANDevice.1.WANConnectionDeviceNumberOfEntries" 0 xsd:unsignedInt
	t_obj "InternetGatewayDevice.WANDevice.1.WANConnectionDevice"
	t_obj "InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1"
	local base="InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1"
	[ "$do_wan" = "1" ] && dm_wan_proto
	t_obj "$base.WANIPConnection"
	t_obj "$base.WANPPPConnection"
	t_leaf "$base.WANIPConnectionNumberOfEntries" 0 xsd:unsignedInt
	t_leaf "$base.WANPPPConnectionNumberOfEntries" 0 xsd:unsignedInt
	case "$DM_WAN_PROTO" in
		ppp*|pppoe)
			p="$base.WANPPPConnection.1"
			t_obj "$p"
			t_leaf "$p.Enable" 0 xsd:boolean
			t_leaf "$p.ConnectionStatus" 0 xsd:string
			t_leaf "$p.ExternalIPAddress" 0 xsd:string
			t_leaf "$p.SubnetMask" 0 xsd:string
			t_leaf "$p.DefaultGateway" 0 xsd:string
			t_leaf "$p.DNSServers" 0 xsd:string
			t_leaf "$p.MACAddress" 0 xsd:string
			t_leaf "$p.Name" 0 xsd:string
			t_leaf "$p.Uptime" 0 xsd:unsignedInt
			t_leaf "$p.Username" 1 xsd:string
			t_leaf "$p.Password" 1 xsd:string
			t_leaf "$p.ConnectionType" 0 xsd:string
			t_leaf "$p.AddressingType" 0 xsd:string
			t_igdn_portmapping_tail "$p"
			t_wan_stats "$p"
			;;
		*)
			p="$base.WANIPConnection.1"
			t_obj "$p"
			t_leaf "$p.Enable" 0 xsd:boolean
			t_leaf "$p.ConnectionStatus" 0 xsd:string
			t_leaf "$p.ExternalIPAddress" 0 xsd:string
			t_leaf "$p.SubnetMask" 0 xsd:string
			t_leaf "$p.DefaultGateway" 0 xsd:string
			t_leaf "$p.DNSServers" 0 xsd:string
			t_leaf "$p.MACAddress" 0 xsd:string
			t_leaf "$p.Name" 0 xsd:string
			t_leaf "$p.Uptime" 0 xsd:unsignedInt
			t_leaf "$p.ConnectionType" 0 xsd:string
			t_leaf "$p.AddressingType" 0 xsd:string
			t_igdn_portmapping_tail "$p"
			t_wan_stats "$p"
			;;
	esac
}

# --- Tree build and queries -------------------------------------------------

dm_tree_build() { # 181|098
	local f tmp sc sf scope
	# Keep scoped trees out of the full-tree cache so a later query in the
	# same session never sees a tree built with different skips.
	if [ -n "${DM_QUERY_PREFIX:-}" ]; then
		f="$DM_CACHE/tree$1.scoped"
		sf="$f.scope"
		scope="${DM_QUERY_PREFIX}|${DM_QUERY_NL:-0}"
		sc=""
		[ -f "$sf" ] && IFS= read -r sc < "$sf" 2>/dev/null
		[ -f "$f" ] && [ "$sc" = "$scope" ] && return 0
	else
		f="$DM_CACHE/tree$1"
		[ -f "$f" ] && return 0
	fi
	tmp="$f.tmp.$$"
	# nextLevel=1 only needs instance counts, not per-interface iw queries.
	DM_SKIP_IW=0
	DM_SKIP_ASSOC=0
	if [ -n "${DM_QUERY_PREFIX:-}" ] && [ "${DM_QUERY_NL:-0}" = "1" ]; then
		DM_SKIP_IW=1
		DM_SKIP_ASSOC=1
		case "$DM_QUERY_PREFIX" in
			*AssociatedDevice*) DM_SKIP_IW=0; DM_SKIP_ASSOC=0 ;;
		esac
	fi
	if [ "$1" = "181" ]; then
		dm_emit_181 > "$tmp"
	else
		dm_emit_098 > "$tmp"
	fi
	mv "$tmp" "$f"
	[ -n "${DM_QUERY_PREFIX:-}" ] && printf '%s\n' "$scope" > "$sf"
}

dm_tree_invalidate() {
	rm -f "$DM_CACHE/tree181" "$DM_CACHE/tree098" \
		"$DM_CACHE/tree181.scoped" "$DM_CACHE/tree181.scoped.scope" \
		"$DM_CACHE/tree098.scoped" "$DM_CACHE/tree098.scoped.scope" 2>/dev/null
}

# Check whether exact path exists in a tree; sets DM_TREE_LINE, returns 0.
dm_tree_exact() { # root path
	local root="$1" path="$2" f line
	dm_tree_build "$root"
	if [ -n "${DM_QUERY_PREFIX:-}" ]; then
		f="$DM_CACHE/tree$root.scoped"
	else
		f="$DM_CACHE/tree$root"
	fi
	DM_TREE_LINE=""
	[ -f "$f" ] || return 1
	while IFS= read -r line; do
		case "$line" in
			"$path|"*) DM_TREE_LINE="$line"; return 0 ;;
		esac
	done < "$f"
	return 1
}

# List names under prefix: echoes "<path>|<writable>" lines.
dm_tree_list() { # root prefix next_level(1|0)
	local root="$1" prefix="$2" nl="$3" f
	dm_tree_build "$root"
	if [ -n "${DM_QUERY_PREFIX:-}" ]; then
		f="$DM_CACHE/tree$root.scoped"
	else
		f="$DM_CACHE/tree$root"
	fi
	awk -v p="$prefix" -v nl="$nl" '
		BEGIN { plen = length(p) }
		{
			n = split($0, a, "|")
			path = a[1]; wr = a[2]; ty = a[3]
			isobj = (ty == "-")
			if (p == "") {
				if (nl == "1") {
					if (isobj && length(path) > 1 && substr(path, length(path), 1) == "." && index(substr(path, 1, length(path) - 1), ".") == 0)
						print path "|" wr
				} else {
					if (!isobj) print path "|" wr
				}
				next
			}
			if (length(path) <= plen || substr(path, 1, plen) != p) next
			rem = substr(path, plen + 1)
			if (nl == "1") {
				if (isobj) {
					base = substr(rem, 1, length(rem) - 1)
					if (index(base, ".") == 0) print path "|" wr
				} else {
					if (index(rem, ".") == 0) print path "|" wr
				}
			} else {
				if (!isobj) print path "|" wr
			}
		}
	' "$f"
}
