#!/bin/sh
# TR-098 -> canonical path translation and canonical value getters.
# dm_get_canon sets DM_VAL and DM_TYPE; returns 0 if found, 1 if unknown.

dm_098_to_canon() {
	local path="$1" rest rem
	case "$path" in
		InternetGatewayDevice.DeviceInfo.*)
			DM_CANON="Device.DeviceInfo.${path#InternetGatewayDevice.DeviceInfo.}" ;;
		InternetGatewayDevice.ManagementServer.*)
			DM_CANON="Device.ManagementServer.${path#InternetGatewayDevice.ManagementServer.}" ;;
		InternetGatewayDevice.Time.*)
			DM_CANON="Device.Time.${path#InternetGatewayDevice.Time.}" ;;
		InternetGatewayDevice.UserInterface.*)
			DM_CANON="Device.UserInterface.${path#InternetGatewayDevice.UserInterface.}" ;;
		InternetGatewayDevice.IPPingDiagnostics.*)
			DM_CANON="Device.IPPingDiagnostics.${path#InternetGatewayDevice.IPPingDiagnostics.}" ;;
		InternetGatewayDevice.TraceRouteDiagnostics.*)
			DM_CANON="Device.TraceRouteDiagnostics.${path#InternetGatewayDevice.TraceRouteDiagnostics.}" ;;
		InternetGatewayDevice.DownloadDiagnostics.*)
			DM_CANON="Device.DownloadDiagnostics.${path#InternetGatewayDevice.DownloadDiagnostics.}" ;;
		InternetGatewayDevice.UploadDiagnostics.*)
			DM_CANON="Device.UploadDiagnostics.${path#InternetGatewayDevice.UploadDiagnostics.}" ;;
		InternetGatewayDevice.NSLookupDiagnostics.*)
			DM_CANON="Device.NSLookupDiagnostics.${path#InternetGatewayDevice.NSLookupDiagnostics.}" ;;
		InternetGatewayDevice.Firewall.*)
			DM_CANON="Device.Firewall.${path#InternetGatewayDevice.Firewall.}" ;;
		InternetGatewayDevice.Layer3Forwarding.Forwarding.*)
			DM_CANON="Device.Routing.Router.1.IPv4Forwarding.${path#InternetGatewayDevice.Layer3Forwarding.Forwarding.}" ;;
		InternetGatewayDevice.Layer3Forwarding.ForwardingNumberOfEntries)
			DM_CANON="Device.Routing.Router.1.IPv4ForwardingNumberOfEntries" ;;
		InternetGatewayDevice.LANDevice.1.LANHostConfigManagement.*)
			rem="${path#InternetGatewayDevice.LANDevice.1.LANHostConfigManagement.}"
			if [ "$rem" = "MACAddress" ]; then
				DM_CANON="Device._lan_mac"
				return 0
			fi
			dm_uci_preload dhcp
			dm_lanpool_index
			case "$rem" in
				DHCPServerEnable) rem="Enable" ;;
				DHCPLeaseTime) rem="LeaseTime" ;;
				MinAddress|MaxAddress|SubnetMask|IPRouters|DomainName|DNSServers) ;;
				*) return 1 ;;
			esac
			DM_CANON="Device.DHCPv4.Server.Pool.${DM_LANPOOL_IDX}.${rem}" ;;
		InternetGatewayDevice.LANDevice.1.LANEthernetInterfaceConfig.*)
			DM_CANON="Device.Ethernet.Interface.${path#InternetGatewayDevice.LANDevice.1.LANEthernetInterfaceConfig.}" ;;
		InternetGatewayDevice.LANDevice.1.LANEthernetInterfaceConfigNumberOfEntries)
			DM_CANON="Device.Ethernet.InterfaceNumberOfEntries" ;;
		InternetGatewayDevice.LANDevice.1.WLANConfigurationNumberOfEntries)
			DM_CANON="Device._098.WLANConfigurationNumberOfEntries" ;;
		InternetGatewayDevice.LANDevice.1.WLANConfiguration.*)
			DM_CANON="Device._wlan.${path#InternetGatewayDevice.LANDevice.1.WLANConfiguration.}" ;;
		InternetGatewayDevice.LANDevice.1.Hosts.*)
			DM_CANON="Device.Hosts.${path#InternetGatewayDevice.LANDevice.1.Hosts.}" ;;
		InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANIPConnection.1.PortMapping.*)
			DM_CANON="Device.NAT.PortMapping.${path#InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANIPConnection.1.PortMapping.}" ;;
		InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANPPPConnection.1.PortMapping.*)
			DM_CANON="Device.NAT.PortMapping.${path#InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANPPPConnection.1.PortMapping.}" ;;
		InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANIPConnection.1.*)
			DM_CANON="Device._wan_ip.${path#InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANIPConnection.1.}" ;;
		InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANPPPConnection.1.*)
			DM_CANON="Device._wan_ppp.${path#InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANPPPConnection.1.}" ;;
		InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANIPConnectionNumberOfEntries)
			DM_CANON="Device._098.WANIPConnectionNumberOfEntries" ;;
		InternetGatewayDevice.WANDevice.1.WANConnectionDevice.1.WANPPPConnectionNumberOfEntries)
			DM_CANON="Device._098.WANPPPConnectionNumberOfEntries" ;;
		InternetGatewayDevice.WANDevice.1.WANConnectionDeviceNumberOfEntries)
			DM_CANON="Device._098.WANConnectionDeviceNumberOfEntries" ;;
		InternetGatewayDevice.WANDeviceNumberOfEntries)
			DM_CANON="Device._098.WANDeviceNumberOfEntries" ;;
		InternetGatewayDevice.LANDeviceNumberOfEntries)
			DM_CANON="Device._098.LANDeviceNumberOfEntries" ;;
		InternetGatewayDevice.RootDataModelVersion)
			DM_CANON="Device._098.RootDataModelVersion" ;;
		*)
			return 1 ;;
	esac
	return 0
}

# ---------------------------------------------------------------------------
# Shared helpers
# ---------------------------------------------------------------------------

dm_get_deviceinfo() {
	local fld="$1" v="" model=""
	dm_uci_preload tr069
	case "$fld" in
		Manufacturer) dm_cfg_var tr069 device manufacturer; DM_VAL="${DM_CFG:-OpenWrt}"; DM_TYPE="xsd:string" ;;
		ManufacturerOUI) dm_cfg_var tr069 device oui; DM_VAL="${DM_CFG:-FFFFFF}"; DM_TYPE="xsd:string" ;;
		ProductClass) dm_cfg_var tr069 device product_class; DM_VAL="${DM_CFG:-OpenWrt}"; DM_TYPE="xsd:string" ;;
		SerialNumber) dm_cfg_var tr069 device serial_number; DM_VAL="$DM_CFG"; DM_TYPE="xsd:string" ;;
		HardwareVersion) dm_cfg_var tr069 device hardware_version; DM_VAL="$DM_CFG"; DM_TYPE="xsd:string" ;;
		SoftwareVersion) dm_cfg_var tr069 device software_version; DM_VAL="$DM_CFG"; DM_TYPE="xsd:string" ;;
		ModelName)
			model=""
			[ -r "$TR069_MODEL_FILE" ] && dm_read_first_line "$TR069_MODEL_FILE" && model="$DM_FILE"
			if [ -z "$model" ]; then dm_cfg_var tr069 device product_class; model="${DM_CFG:-OpenWrt}"; fi
			DM_VAL="$model"; DM_TYPE="xsd:string" ;;
		Description)
			model=""
			[ -r "$TR069_MODEL_FILE" ] && dm_read_first_line "$TR069_MODEL_FILE" && model="$DM_FILE"
			[ -n "$model" ] || { dm_cfg_var tr069 device product_class; model="${DM_CFG:-OpenWrt}"; }
			DM_VAL="$model (OpenWrt $TR069_VERSION)"; DM_TYPE="xsd:string" ;;
		ProvisioningCode) dm_cfg_var tr069 local provisioning_code; DM_VAL="$DM_CFG"; DM_TYPE="xsd:string" ;;
		UpTime) dm_uptime_seconds; DM_VAL="$DM_UPTIME"; DM_TYPE="xsd:unsignedInt" ;;
		MemoryStatus.Total) dm_meminfo_bytes; DM_VAL="$DM_MEM_TOTAL"; DM_TYPE="xsd:unsignedInt" ;;
		MemoryStatus.Free) dm_meminfo_bytes; DM_VAL="$DM_MEM_FREE"; DM_TYPE="xsd:unsignedInt" ;;
		*) return 1 ;;
	esac
	return 0
}

dm_get_management() {
	local fld="$1" v
	dm_uci_preload tr069
	case "$fld" in
		URL) dm_cfg_var tr069 acs url; DM_VAL="$DM_CFG"; DM_TYPE="xsd:string" ;;
		Username) dm_cfg_var tr069 acs username; DM_VAL="$DM_CFG"; DM_TYPE="xsd:string" ;;
		Password) dm_cfg_var tr069 acs password; DM_VAL="$DM_CFG"; DM_TYPE="xsd:string" ;;
		PeriodicInformEnable)
			dm_cfg_var tr069 acs periodic_enable; dm_bool_to_int "${DM_CFG:-0}"
			DM_VAL="$DM_BOOL"; DM_TYPE="xsd:boolean" ;;
		PeriodicInformInterval)
			dm_cfg_var tr069 acs periodic_interval; DM_VAL="${DM_CFG:-300}"; DM_TYPE="xsd:unsignedInt" ;;
		PeriodicInformTime)
			dm_cfg_var tr069 acs periodic_time; DM_VAL="$DM_CFG"; DM_TYPE="xsd:dateTime" ;;
		ParameterKey) dm_cfg_var tr069 acs parameter_key; DM_VAL="$DM_CFG"; DM_TYPE="xsd:string" ;;
		ConnectionRequestURL) dm_cr_url; DM_VAL="$DM_CR_URL"; DM_TYPE="xsd:string" ;;
		ConnectionRequestUsername) dm_cfg_var tr069 local username; DM_VAL="$DM_CFG"; DM_TYPE="xsd:string" ;;
		ConnectionRequestPassword) dm_cfg_var tr069 local password; DM_VAL="$DM_CFG"; DM_TYPE="xsd:string" ;;
		UpgradesManaged)
			dm_cfg_var tr069 local allow_firmware_upgrade; dm_bool_to_int "${DM_CFG:-0}"
			DM_VAL="$DM_BOOL"; DM_TYPE="xsd:boolean" ;;
		KickURL) dm_cr_url; DM_VAL="$DM_CR_URL"; DM_TYPE="xsd:string" ;;
		*) return 1 ;;
	esac
	return 0
}

dm_time_offset_from() {
	local raw="$1" sign hm
	if [ -z "$raw" ]; then DM_TZ_OFF="+00:00"; return 0; fi
	sign=${raw%"${raw#?}"}
	hm=${raw#?}
	DM_TZ_OFF="${sign}${hm%??}:${hm#??}"
}

dm_time_offset() {
	dm_time_offset_from "$(date +%z 2>/dev/null)"
}

dm_get_time() {
	local fld="$1" raw
	dm_system_sections
	case "$fld" in
		Enable)
			if [ -n "$DM_NTP_SEC" ]; then dm_cfg_var system "$DM_NTP_SEC" enabled; dm_bool_to_int "${DM_CFG:-1}"; else DM_BOOL=0; fi
			DM_VAL="$DM_BOOL"; DM_TYPE="xsd:boolean" ;;
		Status)
			if [ -n "$DM_NTP_SEC" ]; then dm_cfg_var system "$DM_NTP_SEC" enabled; dm_bool_to_int "${DM_CFG:-1}"; else DM_BOOL=0; fi
			if [ "$DM_BOOL" != "1" ]; then
				DM_VAL="Disabled"
			else
				raw=$(date +%Y 2>/dev/null)
				case "$raw" in ''|*[!0-9]*) DM_VAL="Failed" ;; *)
					if [ "$raw" -ge 2020 ]; then DM_VAL="Synchronized"; else DM_VAL="Failed"; fi ;;
				esac
			fi
			DM_TYPE="xsd:string" ;;
		CurrentLocalTime)
			raw=$(date +%Y-%m-%dT%H:%M:%S%z 2>/dev/null)
			if [ -n "$raw" ]; then
				local b o
				b=${raw%?????}
				o=${raw#"$b"}
				dm_time_offset_from "$o"
				DM_VAL="$b$DM_TZ_OFF"
			else
				DM_VAL="1970-01-01T00:00:00Z"
			fi
			DM_TYPE="xsd:dateTime" ;;
		CurrentUTCTime)
			raw=$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)
			[ -n "$raw" ] || raw="1970-01-01T00:00:00Z"
			DM_VAL="$raw"; DM_TYPE="xsd:dateTime" ;;
		LocalTimeZone)
			dm_time_offset; DM_VAL="$DM_TZ_OFF"; DM_TYPE="xsd:string" ;;
		LocalTimeZoneName)
			DM_CFG=""
			[ -n "$DM_SYS_SEC" ] && dm_cfg_var system "$DM_SYS_SEC" zonename
			if [ -z "$DM_CFG" ] && [ -n "$DM_SYS_SEC" ]; then dm_cfg_var system "$DM_SYS_SEC" timezone; fi
			DM_VAL="${DM_CFG:-UTC}"; DM_TYPE="xsd:string" ;;
		DaylightSavingUsed) DM_VAL="0"; DM_TYPE="xsd:boolean" ;;
		TimeSource) DM_VAL="Network"; DM_TYPE="xsd:string" ;;
		*) return 1 ;;
	esac
	return 0
}

dm_get_userinterface() {
	case "$1" in
		PasswordRequired) DM_VAL="1"; DM_TYPE="xsd:boolean" ;;
		PasswordUserSelectable) DM_VAL="0"; DM_TYPE="xsd:boolean" ;;
		UpgradeAvailable) DM_VAL="0"; DM_TYPE="xsd:boolean" ;;
		AvailableLanguages) DM_VAL="en,id"; DM_TYPE="xsd:string" ;;
		*) return 1 ;;
	esac
	return 0
}

# Map a sysfs statistic name to DM_VAL and DM_TYPE
dm_get_devstat() {
	local dev="$1" fld="$2" sfile="" stype="xsd:unsignedLong"
	case "$fld" in
		BytesSent) sfile="tx_bytes" ;;
		BytesReceived) sfile="rx_bytes" ;;
		PacketsSent) sfile="tx_packets" ;;
		PacketsReceived) sfile="rx_packets" ;;
		ErrorsSent) sfile="tx_errors"; stype="xsd:unsignedInt" ;;
		ErrorsReceived) sfile="rx_errors"; stype="xsd:unsignedInt" ;;
		UnicastPacketsSent) sfile="tx_packets" ;;
		UnicastPacketsReceived) sfile="rx_packets" ;;
		DiscardPacketsSent) sfile="tx_dropped"; stype="xsd:unsignedInt" ;;
		DiscardPacketsReceived) sfile="rx_dropped"; stype="xsd:unsignedInt" ;;
		MulticastPacketsSent) sfile="tx_packets" ;;
		MulticastPacketsReceived) sfile="multicast" ;;
		BroadcastPacketsSent) sfile="tx_packets" ;;
		BroadcastPacketsReceived) sfile="rx_broadcast" ;;
		*) return 1 ;;
	esac
	if [ -n "$dev" ]; then
		dm_dev_stat "$dev" "$sfile"
	else
		DM_V="0"
	fi
	DM_VAL="$DM_V"; DM_TYPE="$stype"
	return 0
}

# ---------------------------------------------------------------------------
# Wi-Fi helpers
# ---------------------------------------------------------------------------

dm_wifi_mode_from_enc() {
	local enc="$1"
	case "$enc" in
		none|open|"") DM_MODE="None" ;;
		wep*|shared|psk1-wep) DM_MODE="WEP-128" ;;
		psk) DM_MODE="WPA-Personal" ;;
		psk2) DM_MODE="WPA2-Personal" ;;
		psk-mixed|psk+psk2|psk2+psk|wpa-mixed) DM_MODE="WPA-WPA2-Personal" ;;
		sae) DM_MODE="WPA3-Personal" ;;
		sae-mixed|psk2+sae|sae+psk2|wpa3-mixed) DM_MODE="WPA2-WPA3-Personal" ;;
		owe) DM_MODE="OWE" ;;
		psk3|wpa3) DM_MODE="WPA3-Personal" ;;
		*) DM_MODE="WPA2-Personal" ;;
	esac
}

dm_wifi_enc_from_mode() {
	case "$1" in
		None|none|open) DM_ENC="none" ;;
		WEP-64|WEP-128|WEP) DM_ENC="wep-open" ;;
		WPA-Personal) DM_ENC="psk" ;;
		WPA2-Personal) DM_ENC="psk2" ;;
		WPA-WPA2-Personal|WPA2-WPA-Personal|WPA-WPA2) DM_ENC="psk-mixed" ;;
		WPA3-Personal) DM_ENC="sae" ;;
		WPA2-WPA3-Personal|WPA3-WPA2-Personal) DM_ENC="sae-mixed" ;;
		OWE) DM_ENC="owe" ;;
		*) return 1 ;;
	esac
	return 0
}

dm_wifi_bandwidth_from_htmode() {
	local hm="$1"
	case "$hm" in
		*320*) DM_BW="320MHz" ;;
		*160*) DM_BW="160MHz" ;;
		*80*) DM_BW="80MHz" ;;
		*40*) DM_BW="40MHz" ;;
		*20*) DM_BW="20MHz" ;;
		*) DM_BW="20MHz" ;;
	esac
}

dm_wifi_beacon_from_enc() {
	local enc="$1"
	case "$enc" in
		none|wep*|owe) DM_BEACON="Basic" ;;
		psk) DM_BEACON="WPA" ;;
		psk2|sae) DM_BEACON="11i" ;;
		psk-mixed) DM_BEACON="11iandWPA" ;;
		sae-mixed) DM_BEACON="11i" ;;
		*) DM_BEACON="11i" ;;
	esac
}

dm_wifi_enc_from_beacon() {
	case "$1" in
		Basic|basic) DM_ENC="none" ;;
		WPA|wpa) DM_ENC="psk" ;;
		11i|11I|WPA2|wpa2) DM_ENC="psk2" ;;
		11iandWPA|11IandWPA|mixed|Mixed) DM_ENC="psk-mixed" ;;
		*) return 1 ;;
	esac
	return 0
}

# Current channel for radio (config channel, fallback iw channel via its ifaces)
dm_wifi_rad_channel() {
	local ri="$1" ch="" i=1 n=0 ifname="" iw_if iw_phy iw_type iw_addr iw_ssid iw_chan iw_width
	dm_wifi_rad_field "$ri" channel; ch="$DM_V"
	case "$ch" in
		''|auto|AUTO)
			dm_cache_get "$DM_CACHE/wifi_iface_count"; n="${DM_CACHE_VAL:-0}"
			while [ "$i" -le "$n" ]; do
				dm_wifi_iface_field "$i" radio_idx
				if [ "$DM_V" = "$ri" ]; then
					dm_wifi_iface_field "$i" ifname; ifname="$DM_V"
					[ -n "$ifname" ] || { i=$((i + 1)); continue; }
					if [ -f "$DM_CACHE/iw_ifaces" ]; then
						while IFS='|' read -r iw_if iw_phy iw_type iw_addr iw_ssid iw_chan iw_width; do
							if [ "$iw_if" = "$ifname" ] && [ -n "$iw_chan" ]; then
								ch="$iw_chan"; break
							fi
						done < "$DM_CACHE/iw_ifaces"
					fi
					[ -n "$ch" ] && break
				fi
				i=$((i + 1))
			done
			;;
	esac
	case "$ch" in ''|*[!0-9]*) ch=0 ;; esac
	DM_CH="$ch"
}

# ---------------------------------------------------------------------------
# DHCP pool helpers
# ---------------------------------------------------------------------------

dm_lease_seconds() {
	local l="$1" n
	case "$l" in
		''|*[!0-9dhms]*) DM_LEASE=43200 ; return 0 ;;
	esac
	if [ "$l" = "infinite" ]; then DM_LEASE=4294967295; return 0; fi
	local val unit
	val=${l%[dhms]}
	unit=${l#"$val"}
	case "$val" in ''|*[!0-9]*) DM_LEASE=43200; return 0 ;; esac
	case "$unit" in
		d) DM_LEASE=$((val * 86400)) ;;
		h) DM_LEASE=$((val * 3600)) ;;
		m) DM_LEASE=$((val * 60)) ;;
		*) DM_LEASE="$val" ;;
	esac
}

dm_pool_info() { # pool idx -> sets DM_POOL_IPADDR, DM_POOL_PLEN, DM_POOL_NETINT
	local pi="$1" iface idx=0 addr="" plen=""
	dm_pool_sec "$pi" || return 1
	iface="$DM_POOL_IFACE"
	dm_net_preload
	dm_net_find "$iface"
	idx="$DM_NET_IDX"
	if [ -n "$idx" ]; then
		dm_net_field "$idx" addr; addr="$DM_V"
		dm_net_field "$idx" plen; plen="$DM_V"
	fi
	DM_POOL_NET_IDX="$idx"
	DM_POOL_IPADDR="$addr"
	DM_POOL_PLEN="$plen"
	return 0
}

dm_pool_bounds() { # pool idx -> DM_MIN_ADDR, DM_MAX_ADDR, DM_POOL_NETBASE
	local pi="$1" sec start limit base
	dm_pool_sec "$pi" || return 1
	sec="$DM_POOL_SEC"
	dm_pool_info "$pi"
	dm_cfg_var dhcp "$sec" start; start="${DM_CFG:-100}"
	dm_cfg_var dhcp "$sec" limit; limit="${DM_CFG:-150}"
	case "$start" in ''|*[!0-9]*) start=100 ;; esac
	case "$limit" in ''|*[!0-9]*) limit=150 ;; esac
	if [ -z "$DM_POOL_IPADDR" ] || [ -z "$DM_POOL_PLEN" ]; then
		DM_MIN_ADDR=""; DM_MAX_ADDR=""; DM_POOL_NETBASE=""
		return 0
	fi
	if ! dm_ip2int "$DM_POOL_IPADDR"; then
		DM_MIN_ADDR=""; DM_MAX_ADDR=""; return 0
	fi
	local ipint=$IP_INT plen="$DM_POOL_PLEN" mask netbase
	dm_prefix2mask "$plen" || { DM_MIN_ADDR=""; DM_MAX_ADDR=""; return 0; }
	dm_ip2int "$MASK_STR" || return 1
	mask=$IP_INT
	netbase=$(( ipint & mask ))
	DM_POOL_NETBASE="$netbase"
	dm_int2ip $(( netbase + start )); DM_MIN_ADDR="$IP_STR"
	dm_int2ip $(( netbase + start + limit - 1 )); DM_MAX_ADDR="$IP_STR"
	return 0
}

dm_pool_dns() { # pool sec -> DM_POOL_DNS
	local sec="$1" f="$DM_CACHE/uci_dhcp/opt_${1}_dhcp_option" line val=""
	DM_POOL_DNS=""
	[ -f "$f" ] || return 0
	while IFS= read -r line; do
		case "$line" in
			6,*) val="${line#6,}" ;;
		esac
	done < "$f"
	DM_POOL_DNS="$val"
}

dm_pool_domain() { # pool sec -> DM_POOL_DOMAIN
	local sec="$1" f="$DM_CACHE/uci_dhcp/opt_${1}_dhcp_option" line val=""
	[ -f "$f" ] && while IFS= read -r line; do
		case "$line" in 15,*) val="${line#15,}" ;; esac
	done < "$f"
	if [ -z "$val" ]; then
		dm_cfg_var dhcp dnsmasq domain; val="${DM_CFG:-lan}"
	fi
	DM_POOL_DOMAIN="$val"
}

dm_get_pool_field() { # pool idx field
	local pi="$1" fld="$2" sec
	dm_pool_sec "$pi" || return 1
	sec="$DM_POOL_SEC"
	case "$fld" in
		Enable)
			dm_cfg_var dhcp "$sec" ignore; dm_bool_to_int "${DM_CFG:-0}"
			if [ "$DM_BOOL" = "1" ]; then DM_VAL="0"; else DM_VAL="1"; fi
			DM_TYPE="xsd:boolean" ;;
		Status)
			dm_cfg_var dhcp "$sec" ignore; dm_bool_to_int "${DM_CFG:-0}"
			if [ "$DM_BOOL" = "1" ]; then DM_VAL="Disabled"; else DM_VAL="Enabled"; fi
			DM_TYPE="xsd:string" ;;
		Interface)
			if dm_pool_info "$pi" && [ -n "$DM_POOL_NET_IDX" ]; then
				DM_VAL="Device.IP.Interface.${DM_POOL_NET_IDX}."
			else
				DM_VAL=""
			fi
			DM_TYPE="xsd:string" ;;
		LeaseTime)
			dm_cfg_var dhcp "$sec" leasetime; dm_lease_seconds "${DM_CFG:-12h}"
			DM_VAL="$DM_LEASE"; DM_TYPE="xsd:unsignedInt" ;;
		MinAddress)
			dm_pool_bounds "$pi"; DM_VAL="$DM_MIN_ADDR"; DM_TYPE="xsd:string" ;;
		MaxAddress)
			dm_pool_bounds "$pi"; DM_VAL="$DM_MAX_ADDR"; DM_TYPE="xsd:string" ;;
		SubnetMask)
			dm_pool_info "$pi"
			if [ -n "$DM_POOL_PLEN" ] && dm_prefix2mask "$DM_POOL_PLEN"; then
				DM_VAL="$MASK_STR"
			else
				DM_VAL=""
			fi
			DM_TYPE="xsd:string" ;;
		IPRouters)
			dm_pool_info "$pi"; DM_VAL="$DM_POOL_IPADDR"; DM_TYPE="xsd:string" ;;
		DNSServers)
			dm_pool_dns "$sec"; DM_VAL="$DM_POOL_DNS"; DM_TYPE="xsd:string" ;;
		DomainName)
			dm_pool_domain "$sec"; DM_VAL="$DM_POOL_DOMAIN"; DM_TYPE="xsd:string" ;;
		StaticAddressNumberOfEntries)
			dm_uci_preload dhcp
			dm_lanpool_index
			if [ "$pi" -eq "$DM_LANPOOL_IDX" ]; then dm_static_count; DM_VAL="$DM_STATIC_COUNT"; else DM_VAL="0"; fi
			DM_TYPE="xsd:unsignedInt" ;;
		*) return 1 ;;
	esac
	return 0
}

dm_get_static_field() { # static idx field
	local si="$1" fld="$2"
	dm_uci_preload dhcp
	dm_static_sec "$si" || return 1
	local sec="$DM_STATIC_SEC"
	case "$fld" in
		Enable) DM_VAL="1"; DM_TYPE="xsd:boolean" ;;
		MACAddress) dm_cfg_var dhcp "$sec" mac; DM_VAL="$DM_CFG"; DM_TYPE="xsd:string" ;;
		IPAddress) dm_cfg_var dhcp "$sec" ip; DM_VAL="$DM_CFG"; DM_TYPE="xsd:string" ;;
		HostName) dm_cfg_var dhcp "$sec" name; DM_VAL="$DM_CFG"; DM_TYPE="xsd:string" ;;
		*) return 1 ;;
	esac
	return 0
}

# ---------------------------------------------------------------------------
# Port mapping helpers
# ---------------------------------------------------------------------------

dm_portmap_field() { # idx field
	local ni="$1" fld="$2" sec proto enabled
	dm_uci_preload firewall
	dm_portmap_sec "$ni" || return 1
	sec="$DM_PORTMAP_SEC"
	case "$fld" in
		Enable)
			dm_cfg_var firewall "$sec" enabled; dm_bool_to_int "${DM_CFG:-1}"
			DM_VAL="$DM_BOOL"; DM_TYPE="xsd:boolean" ;;
		Status)
			dm_cfg_var firewall "$sec" enabled; dm_bool_to_int "${DM_CFG:-1}"
			if [ "$DM_BOOL" = "1" ]; then DM_VAL="Enabled"; else DM_VAL="Disabled"; fi
			DM_TYPE="xsd:string" ;;
		Description) dm_cfg_var firewall "$sec" name; DM_VAL="$DM_CFG"; DM_TYPE="xsd:string" ;;
		Protocol)
			dm_cfg_var firewall "$sec" proto; proto="$DM_CFG"
			proto=$(printf '%s' "$proto" | tr 'a-z' 'A-Z' | tr ' ' ',')
			DM_VAL="$proto"; DM_TYPE="xsd:string" ;;
		ExternalPort)
			dm_cfg_var firewall "$sec" src_dport; proto="$DM_CFG"
			proto=${proto%-*}
			[ -n "$proto" ] || proto=0
			DM_VAL="$proto"; DM_TYPE="xsd:unsignedInt" ;;
		ExternalPortEndRange)
			dm_cfg_var firewall "$sec" src_dport; proto="$DM_CFG"
			case "$proto" in *-*) proto=${proto#*-} ;; esac
			[ -n "$proto" ] || proto=0
			DM_VAL="$proto"; DM_TYPE="xsd:unsignedInt" ;;
		InternalPort)
			dm_cfg_var firewall "$sec" dest_port; proto="$DM_CFG"
			proto=${proto%-*}
			[ -n "$proto" ] || proto=0
			DM_VAL="$proto"; DM_TYPE="xsd:unsignedInt" ;;
		InternalClient) dm_cfg_var firewall "$sec" dest_ip; DM_VAL="$DM_CFG"; DM_TYPE="xsd:string" ;;
		RemoteHost) dm_cfg_var firewall "$sec" src_ip; DM_VAL="$DM_CFG"; DM_TYPE="xsd:string" ;;
		*) return 1 ;;
	esac
	return 0
}

# ---------------------------------------------------------------------------
# WAN (TR-098) helpers
# ---------------------------------------------------------------------------

dm_wan_field() { # kind(ip|ppp) field
	local kind="$1" fld="$2" idx proto dev basedev addr plen gw dns up uptime autostart mask fld2
	dm_uci_preload network
	dm_wan_resolve
	idx="$WAN_IDX"
	proto=""; addr=""; plen=""; gw=""; dns=""; up=""; uptime=""; autostart=""; basedev=""
	if [ -n "$idx" ] && [ "$idx" -gt 0 ] 2>/dev/null; then
		dm_net_field "$idx" proto; proto="$DM_V"
		dm_net_field "$idx" addr; addr="$DM_V"
		dm_net_field "$idx" plen; plen="$DM_V"
		dm_net_field "$idx" gw; gw="$DM_V"
		dm_net_field "$idx" dns; dns="$DM_V"
		dm_net_field "$idx" up; up="$DM_V"
		dm_net_field "$idx" uptime; uptime="$DM_V"
		dm_net_field "$idx" autostart; autostart="$DM_V"
		dm_net_field "$idx" device; basedev="$DM_V"
		dm_net_field "$idx" l3dev; dev="$DM_V"
		if [ -z "$dev" ]; then dev="$basedev"; fi
	fi
	case "$fld" in
		Enable) DM_VAL="${autostart:-0}"; DM_TYPE="xsd:boolean" ;;
		ConnectionStatus)
			if [ "$up" = "1" ]; then DM_VAL="Connected"; else DM_VAL="Disconnected"; fi
			DM_TYPE="xsd:string" ;;
		Uptime) DM_VAL="${uptime:-0}"; DM_TYPE="xsd:unsignedInt" ;;
		ExternalIPAddress) DM_VAL="$addr"; DM_TYPE="xsd:string" ;;
		SubnetMask)
			if [ -n "$addr" ] && [ -n "$plen" ] && dm_prefix2mask "$plen"; then DM_VAL="$MASK_STR"; else DM_VAL=""; fi
			DM_TYPE="xsd:string" ;;
		DefaultGateway) DM_VAL="$gw"; DM_TYPE="xsd:string" ;;
		DNSServers) DM_VAL="$dns"; DM_TYPE="xsd:string" ;;
		MACAddress)
			DM_VAL=""
			[ -n "$dev" ] && dm_dev_field "$dev" address && DM_VAL="$DM_V"
			if [ -z "$DM_VAL" ] && [ -n "$basedev" ]; then
				dm_dev_field "$basedev" address && DM_VAL="$DM_V"
			fi
			if [ -z "$DM_VAL" ]; then
				dm_read_first_line "$TR069_SYSFS/br-lan/address"; DM_VAL="$DM_FILE"
			fi
			DM_TYPE="xsd:string" ;;
		Name) DM_VAL="$WAN_NAME"; DM_TYPE="xsd:string" ;;
		Username) dm_cfg_var network wan username; DM_VAL="$DM_CFG"; DM_TYPE="xsd:string" ;;
		Password) dm_cfg_var network wan password; DM_VAL="$DM_CFG"; DM_TYPE="xsd:string" ;;
		ConnectionType) DM_VAL="IP_Routed"; DM_TYPE="xsd:string" ;;
		AddressingType)
			case "$proto" in
				dhcp) DM_VAL="DHCP" ;;
				static) DM_VAL="Static" ;;
				pppoe|ppp) DM_VAL="IPCP" ;;
				*) DM_VAL="DHCP" ;;
			esac
			DM_TYPE="xsd:string" ;;
		Stats.*)
			dm_get_devstat "$dev" "${fld#Stats.}" ;;
		*) return 1 ;;
	esac
	return 0
}

# ---------------------------------------------------------------------------
# TR-098 WLAN helpers
# ---------------------------------------------------------------------------

dm_wlan_field() { # iface idx field
	local wi="$1" fld="$2" fld2 ridx ri enc
	dm_wifi_preload
	dm_cache_get "$DM_CACHE/wifi_iface_count"; local ic="${DM_CACHE_VAL:-0}"
	case "$wi" in ''|*[!0-9]*) return 1 ;; esac
	[ "$wi" -ge 1 ] && [ "$wi" -le "$ic" ] || return 1
	dm_wifi_iface_field "$wi" radio_idx; ridx="$DM_V"
	case "$fld" in
		Enable)
			dm_wifi_iface_field "$wi" disabled; dm_bool_to_int "$DM_V"
			if [ "$DM_BOOL" = "1" ]; then DM_VAL="0"; else DM_VAL="1"; fi
			DM_TYPE="xsd:boolean" ;;
		Status)
			dm_wifi_iface_field "$wi" status; if [ "$DM_V" = "1" ]; then DM_VAL="Up"; else DM_VAL="Down"; fi
			DM_TYPE="xsd:string" ;;
		SSID) dm_wifi_iface_field "$wi" ssid; DM_VAL="$DM_V"; DM_TYPE="xsd:string" ;;
		BSSID|MACAddress) dm_wifi_iface_field "$wi" bssid; DM_VAL="$DM_V"; DM_TYPE="xsd:string" ;;
		Channel)
			if [ "$ridx" -gt 0 ] 2>/dev/null; then dm_wifi_rad_channel "$ridx"; DM_VAL="$DM_CH"; else DM_VAL="0"; fi
			DM_TYPE="xsd:unsignedInt" ;;
		AutoChannelEnable)
			if [ "$ridx" -gt 0 ] 2>/dev/null; then
				dm_wifi_rad_field "$ridx" channel
				case "$DM_V" in auto|AUTO) DM_VAL="1" ;; *) DM_VAL="0" ;; esac
			else DM_VAL="0"; fi
			DM_TYPE="xsd:boolean" ;;
		RadioEnabled)
			if [ "$ridx" -gt 0 ] 2>/dev/null; then
				dm_wifi_rad_field "$ridx" disabled; dm_bool_to_int "$DM_V"
				if [ "$DM_BOOL" = "1" ]; then DM_VAL="0"; else DM_VAL="1"; fi
			else DM_VAL="0"; fi
			DM_TYPE="xsd:boolean" ;;
		SSIDAdvertisementEnabled)
			dm_wifi_iface_field "$wi" hidden; dm_bool_to_int "$DM_V"
			if [ "$DM_BOOL" = "1" ]; then DM_VAL="0"; else DM_VAL="1"; fi
			DM_TYPE="xsd:boolean" ;;
		BeaconType)
			dm_wifi_iface_field "$wi" encryption; dm_wifi_beacon_from_enc "$DM_V"; DM_VAL="$DM_BEACON"; DM_TYPE="xsd:string" ;;
		BasicEncryptionModes)
			dm_wifi_iface_field "$wi" encryption; enc="$DM_V"
			case "$enc" in none) DM_VAL="None" ;; wep*) DM_VAL="WEPEncryption" ;; *) DM_VAL="None" ;; esac
			DM_TYPE="xsd:string" ;;
		BasicAuthenticationMode)
			dm_wifi_iface_field "$wi" encryption; enc="$DM_V"
			case "$enc" in wep-shared) DM_VAL="SharedAuthentication" ;; *) DM_VAL="None" ;; esac
			DM_TYPE="xsd:string" ;;
		WPAEncryptionModes)
			dm_wifi_iface_field "$wi" encryption; enc="$DM_V"
			case "$enc" in *tkip*) DM_VAL="TKIPEncryption" ;; *) DM_VAL="AESEncryption" ;; esac
			DM_TYPE="xsd:string" ;;
		WPAAuthenticationMode) DM_VAL="Personal"; DM_TYPE="xsd:string" ;;
		IEEE11iEncryptionModes)
			dm_wifi_iface_field "$wi" encryption; enc="$DM_V"
			case "$enc" in *tkip*ccmp*) DM_VAL="TKIPEncryption" ;; *) DM_VAL="AESEncryption" ;; esac
			DM_TYPE="xsd:string" ;;
		IEEE11iAuthenticationMode) DM_VAL="Personal"; DM_TYPE="xsd:string" ;;
		PreSharedKeyNumberOfEntries) DM_VAL="1"; DM_TYPE="xsd:unsignedInt" ;;
		PreSharedKey.1.KeyPassphrase|PreSharedKey.1.PreSharedKey)
			dm_wifi_iface_field "$wi" encryption; enc="$DM_V"
			dm_wifi_iface_field "$wi" key
			case "$enc" in none|wep*) DM_VAL="" ;; *) DM_VAL="$DM_V" ;; esac
			DM_TYPE="xsd:string" ;;
		AssociatedDeviceNumberOfEntries|TotalAssociations)
			dm_wifi_assoc_count "$wi"; DM_VAL="$DM_ASSOC_COUNT"; DM_TYPE="xsd:unsignedInt" ;;
		AssociatedDevice.*)
			fld2=${fld#AssociatedDevice.}
			local an=${fld2%%.*}; local af=${fld2#*.}
			dm_wifi_assoc_count "$wi"; DM_VAL="$DM_ASSOC_COUNT"
			case "$an" in ''|*[!0-9]*) return 1 ;; esac
			[ "$an" -ge 1 ] && [ "$an" -le "$DM_ASSOC_COUNT" ] || return 1
			local line mac sig rx tx conn
			line=$(sed -n "${an}p" "$DM_CACHE/wifi_assoc_$wi" 2>/dev/null)
			IFS='|' read -r mac sig rx tx conn <<EOF
$line
EOF
			case "$af" in
				MACAddress) DM_VAL="$mac"; DM_TYPE="xsd:string" ;;
				SignalStrength) DM_VAL="${sig:-0}"; DM_TYPE="xsd:int" ;;
				LastDataDownlinkRate|LastDataUplinkRate) DM_VAL="0"; DM_TYPE="xsd:unsignedInt" ;;
				Active) DM_VAL="1"; DM_TYPE="xsd:boolean" ;;
				*) return 1 ;;
			esac
			;;
		*) return 1 ;;
	esac
	return 0
}

# ---------------------------------------------------------------------------
# Main canonical getter dispatch
# ---------------------------------------------------------------------------

dm_get_canon() {
	local path="$1" rest idx sub fld fld2 pi si sec addr plen proto dev line name i n

	case "$path" in
		Device.DeviceInfo.*)
			dm_get_deviceinfo "${path#Device.DeviceInfo.}"; return $? ;;
		Device.ManagementServer.*)
			dm_get_management "${path#Device.ManagementServer.}"; return $? ;;
		Device.Time.*)
			dm_get_time "${path#Device.Time.}"; return $? ;;
		Device.UserInterface.*)
			dm_get_userinterface "${path#Device.UserInterface.}"; return $? ;;
		Device.RootDataModelVersion)
			DM_VAL="2.13"; DM_TYPE="xsd:string"; return 0 ;;
		Device._lan_mac)
			DM_VAL=""
			dm_read_first_line "$TR069_SYSFS/br-lan/address"; DM_VAL="$DM_FILE"
			DM_TYPE="xsd:string"; return 0 ;;
		Device._098.RootDataModelVersion)
			DM_VAL="1.7"; DM_TYPE="xsd:string"; return 0 ;;
		Device._098.LANDeviceNumberOfEntries|Device._098.WANDeviceNumberOfEntries|Device._098.WANConnectionDeviceNumberOfEntries)
			DM_VAL="1"; DM_TYPE="xsd:unsignedInt"; return 0 ;;
		Device._098.WANIPConnectionNumberOfEntries)
			dm_wan_proto
			case "$DM_WAN_PROTO" in ppp*|pppoe) DM_VAL="0" ;; *) DM_VAL="1" ;; esac
			DM_TYPE="xsd:unsignedInt"; return 0 ;;
		Device._098.WANPPPConnectionNumberOfEntries)
			dm_wan_proto
			case "$DM_WAN_PROTO" in ppp*|pppoe) DM_VAL="1" ;; *) DM_VAL="0" ;; esac
			DM_TYPE="xsd:unsignedInt"; return 0 ;;
		Device._098.WLANConfigurationNumberOfEntries)
			dm_wifi_preload
			dm_cache_get "$DM_CACHE/wifi_iface_count"; DM_VAL="${DM_CACHE_VAL:-0}"; DM_TYPE="xsd:unsignedInt"; return 0 ;;
		Device._wlan.*)
			rest=${path#Device._wlan.}
			idx=${rest%%.*}; fld=${rest#*.}
			[ "$fld" != "$rest" ] || return 1
			dm_wlan_field "$idx" "$fld"; return $? ;;
		Device._wan_ip.*)
			dm_wan_field ip "${path#Device._wan_ip.}"; return $? ;;
		Device._wan_ppp.*)
			dm_wan_field ppp "${path#Device._wan_ppp.}"; return $? ;;

		Device.IPPingDiagnostics.*|Device.TraceRouteDiagnostics.*|Device.DownloadDiagnostics.*|Device.UploadDiagnostics.*|Device.NSLookupDiagnostics.*)
			diag_get "$path"; return $? ;;

		Device.Hosts.HostNumberOfEntries)
			dm_hosts_preload; dm_cache_get "$DM_CACHE/hosts_count"; DM_VAL="${DM_CACHE_VAL:-0}"
			DM_TYPE="xsd:unsignedInt"; return 0 ;;
		Device.Hosts.Host.*)
			dm_hosts_preload
			rest=${path#Device.Hosts.Host.}
			idx=${rest%%.*}; fld=${rest#*.}
			[ "$fld" != "$rest" ] || return 1
			case "$idx" in ''|*[!0-9]*) return 1 ;; esac
			dm_cache_get "$DM_CACHE/hosts_count"
			[ "$idx" -ge 1 ] && [ "$idx" -le "${DM_CACHE_VAL:-0}" ] || return 1
			case "$fld" in
				IPAddress) dm_cache_get "$DM_CACHE/host_${idx}_ip"; DM_VAL="$DM_CACHE_VAL"; DM_TYPE="xsd:string" ;;
				MACAddress) dm_cache_get "$DM_CACHE/host_${idx}_mac"; DM_VAL="$DM_CACHE_VAL"; DM_TYPE="xsd:string" ;;
				HostName) dm_cache_get "$DM_CACHE/host_${idx}_name"; DM_VAL="$DM_CACHE_VAL"; DM_TYPE="xsd:string" ;;
				Active) dm_cache_get "$DM_CACHE/host_${idx}_active"; DM_VAL="${DM_CACHE_VAL:-0}"; DM_TYPE="xsd:boolean" ;;
				InterfaceType) dm_cache_get "$DM_CACHE/host_${idx}_iftype"; DM_VAL="${DM_CACHE_VAL:-Ethernet}"; DM_TYPE="xsd:string" ;;
				LeaseTimeRemaining) dm_cache_get "$DM_CACHE/host_${idx}_lease"; DM_VAL="${DM_CACHE_VAL:-0}"; DM_TYPE="xsd:int" ;;
				*) return 1 ;;
			esac
			return 0 ;;

		Device.Ethernet.InterfaceNumberOfEntries)
			dm_eth_preload; dm_cache_get "$DM_CACHE/eth_count"; DM_VAL="${DM_CACHE_VAL:-0}"
			DM_TYPE="xsd:unsignedInt"; return 0 ;;
		Device.Ethernet.Interface.*)
			dm_eth_preload
			rest=${path#Device.Ethernet.Interface.}
			idx=${rest%%.*}; fld=${rest#*.}
			[ "$fld" != "$rest" ] || return 1
			dm_eth_nth "$idx" || return 1
			name="$DM_ETH_NAME"
			case "$fld" in
				Enable)
					dm_dev_field "$name" flags; local fl="${DM_V:-0}"
					case "$fl" in 0x*|0X*) DM_VAL=$(( fl & 1 )) ;; *) DM_VAL=0 ;; esac
					DM_TYPE="xsd:boolean" ;;
				Status)
					dm_dev_field "$name" operstate
					if [ "$DM_V" = "up" ]; then DM_VAL="Up"; else DM_VAL="Down"; fi
					DM_TYPE="xsd:string" ;;
				Name) DM_VAL="$name"; DM_TYPE="xsd:string" ;;
				MACAddress) dm_dev_field "$name" address; DM_VAL="$DM_V"; DM_TYPE="xsd:string" ;;
				Speed)
					dm_dev_field "$name" speed; case "$DM_V" in ''|*[!0-9]*) DM_VAL="0" ;; *) DM_VAL="$DM_V" ;; esac
					DM_TYPE="xsd:unsignedInt" ;;
				Duplex)
					dm_dev_field "$name" duplex; if [ "$DM_V" = "full" ]; then DM_VAL="1"; else DM_VAL="0"; fi
					DM_TYPE="xsd:boolean" ;;
				MaxBitRate)
					dm_dev_field "$name" speed; case "$DM_V" in ''|*[!0-9]*) DM_VAL="0" ;; *) DM_VAL="$DM_V" ;; esac
					DM_TYPE="xsd:unsignedInt" ;;
				Stats.*) dm_get_devstat "$name" "${fld#Stats.}" ;;
				*) return 1 ;;
			esac
			return 0 ;;

		Device.Bridging.BridgeNumberOfEntries)
			dm_bridge_preload; dm_cache_get "$DM_CACHE/br_count"; DM_VAL="${DM_CACHE_VAL:-0}"
			DM_TYPE="xsd:unsignedInt"; return 0 ;;
		Device.Bridging.Bridge.*)
			dm_bridge_preload
			rest=${path#Device.Bridging.Bridge.}
			idx=${rest%%.*}; fld=${rest#*.}
			dm_cache_get "$DM_CACHE/br_count"
			case "$idx" in ''|*[!0-9]*) return 1 ;; esac
			[ "$idx" -ge 1 ] && [ "$idx" -le "${DM_CACHE_VAL:-0}" ] || return 1
			name=$(sed -n "${idx}p" "$DM_CACHE/br_list" 2>/dev/null)
			case "$fld" in
				Enable) DM_VAL="1"; DM_TYPE="xsd:boolean" ;;
				Status) dm_dev_field "$name" operstate; if [ "$DM_V" = "up" ]; then DM_VAL="Up"; else DM_VAL="Down"; fi; DM_TYPE="xsd:string" ;;
				Name) DM_VAL="$name"; DM_TYPE="xsd:string" ;;
				PortNumberOfEntries)
					local pn=0 pl; while IFS= read -r pl; do [ -n "$pl" ] && pn=$((pn + 1)); done < "$DM_CACHE/br_${idx}_ports"
					DM_VAL="$pn"; DM_TYPE="xsd:unsignedInt" ;;
				Port.*)
					fld2=${fld#Port.}; local pidx=${fld2%%.*}; local pf=${fld2#*.}
					local psec="" pl i2=0 pname=""
					while IFS= read -r pl; do i2=$((i2 + 1)); [ "$i2" -eq "$pidx" ] && { pname="$pl"; break; }; done < "$DM_CACHE/br_${idx}_ports"
					[ -n "$pname" ] || return 1
					case "$pf" in
						Enable) DM_VAL="1"; DM_TYPE="xsd:boolean" ;;
						Status) dm_dev_field "$pname" operstate; if [ "$DM_V" = "up" ]; then DM_VAL="Up"; else DM_VAL="Down"; fi; DM_TYPE="xsd:string" ;;
						Name) DM_VAL="$pname"; DM_TYPE="xsd:string" ;;
						LowerLayers)
							dm_eth_preload
							if dm_eth_idx "$pname"; then DM_VAL="Device.Ethernet.Interface.${DM_ETH_IDX}."; else DM_VAL=""; fi
							DM_TYPE="xsd:string" ;;
						*) return 1 ;;
					esac ;;
				*) return 1 ;;
			esac
			return 0 ;;

		Device.IP.InterfaceNumberOfEntries)
			dm_net_preload; dm_cache_get "$DM_CACHE/net_count"; DM_VAL="${DM_CACHE_VAL:-0}"
			DM_TYPE="xsd:unsignedInt"; return 0 ;;
		Device.IP.Interface.*)
			dm_net_preload
			rest=${path#Device.IP.Interface.}
			idx=${rest%%.*}; sub=${rest#*.}
			[ "$sub" != "$rest" ] || return 1
			dm_cache_get "$DM_CACHE/net_count"; n="${DM_CACHE_VAL:-0}"
			case "$idx" in ''|*[!0-9]*) return 1 ;; esac
			[ "$idx" -ge 1 ] && [ "$idx" -le "$n" ] || return 1
			dm_net_field "$idx" addr; addr="$DM_V"
			dm_net_field "$idx" plen; plen="$DM_V"
			dm_net_field "$idx" v6; local v6="$DM_V"
			dm_net_field "$idx" proto; proto="$DM_V"
			dm_net_field "$idx" l3dev; dev="$DM_V"
			if [ -z "$dev" ]; then dm_net_field "$idx" device; dev="$DM_V"; fi
			case "$sub" in
				Enable) dm_net_field "$idx" autostart; DM_VAL="${DM_V:-0}"; DM_TYPE="xsd:boolean" ;;
				Status) dm_net_field "$idx" up; if [ "$DM_V" = "1" ]; then DM_VAL="Up"; else DM_VAL="Down"; fi; DM_TYPE="xsd:string" ;;
				Name) dm_net_field "$idx" name; DM_VAL="$DM_V"; DM_TYPE="xsd:string" ;;
				Type) DM_VAL="Normal"; DM_TYPE="xsd:string" ;;
				IPv4Enable) if [ -n "$addr" ]; then DM_VAL="1"; else DM_VAL="0"; fi; DM_TYPE="xsd:boolean" ;;
				IPv6Enable) if [ -n "$v6" ]; then DM_VAL="1"; else DM_VAL="0"; fi; DM_TYPE="xsd:boolean" ;;
				IPv4AddressNumberOfEntries) if [ -n "$addr" ]; then DM_VAL="1"; else DM_VAL="0"; fi; DM_TYPE="xsd:unsignedInt" ;;
				IPv6AddressNumberOfEntries) if [ -n "$v6" ]; then DM_VAL="1"; else DM_VAL="0"; fi; DM_TYPE="xsd:unsignedInt" ;;
				IPv4Address.*)
					fld2=${sub#IPv4Address.}; local ai=${fld2%%.*}; local af=${fld2#*.}
					[ "$ai" = "1" ] && [ -n "$addr" ] || return 1
					case "$af" in
						Enable) DM_VAL="1"; DM_TYPE="xsd:boolean" ;;
						Status) DM_VAL="Enabled"; DM_TYPE="xsd:string" ;;
						AddressingType)
							case "$proto" in
								dhcp) DM_VAL="DHCP" ;;
								static) DM_VAL="Static" ;;
								pppoe|ppp) DM_VAL="IPCP" ;;
								*) DM_VAL="DHCP" ;;
							esac
							DM_TYPE="xsd:string" ;;
						IPAddress) DM_VAL="$addr"; DM_TYPE="xsd:string" ;;
						SubnetMask) if dm_prefix2mask "$plen"; then DM_VAL="$MASK_STR"; else DM_VAL=""; fi; DM_TYPE="xsd:string" ;;
						*) return 1 ;;
					esac ;;
				IPv6Address.*)
					fld2=${sub#IPv6Address.}; local ai6=${fld2%%.*}; local af6=${fld2#*.}
					[ "$ai6" = "1" ] && [ -n "$v6" ] || return 1
					dm_net_field "$idx" v6plen; local v6p="$DM_V"
					case "$af6" in
						Enable) DM_VAL="1"; DM_TYPE="xsd:boolean" ;;
						Status) DM_VAL="Enabled"; DM_TYPE="xsd:string" ;;
						IPAddress) DM_VAL="$v6"; DM_TYPE="xsd:string" ;;
						PrefixLength) DM_VAL="${v6p:-0}"; DM_TYPE="xsd:unsignedInt" ;;
						*) return 1 ;;
					esac ;;
				Stats.*) dm_get_devstat "$dev" "${sub#Stats.}" ;;
				*) return 1 ;;
			esac
			return 0 ;;

		Device.DHCPv4.ClientNumberOfEntries)
			dm_uci_preload network
			dm_dhcpclient_count; DM_VAL="$DM_CLIENT_COUNT"; DM_TYPE="xsd:unsignedInt"; return 0 ;;
		Device.DHCPv4.Client.*)
			dm_uci_preload network
			dm_dhcpclient_count
			rest=${path#Device.DHCPv4.Client.}
			idx=${rest%%.*}; fld=${rest#*.}
			[ "$fld" != "$rest" ] || return 1
			case "$idx" in ''|*[!0-9]*) return 1 ;; esac
			[ "$idx" -ge 1 ] && [ "$idx" -le "$DM_CLIENT_COUNT" ] || return 1
			sec=""; i=0
			while IFS= read -r line; do i=$((i + 1)); [ "$i" -eq "$idx" ] && { sec="$line"; break; }; done < "$DM_CACHE/dhcpclients"
			[ -n "$sec" ] || return 1
			dm_net_preload; dm_net_find "$sec"; local ni="$DM_NET_IDX"
			local up="" iaddr="" iplen="" idns=""
			if [ -n "$ni" ]; then
				dm_net_field "$ni" up; up="$DM_V"
				dm_net_field "$ni" addr; iaddr="$DM_V"
				dm_net_field "$ni" plen; iplen="$DM_V"
				dm_net_field "$ni" dns; idns="$DM_V"
			fi
			case "$fld" in
				Enable) dm_net_field "${ni:-1}" autostart; DM_VAL="${DM_V:-0}"; DM_TYPE="xsd:boolean" ;;
				Status) if [ "$up" = "1" ]; then DM_VAL="Up"; else DM_VAL="Down"; fi; DM_TYPE="xsd:string" ;;
				Interface) if [ -n "$ni" ]; then DM_VAL="Device.IP.Interface.$ni."; else DM_VAL=""; fi; DM_TYPE="xsd:string" ;;
				IPAddress) DM_VAL="$iaddr"; DM_TYPE="xsd:string" ;;
				SubnetMask) if [ -n "$iaddr" ] && dm_prefix2mask "$iplen"; then DM_VAL="$MASK_STR"; else DM_VAL=""; fi; DM_TYPE="xsd:string" ;;
				DNSServers) DM_VAL="$idns"; DM_TYPE="xsd:string" ;;
				*) return 1 ;;
			esac
			return 0 ;;

		Device.DHCPv4.Server.PoolNumberOfEntries)
			dm_uci_preload dhcp; dm_pool_count; DM_VAL="$DM_POOL_COUNT"; DM_TYPE="xsd:unsignedInt"; return 0 ;;
		Device.DHCPv4.Server.Pool.*)
			dm_uci_preload dhcp
			rest=${path#Device.DHCPv4.Server.Pool.}
			idx=${rest%%.*}; sub=${rest#*.}
			[ "$sub" != "$rest" ] || return 1
			dm_pool_count
			case "$idx" in ''|*[!0-9]*) return 1 ;; esac
			[ "$idx" -ge 1 ] && [ "$idx" -le "$DM_POOL_COUNT" ] || return 1
			case "$sub" in
				StaticAddress.*)
					fld2=${sub#StaticAddress.}; local si=${fld2%%.*}; local sf=${fld2#*.}
					[ "$DM_LANPOOL_IDX" = "$idx" ] 2>/dev/null || dm_lanpool_index
					[ "$idx" -eq "$DM_LANPOOL_IDX" ] || return 1
					dm_get_static_field "$si" "$sf"; return $? ;;
				*) dm_get_pool_field "$idx" "$sub"; return $? ;;
			esac ;;
		Device.DHCPv6.Server.PoolNumberOfEntries) DM_VAL="1"; DM_TYPE="xsd:unsignedInt"; return 0 ;;
		Device.DHCPv6.Server.Pool.1.*)
			dm_uci_preload dhcp
			dm_lanpool_index
			dm_pool_sec "$DM_LANPOOL_IDX" || return 1
			sec="$DM_POOL_SEC"
			dm_cfg_var dhcp "$sec" ra; local ra="${DM_CFG:-disabled}"
			dm_cfg_var dhcp "$sec" dhcpv6; local d6="${DM_CFG:-disabled}"
			fld=${path#Device.DHCPv6.Server.Pool.1.}
			case "$fld" in
				Enable) if [ "$ra" = "disabled" ] && [ "$d6" = "disabled" ]; then DM_VAL="0"; else DM_VAL="1"; fi; DM_TYPE="xsd:boolean" ;;
				Status) if [ "$ra" = "disabled" ] && [ "$d6" = "disabled" ]; then DM_VAL="Disabled"; else DM_VAL="Enabled"; fi; DM_TYPE="xsd:string" ;;
				Interface) dm_pool_info "$DM_LANPOOL_IDX"; if [ -n "$DM_POOL_NET_IDX" ]; then DM_VAL="Device.IP.Interface.$DM_POOL_NET_IDX."; else DM_VAL=""; fi; DM_TYPE="xsd:string" ;;
				*) return 1 ;;
			esac
			return 0 ;;

		Device.NAT.PortMappingNumberOfEntries)
			dm_uci_preload firewall; dm_portmap_count; DM_VAL="$DM_PORTMAP_COUNT"; DM_TYPE="xsd:unsignedInt"; return 0 ;;
		Device.NAT.PortMapping.*)
			dm_uci_preload firewall
			rest=${path#Device.NAT.PortMapping.}
			idx=${rest%%.*}; fld=${rest#*.}
			[ "$fld" != "$rest" ] || return 1
			dm_portmap_field "$idx" "$fld"; return $? ;;

		Device.Routing.RouterNumberOfEntries) DM_VAL="1"; DM_TYPE="xsd:unsignedInt"; return 0 ;;
		Device.Routing.Router.1.Enable) DM_VAL="1"; DM_TYPE="xsd:boolean"; return 0 ;;
		Device.Routing.Router.1.IPv4ForwardingNumberOfEntries)
			dm_routes_preload; dm_cache_get "$DM_CACHE/routes_count"; DM_VAL="${DM_CACHE_VAL:-0}"; DM_TYPE="xsd:unsignedInt"; return 0 ;;
		Device.Routing.Router.1.IPv4Forwarding.*)
			dm_routes_preload
			rest=${path#Device.Routing.Router.1.IPv4Forwarding.}
			idx=${rest%%.*}; fld=${rest#*.}
			[ "$fld" != "$rest" ] || return 1
			dm_cache_get "$DM_CACHE/routes_count"; n="${DM_CACHE_VAL:-0}"
			case "$idx" in ''|*[!0-9]*) return 1 ;; esac
			[ "$idx" -ge 1 ] && [ "$idx" -le "$n" ] || return 1
			line=$(sed -n "${idx}p" "$DM_CACHE/routes" 2>/dev/null)
			local rdest rmask rgw rdev rmetric
			IFS='|' read -r rdest rmask rgw rdev rmetric <<EOF
$line
EOF
			case "$fld" in
				Enable) DM_VAL="1"; DM_TYPE="xsd:boolean" ;;
				Status) DM_VAL="Enabled"; DM_TYPE="xsd:string" ;;
				DestIPAddress) DM_VAL="$rdest"; DM_TYPE="xsd:string" ;;
				DestSubnetMask) DM_VAL="$rmask"; DM_TYPE="xsd:string" ;;
				GatewayIPAddress) DM_VAL="$rgw"; DM_TYPE="xsd:string" ;;
				Interface) DM_VAL="$rdev"; DM_TYPE="xsd:string" ;;
				Metric) DM_VAL="${rmetric:-0}"; DM_TYPE="xsd:unsignedInt" ;;
				*) return 1 ;;
			esac
			return 0 ;;

		Device.Firewall.Enable) DM_VAL="1"; DM_TYPE="xsd:boolean"; return 0 ;;
		Device.Firewall.Version)
			if command -v fw4 >/dev/null 2>&1; then DM_VAL="fw4"; else DM_VAL="fw3"; fi
			DM_TYPE="xsd:string"; return 0 ;;
		Device.Firewall.Config) DM_VAL="Device.Firewall."; DM_TYPE="xsd:string"; return 0 ;;

		Device.WiFi.RadioNumberOfEntries)
			dm_wifi_preload; dm_cache_get "$DM_CACHE/wifi_radio_count"; DM_VAL="${DM_CACHE_VAL:-0}"; DM_TYPE="xsd:unsignedInt"; return 0 ;;
		Device.WiFi.SSIDNumberOfEntries|Device.WiFi.AccessPointNumberOfEntries)
			dm_wifi_preload; dm_cache_get "$DM_CACHE/wifi_iface_count"; DM_VAL="${DM_CACHE_VAL:-0}"; DM_TYPE="xsd:unsignedInt"; return 0 ;;
		Device.WiFi.Radio.*)
			dm_wifi_preload
			rest=${path#Device.WiFi.Radio.}
			idx=${rest%%.*}; fld=${rest#*.}
			[ "$fld" != "$rest" ] || return 1
			dm_cache_get "$DM_CACHE/wifi_radio_count"; n="${DM_CACHE_VAL:-0}"
			case "$idx" in ''|*[!0-9]*) return 1 ;; esac
			[ "$idx" -ge 1 ] && [ "$idx" -le "$n" ] || return 1
			case "$fld" in
				Enable) dm_wifi_rad_field "$idx" disabled; dm_bool_to_int "$DM_V"; if [ "$DM_BOOL" = "1" ]; then DM_VAL="0"; else DM_VAL="1"; fi; DM_TYPE="xsd:boolean" ;;
				Status) dm_wifi_rad_field "$idx" status; if [ "$DM_V" = "1" ]; then DM_VAL="Up"; else DM_VAL="Down"; fi; DM_TYPE="xsd:string" ;;
				Name) dm_wifi_rad_field "$idx" sec; DM_VAL="$DM_V"; DM_TYPE="xsd:string" ;;
				OperatingFrequencyBand|SupportedFrequencyBands) dm_wifi_rad_field "$idx" freq; DM_VAL="$DM_V"; DM_TYPE="xsd:string" ;;
				CurrentOperatingChannel) dm_wifi_rad_channel "$idx"; DM_VAL="$DM_CH"; DM_TYPE="xsd:unsignedInt" ;;
				Channel)
					dm_wifi_rad_field "$idx" channel
					case "$DM_V" in ''|auto|AUTO) dm_wifi_rad_channel "$idx"; DM_VAL="$DM_CH" ;; *) DM_VAL="$DM_V" ;; esac
					DM_TYPE="xsd:unsignedInt" ;;
				AutoChannelEnable)
					dm_wifi_rad_field "$idx" channel
					case "$DM_V" in auto|AUTO) DM_VAL="1" ;; *) DM_VAL="0" ;; esac
					DM_TYPE="xsd:boolean" ;;
				OperatingChannelBandwidth)
					dm_wifi_rad_field "$idx" htmode; dm_wifi_bandwidth_from_htmode "$DM_V"; DM_VAL="$DM_BW"; DM_TYPE="xsd:string" ;;
				CountryCode) dm_wifi_rad_field "$idx" country; DM_VAL="$DM_V"; DM_TYPE="xsd:string" ;;
				TransmitPower) dm_wifi_rad_field "$idx" txpower; case "$DM_V" in ''|*[!0-9]*) DM_VAL="0" ;; *) DM_VAL="$DM_V" ;; esac; DM_TYPE="xsd:unsignedInt" ;;
				*) return 1 ;;
			esac
			return 0 ;;
		Device.WiFi.SSID.*)
			dm_wifi_preload
			rest=${path#Device.WiFi.SSID.}
			idx=${rest%%.*}; fld=${rest#*.}
			[ "$fld" != "$rest" ] || return 1
			dm_cache_get "$DM_CACHE/wifi_iface_count"; n="${DM_CACHE_VAL:-0}"
			case "$idx" in ''|*[!0-9]*) return 1 ;; esac
			[ "$idx" -ge 1 ] && [ "$idx" -le "$n" ] || return 1
			case "$fld" in
				Enable) dm_wifi_iface_field "$idx" disabled; dm_bool_to_int "$DM_V"; if [ "$DM_BOOL" = "1" ]; then DM_VAL="0"; else DM_VAL="1"; fi; DM_TYPE="xsd:boolean" ;;
				Status) dm_wifi_iface_field "$idx" status; if [ "$DM_V" = "1" ]; then DM_VAL="Up"; else DM_VAL="Down"; fi; DM_TYPE="xsd:string" ;;
				Name) dm_wifi_iface_field "$idx" sec; DM_VAL="$DM_V"; DM_TYPE="xsd:string" ;;
				SSID) dm_wifi_iface_field "$idx" ssid; DM_VAL="$DM_V"; DM_TYPE="xsd:string" ;;
				MACAddress|BSSID) dm_wifi_iface_field "$idx" bssid; DM_VAL="$DM_V"; DM_TYPE="xsd:string" ;;
				LowerLayers) dm_wifi_iface_field "$idx" radio_idx; if [ "${DM_V:-0}" -gt 0 ]; then DM_VAL="Device.WiFi.Radio.${DM_V}."; else DM_VAL=""; fi; DM_TYPE="xsd:string" ;;
				*) return 1 ;;
			esac
			return 0 ;;
		Device.WiFi.AccessPoint.*)
			dm_wifi_preload
			rest=${path#Device.WiFi.AccessPoint.}
			idx=${rest%%.*}; sub=${rest#*.}
			[ "$sub" != "$rest" ] || return 1
			dm_cache_get "$DM_CACHE/wifi_iface_count"; n="${DM_CACHE_VAL:-0}"
			case "$idx" in ''|*[!0-9]*) return 1 ;; esac
			[ "$idx" -ge 1 ] && [ "$idx" -le "$n" ] || return 1
			case "$sub" in
				Enable) dm_wifi_iface_field "$idx" disabled; dm_bool_to_int "$DM_V"; if [ "$DM_BOOL" = "1" ]; then DM_VAL="0"; else DM_VAL="1"; fi; DM_TYPE="xsd:boolean" ;;
				Status) dm_wifi_iface_field "$idx" status; if [ "$DM_V" = "1" ]; then DM_VAL="Up"; else DM_VAL="Down"; fi; DM_TYPE="xsd:string" ;;
				SSIDReference) DM_VAL="Device.WiFi.SSID.$idx."; DM_TYPE="xsd:string" ;;
				SSIDAdvertisementEnabled)
					dm_wifi_iface_field "$idx" hidden; dm_bool_to_int "$DM_V"
					if [ "$DM_BOOL" = "1" ]; then DM_VAL="0"; else DM_VAL="1"; fi
					DM_TYPE="xsd:boolean" ;;
				Security.ModeEnabled)
					dm_wifi_iface_field "$idx" encryption; dm_wifi_mode_from_enc "$DM_V"; DM_VAL="$DM_MODE"; DM_TYPE="xsd:string" ;;
				Security.KeyPassphrase)
					dm_wifi_iface_field "$idx" encryption; local enc="$DM_V"; dm_wifi_iface_field "$idx" key
					case "$enc" in none|wep*) DM_VAL="" ;; *) DM_VAL="$DM_V" ;; esac
					DM_TYPE="xsd:string" ;;
				Security.WEPKey)
					dm_wifi_iface_field "$idx" encryption; local enc2="$DM_V"; dm_wifi_iface_field "$idx" key
					case "$enc2" in wep*) DM_VAL="$DM_V" ;; *) DM_VAL="" ;; esac
					DM_TYPE="xsd:string" ;;
				AssociatedDeviceNumberOfEntries)
					dm_wifi_assoc_preload "$idx"
					local an=0 l; if [ -f "$DM_CACHE/wifi_assoc_$idx" ]; then while IFS= read -r l; do [ -n "$l" ] && an=$((an + 1)); done < "$DM_CACHE/wifi_assoc_$idx"; fi
					DM_VAL="$an"; DM_TYPE="xsd:unsignedInt" ;;
				AssociatedDevice.*)
					fld2=${sub#AssociatedDevice.}; local ai=${fld2%%.*}; local af=${fld2#*.}
					dm_wifi_assoc_preload "$idx"
					local an=0 l; if [ -f "$DM_CACHE/wifi_assoc_$idx" ]; then while IFS= read -r l; do [ -n "$l" ] && an=$((an + 1)); done < "$DM_CACHE/wifi_assoc_$idx"; fi
					case "$ai" in ''|*[!0-9]*) return 1 ;; esac
					[ "$ai" -ge 1 ] && [ "$ai" -le "$an" ] || return 1
					l=$(sed -n "${ai}p" "$DM_CACHE/wifi_assoc_$idx" 2>/dev/null)
					local mac sig rx tx conn
					IFS='|' read -r mac sig rx tx conn <<EOF
$l
EOF
					case "$af" in
						MACAddress) DM_VAL="$mac"; DM_TYPE="xsd:string" ;;
						SignalStrength) DM_VAL="${sig:-0}"; DM_TYPE="xsd:int" ;;
						LastDataDownlinkRate|LastDataUplinkRate) DM_VAL="0"; DM_TYPE="xsd:unsignedInt" ;;
						Active) DM_VAL="1"; DM_TYPE="xsd:boolean" ;;
						*) return 1 ;;
					esac ;;
				*) return 1 ;;
			esac
			return 0 ;;
		*) return 1 ;;
	esac
}

# Wrapper: resolve requested path (Device. or InternetGatewayDevice.) and get value.
# Sets DM_VAL/DM_TYPE/DM_CDATA; returns 0 or CWMP fault number as string in DM_FAULT.
dm_get_requested() {
	local path="$1"
	DM_FAULT=""
	if [ "${path#InternetGatewayDevice.}" != "$path" ]; then
		if ! dm_098_to_canon "$path"; then
			DM_FAULT="9005"; return 1
		fi
		if dm_get_canon "$DM_CANON"; then return 0; fi
		DM_FAULT="9005"; return 1
	fi
	if [ "${path#Device.}" != "$path" ]; then
		if dm_get_canon "$path"; then return 0; fi
		DM_FAULT="9005"; return 1
	fi
	DM_FAULT="9005"
	return 1
}
