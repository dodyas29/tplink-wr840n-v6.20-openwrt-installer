#!/bin/sh
# Setters, UCI batching, object add/delete, firmware download/upload, reboot.

# ---------------------------------------------------------------------------
# Staging of SetParameterValues / SetParameterAttributes
# ---------------------------------------------------------------------------

dm_stage_clear() {
	rm -rf "$PENDING_DIR"
	mkdir -p "$PENDING_DIR"
}

# Stage one canonical value set. $1=requested path, $2=canonical path, $3=value
dm_stage_set() {
	local n=0
	if [ -f "$PENDING_DIR/set_seq" ]; then IFS= read -r n < "$PENDING_DIR/set_seq" || n=0; fi
	[ -n "$n" ] || n=0
	n=$((n + 1))
	printf '%s\n' "$n" > "$PENDING_DIR/set_seq"
	printf '%s\n' "$2" > "$PENDING_DIR/set_${n}.path"
	printf '%s\n' "$1" > "$PENDING_DIR/set_${n}.req"
	printf '%s\n' "$3" > "$PENDING_DIR/set_${n}.val"
}

dm_stage_notif() {
	local n=0
	if [ -f "$PENDING_DIR/notif_seq" ]; then IFS= read -r n < "$PENDING_DIR/notif_seq" || n=0; fi
	[ -n "$n" ] || n=0
	n=$((n + 1))
	printf '%s\n' "$n" > "$PENDING_DIR/notif_seq"
	printf '%s\n' "$1" > "$PENDING_DIR/notif_${n}.path"
	printf '%s\n' "$2" > "$PENDING_DIR/notif_${n}.val"
}

# Look up the last staged value for a canonical path (sets DM_PEND_FOUND/DM_PEND_VAL)
dm_pending_get() {
	local want="$1" n p seq="$PENDING_DIR/set_seq"
	DM_PEND_FOUND=0
	DM_PEND_VAL=""
	[ -f "$seq" ] || return 1
	local last=0 i=1
	IFS= read -r last < "$seq" 2>/dev/null || last=0
	case "$last" in ''|*[!0-9]*) last=0 ;; esac
	while [ "$i" -le "$last" ]; do
		[ -f "$PENDING_DIR/set_${i}.path" ] || { i=$((i + 1)); continue; }
		p=""
		IFS= read -r p < "$PENDING_DIR/set_${i}.path"
		if [ "$p" = "$want" ]; then
			DM_PEND_FOUND=1
			DM_PEND_VAL=""
			[ -f "$PENDING_DIR/set_${i}.val" ] && IFS= read -r DM_PEND_VAL < "$PENDING_DIR/set_${i}.val"
		fi
		i=$((i + 1))
	done
	[ "$DM_PEND_FOUND" = "1" ]
}

# ---------------------------------------------------------------------------
# Value validation
# ---------------------------------------------------------------------------

dm_validate_value() { # type value -> 0 valid (DM_NORM_VAL set), 1 invalid
	local type="$1" v="$2" nl='
'
	DM_NORM_VAL="$v"
	case "$v" in *"$nl"*) return 1 ;; esac
	case "$type" in
		xsd:boolean)
			dm_norm_bool "$v" || return 1
			DM_NORM_VAL="$DM_NORM" ;;
		xsd:unsignedInt)
			case "$v" in ''|*[!0-9]*) return 1 ;; esac
			[ "${#v}" -le 10 ] || return 1
			[ "$v" -le 4294967295 ] 2>/dev/null || return 1 ;;
		xsd:int)
			local neg=""
			case "$v" in -*) neg="-"; v="${v#-}" ;; esac
			case "$v" in ''|*[!0-9]*) return 1 ;; esac
			[ "${#v}" -le 10 ] || return 1
			[ "$v" -le 2147483648 ] 2>/dev/null || return 1 ;;
		xsd:unsignedLong)
			case "$v" in ''|*[!0-9]*) return 1 ;; esac
			[ "${#v}" -le 20 ] || return 1 ;;
		xsd:dateTime)
			[ -z "$v" ] && return 0
			case "$v" in
				[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]*) ;;
				*) return 1 ;;
			esac ;;
		xsd:string)
			[ "${#v}" -le 4096 ] || return 1 ;;
		*)
			[ "${#v}" -le 4096 ] || return 1 ;;
	esac
	return 0
}

# ---------------------------------------------------------------------------
# UCI batch helpers
# ---------------------------------------------------------------------------

dm_uci_quote() { # sets UCI_Q to uci batch single-quoted literal
	local s="$1" out="" pre
	while :; do
		case "$s" in
			*"'"*)
				pre=${s%%\'*}
				out="$out$pre'\\''"
				s=${s#*\'}
				;;
			*) out="$out$s"; break ;;
		esac
	done
	UCI_Q="'$out'"
}

BATCH_FILE=""
BATCH_PKGS=""

batch_begin() {
	BATCH_FILE="$DM_CACHE/uci_batch"
	: > "$BATCH_FILE"
	BATCH_PKGS=""
	DIAG_LAUNCH_LIST=""
	BATCH_TRIGGER_TR069="0"
	BATCH_TRIGGER_OBJECTS="0"
}

batch_pkg() {
	case " $BATCH_PKGS " in
		*" $1 "*) ;;
		*) BATCH_PKGS="$BATCH_PKGS $1" ;;
	esac
}

batch_set() { # pkg sec opt value
	dm_uci_quote "$4"
	printf 'set %s.%s.%s=%s\n' "$1" "$2" "$3" "$UCI_Q" >> "$BATCH_FILE"
	batch_pkg "$1"
}

batch_delete() { # pkg sec opt
	printf 'delete %s.%s.%s\n' "$1" "$2" "$3" >> "$BATCH_FILE"
	batch_pkg "$1"
}

batch_cmd() { # raw line
	printf '%s\n' "$1" >> "$BATCH_FILE"
}

batch_commit_run() {
	local pkg rc
	[ -n "$BATCH_PKGS" ] || return 0
	for pkg in $BATCH_PKGS; do
		printf 'commit %s\n' "$pkg" >> "$BATCH_FILE"
	done
	"$TR069_UCI" -q batch < "$BATCH_FILE" >/dev/null 2>&1 || rc=$?
	# Refresh UCI caches and runtime snapshots affected by changes.
	for pkg in $BATCH_PKGS; do
		rm -rf "$DM_CACHE/uci_$pkg" "$DM_CACHE/uci_${pkg}.loaded" 2>/dev/null
	done
	dm_tree_invalidate
	case " $BATCH_PKGS " in
		*" wireless "*)
			rm -f "$DM_CACHE/wifi.loaded" "$DM_CACHE"/wifi_assoc_*.loaded 2>/dev/null
			if [ -x "$TR069_X2000T_WIFI" ]; then
				"$TR069_X2000T_WIFI" reload >/dev/null 2>&1 || true
			elif command -v "$TR069_WIFI" >/dev/null 2>&1; then
				"$TR069_WIFI" reload >/dev/null 2>&1 || true
			fi
			;;
	esac
	case " $BATCH_PKGS " in
		*" dhcp "*)
			[ -x "$TR069_DNSMASQ_INIT" ] && "$TR069_DNSMASQ_INIT" reload >/dev/null 2>&1 || true
			;;
	esac
	case " $BATCH_PKGS " in
		*" firewall "*)
			[ -x "$TR069_FIREWALL_INIT" ] && "$TR069_FIREWALL_INIT" reload >/dev/null 2>&1 || true
			;;
	esac
	case " $BATCH_PKGS " in
		*" system "*)
			[ -x "$TR069_SYSTEM_INIT" ] && "$TR069_SYSTEM_INIT" reload >/dev/null 2>&1 || true
			;;
	esac
	return ${rc:-0}
}

# ---------------------------------------------------------------------------
# Setters for canonical paths
# Returns 0 on success (value staged into DM_BATCH), 1 with DM_SET_FAULT set.
# ---------------------------------------------------------------------------

dm_set_fail() { DM_SET_FAULT="$1"; return 1; }

dm_apply_set_canon() {
	local path="$1" val="$2" rest idx sub fld fld2 sec proto
	DM_SET_FAULT=""

	case "$path" in
		Device.DeviceInfo.ProvisioningCode)
			batch_set tr069 local provisioning_code "$val"
			BATCH_TRIGGER_TR069=1
			return 0 ;;

		Device.ManagementServer.*)
			fld=${path#Device.ManagementServer.}
			case "$fld" in
				URL)
					case "$val" in
						http://?*|https://?*) ;;
						*) dm_set_fail 9007; return 1 ;;
					esac
					batch_set tr069 acs url "$val" ;;
				Username) batch_set tr069 acs username "$val" ;;
				Password) batch_set tr069 acs password "$val" ;;
				PeriodicInformEnable)
					dm_norm_bool "$val" || { dm_set_fail 9007; return 1; }
					batch_set tr069 acs periodic_enable "$DM_NORM" ;;
				PeriodicInformInterval)
					batch_set tr069 acs periodic_interval "$val" ;;
				PeriodicInformTime)
					if [ -z "$val" ]; then batch_delete tr069 acs periodic_time
					else batch_set tr069 acs periodic_time "$val"; fi ;;
				ParameterKey) batch_set tr069 acs parameter_key "$val" ;;
				ConnectionRequestUsername) batch_set tr069 local username "$val" ;;
				ConnectionRequestPassword) batch_set tr069 local password "$val" ;;
				*) dm_set_fail 9008; return 1 ;;
			esac
			BATCH_TRIGGER_TR069=1
			return 0 ;;

		Device.Time.LocalTimeZoneName)
			dm_system_sections
			[ -n "$DM_SYS_SEC" ] || { dm_set_fail 9002; return 1; }
			batch_set system "$DM_SYS_SEC" zonename "$val"
			return 0 ;;
		Device.Time.LocalTimeZone)
			# Convert +HH:MM to POSIX TZ UTC-HH:MM (sign inverted).
			local sign="${val%"${val#?}"}" hm="${val#?}"
			case "$val" in
				[+-][0-9][0-9]:[0-9][0-9]) ;;
				*) dm_set_fail 9007; return 1 ;;
			esac
			local isign="+"
			[ "$sign" = "+" ] && isign="-"
			hm=${hm#0}
			hm=${hm#0}
			[ -n "$hm" ] || hm="0"
			dm_system_sections
			[ -n "$DM_SYS_SEC" ] || { dm_set_fail 9002; return 1; }
			batch_set system "$DM_SYS_SEC" timezone "UTC${isign}${hm}"
			return 0 ;;

		Device.DHCPv4.Server.Pool.*)
			rest=${path#Device.DHCPv4.Server.Pool.}
			idx=${rest%%.*}; sub=${rest#*.}
			[ "$sub" != "$rest" ] || { dm_set_fail 9007; return 1; }
			case "$sub" in
				StaticAddress.*)
					fld2=${sub#StaticAddress.}; local si=${fld2%%.*}; local sf=${fld2#*.}
					dm_uci_preload dhcp
					dm_lanpool_index
					[ "$idx" -eq "$DM_LANPOOL_IDX" ] || { dm_set_fail 9005; return 1; }
					dm_static_sec "$si" || { dm_set_fail 9005; return 1; }
					sec="$DM_STATIC_SEC"
					case "$sf" in
						MACAddress)
							local m="$val"
							case "$m" in
								??:??:??:??:??:??) ;;
								*) dm_set_fail 9007; return 1 ;;
							esac
							[ "$(printf '%s' "$m" | tr -d '0-9a-fA-F:')" = "" ] || { dm_set_fail 9007; return 1; }
							batch_set dhcp "$sec" mac "$m" ;;
						IPAddress)
							dm_ip2int "$val" || { dm_set_fail 9007; return 1; }
							batch_set dhcp "$sec" ip "$val" ;;
						HostName) batch_set dhcp "$sec" name "$val" ;;
						*) dm_set_fail 9008; return 1 ;;
					esac
					return 0 ;;
				Enable)
					dm_pool_sec "$idx" || { dm_set_fail 9005; return 1; }
					sec="$DM_POOL_SEC"
					dm_norm_bool "$val" || { dm_set_fail 9007; return 1; }
					if [ "$DM_NORM" = "1" ]; then batch_set dhcp "$sec" ignore "0"; else batch_set dhcp "$sec" ignore "1"; fi
					return 0 ;;
				LeaseTime)
					dm_pool_sec "$idx" || { dm_set_fail 9005; return 1; }
					sec="$DM_POOL_SEC"
					case "$val" in ''|*[!0-9]*) dm_set_fail 9007; return 1 ;; esac
					if [ "$val" = "4294967295" ]; then
						batch_set dhcp "$sec" leasetime "infinite"
					elif [ "$val" -lt 60 ] 2>/dev/null; then
						dm_set_fail 9007; return 1
					else
						batch_set dhcp "$sec" leasetime "${val}s"
					fi
					return 0 ;;
				MinAddress|MaxAddress)
					dm_pool_sec "$idx" || { dm_set_fail 9005; return 1; }
					sec="$DM_POOL_SEC"
					dm_pool_bounds "$idx"
					[ -n "$DM_POOL_NETBASE" ] || { dm_set_fail 9002; return 1; }
					local defmin="$DM_MIN_ADDR" defmax="$DM_MAX_ADDR"
					local effmin="$defmin" effmax="$defmax"
					if [ "$sub" = "MinAddress" ]; then
						effmin="$val"
						if dm_pending_get "Device.DHCPv4.Server.Pool.$idx.MaxAddress"; then effmax="$DM_PEND_VAL"; fi
					else
						effmax="$val"
						if dm_pending_get "Device.DHCPv4.Server.Pool.$idx.MinAddress"; then effmin="$DM_PEND_VAL"; fi
					fi
					dm_ip2int "$effmin" || { dm_set_fail 9007; return 1; }
					local minint=$IP_INT
					dm_ip2int "$effmax" || { dm_set_fail 9007; return 1; }
					local maxint=$IP_INT
					dm_prefix2mask "$DM_POOL_PLEN" || { dm_set_fail 9002; return 1; }
					dm_ip2int "$MASK_STR" || { dm_set_fail 9002; return 1; }
					local maskint=$IP_INT
					local bc=$(( DM_POOL_NETBASE + (0xFFFFFFFF - maskint) ))
					if [ "$minint" -lt "$DM_POOL_NETBASE" ] || [ "$maxint" -gt "$((bc - 1))" ] || [ "$maxint" -lt "$minint" ]; then
						dm_set_fail 9007; return 1
					fi
					local start=$((minint - DM_POOL_NETBASE))
					local limit=$((maxint - minint + 1))
					batch_set dhcp "$sec" start "$start"
					batch_set dhcp "$sec" limit "$limit"
					return 0 ;;
				*) dm_set_fail 9008; return 1 ;;
			esac ;;

		Device.NAT.PortMapping.*)
			dm_uci_preload firewall
			rest=${path#Device.NAT.PortMapping.}
			idx=${rest%%.*}; fld=${rest#*.}
			[ "$fld" != "$rest" ] || { dm_set_fail 9007; return 1; }
			dm_portmap_sec "$idx" || { dm_set_fail 9005; return 1; }
			sec="$DM_PORTMAP_SEC"
			case "$fld" in
				Enable)
					dm_norm_bool "$val" || { dm_set_fail 9007; return 1; }
					batch_set firewall "$sec" enabled "$DM_NORM" ;;
				Description) batch_set firewall "$sec" name "$val" ;;
				Protocol)
					local p
					p=$(printf '%s' "$val" | tr 'a-z' 'A-Z' | tr ',' ' ')
					case " $p " in
						*" TCP "*|*" UDP "*) ;;
						*) dm_set_fail 9007; return 1 ;;
					esac
					case "$p" in *[!A-Z\ ]*) dm_set_fail 9007; return 1 ;; esac
					p=$(printf '%s' "$p" | tr 'A-Z' 'a-z' | tr -s ' ')
					batch_set firewall "$sec" proto "$p" ;;
				ExternalPort|ExternalPortEndRange)
					local start="$val" end="" cur_start cur_end
					dm_cfg_var firewall "$sec" src_dport; cur_start="${DM_CFG%-*}"; cur_end="${DM_CFG#*-}"
					[ -n "$cur_start" ] || cur_start=0
					if [ "$DM_CFG" = "$cur_start" ]; then cur_end="$cur_start"; fi
					if dm_pending_get "Device.NAT.PortMapping.$idx.ExternalPort"; then start="$DM_PEND_VAL"; elif [ "$fld" != "ExternalPort" ]; then start="$cur_start"; fi
					if dm_pending_get "Device.NAT.PortMapping.$idx.ExternalPortEndRange"; then end="$DM_PEND_VAL"; elif [ "$fld" != "ExternalPortEndRange" ]; then end="$cur_end"; fi
					[ -n "$end" ] || end="$start"
					case "$start$end" in ''|*[!0-9]*) dm_set_fail 9007; return 1 ;; esac
					if [ "$start" -lt 1 ] || [ "$start" -gt 65535 ] || [ "$end" -lt "$start" ] || [ "$end" -gt 65535 ]; then
						dm_set_fail 9007; return 1
					fi
					if [ "$end" -gt "$start" ]; then batch_set firewall "$sec" src_dport "${start}-${end}"
					else batch_set firewall "$sec" src_dport "$start"; fi ;;
				InternalPort)
					case "$val" in ''|*[!0-9]*) dm_set_fail 9007; return 1 ;; esac
					[ "$val" -ge 0 ] && [ "$val" -le 65535 ] || { dm_set_fail 9007; return 1; }
					batch_set firewall "$sec" dest_port "$val" ;;
				InternalClient)
					dm_ip2int "$val" || { dm_set_fail 9007; return 1; }
					batch_set firewall "$sec" dest_ip "$val" ;;
				RemoteHost)
					if [ -z "$val" ]; then batch_delete firewall "$sec" src_ip
					else dm_ip2int "$val" || { dm_set_fail 9007; return 1; }; batch_set firewall "$sec" src_ip "$val"; fi ;;
				*) dm_set_fail 9008; return 1 ;;
			esac
			return 0 ;;

		Device.WiFi.Radio.*)
			dm_wifi_preload
			rest=${path#Device.WiFi.Radio.}
			idx=${rest%%.*}; fld=${rest#*.}
			[ "$fld" != "$rest" ] || { dm_set_fail 9007; return 1; }
			dm_wifi_rad_field "$idx" sec; sec="$DM_V"
			[ -n "$sec" ] || { dm_set_fail 9005; return 1; }
			case "$fld" in
				Enable)
					dm_norm_bool "$val" || { dm_set_fail 9007; return 1; }
					if [ "$DM_NORM" = "1" ]; then batch_set wireless "$sec" disabled "0"; else batch_set wireless "$sec" disabled "1"; fi ;;
				Channel)
					case "$val" in ''|*[!0-9]*) dm_set_fail 9007; return 1 ;; esac
					[ "$val" -ge 1 ] && [ "$val" -le 233 ] || { dm_set_fail 9007; return 1; }
					batch_set wireless "$sec" channel "$val" ;;
				AutoChannelEnable)
					dm_norm_bool "$val" || { dm_set_fail 9007; return 1; }
					if [ "$DM_NORM" = "1" ]; then
						batch_set wireless "$sec" channel "auto"
					else
						dm_wifi_rad_field "$idx" channel
						case "$DM_V" in ''|auto|AUTO)
							dm_wifi_rad_channel "$idx"
							local ch="$DM_CH"; [ "$ch" -gt 0 ] 2>/dev/null || ch=36
							batch_set wireless "$sec" channel "$ch" ;;
						esac
					fi ;;
				OperatingChannelBandwidth)
					local bw=""
					case "$val" in 20MHz|20) bw=20 ;; 40MHz|40) bw=40 ;; 80MHz|80) bw=80 ;; 160MHz|160) bw=160 ;; 320MHz|320) bw=320 ;; *) dm_set_fail 9007; return 1 ;; esac
					dm_wifi_rad_field "$idx" htmode; local hm="$DM_V" prefix="HT"
					case "$hm" in VHT*) prefix="VHT" ;; HE*) prefix="HE" ;; EHT*) prefix="EHT" ;; esac
					local freq=""; dm_wifi_rad_field "$idx" freq; freq="$DM_V"
					if [ "$bw" -gt 40 ]; then
						if [ "$freq" = "2.4GHz" ]; then dm_set_fail 9007; return 1; fi
						case "$prefix" in HT) prefix="VHT" ;; esac
					else
						case "$prefix" in VHT|HE|EHT) [ "$bw" -eq 20 ] && prefix="HT" ;; esac
					fi
					batch_set wireless "$sec" htmode "${prefix}${bw}" ;;
				CountryCode)
					case "$val" in [A-Z][A-Z]) ;; *) dm_set_fail 9007; return 1 ;; esac
					batch_set wireless "$sec" country "$val" ;;
				TransmitPower)
					case "$val" in ''|*[!0-9]*) dm_set_fail 9007; return 1 ;; esac
					batch_set wireless "$sec" txpower "$val" ;;
				*) dm_set_fail 9008; return 1 ;;
			esac
			return 0 ;;

		Device.WiFi.SSID.*)
			dm_wifi_preload
			rest=${path#Device.WiFi.SSID.}
			idx=${rest%%.*}; fld=${rest#*.}
			[ "$fld" != "$rest" ] || { dm_set_fail 9007; return 1; }
			dm_wifi_iface_field "$idx" sec; sec="$DM_V"
			[ -n "$sec" ] || { dm_set_fail 9005; return 1; }
			case "$fld" in
				Enable)
					dm_norm_bool "$val" || { dm_set_fail 9007; return 1; }
					if [ "$DM_NORM" = "1" ]; then batch_set wireless "$sec" disabled "0"; else batch_set wireless "$sec" disabled "1"; fi ;;
				SSID)
					[ "${#val}" -le 32 ] || { dm_set_fail 9007; return 1; }
					batch_set wireless "$sec" ssid "$val" ;;
				*) dm_set_fail 9008; return 1 ;;
			esac
			return 0 ;;

		Device.WiFi.AccessPoint.*)
			dm_wifi_preload
			rest=${path#Device.WiFi.AccessPoint.}
			idx=${rest%%.*}; sub=${rest#*.}
			dm_wifi_iface_field "$idx" sec; sec="$DM_V"
			[ -n "$sec" ] || { dm_set_fail 9005; return 1; }
			case "$sub" in
				Enable)
					dm_norm_bool "$val" || { dm_set_fail 9007; return 1; }
					if [ "$DM_NORM" = "1" ]; then batch_set wireless "$sec" disabled "0"; else batch_set wireless "$sec" disabled "1"; fi ;;
				SSIDAdvertisementEnabled)
					dm_norm_bool "$val" || { dm_set_fail 9007; return 1; }
					if [ "$DM_NORM" = "0" ]; then batch_set wireless "$sec" hidden "1"; else batch_set wireless "$sec" hidden "0"; fi ;;
				Security.ModeEnabled)
					dm_wifi_enc_from_mode "$val" || { dm_set_fail 9007; return 1; }
					batch_set wireless "$sec" encryption "$DM_ENC" ;;
				Security.KeyPassphrase)
					[ "${#val}" -le 64 ] || { dm_set_fail 9007; return 1; }
					batch_set wireless "$sec" key "$val"
					if ! dm_pending_get "Device.WiFi.AccessPoint.$idx.Security.ModeEnabled"; then
						dm_wifi_iface_field "$idx" encryption
						case "$DM_V" in none|"") batch_set wireless "$sec" encryption "psk2" ;; esac
					fi ;;
				Security.WEPKey)
					batch_set wireless "$sec" key "$val"
					if ! dm_pending_get "Device.WiFi.AccessPoint.$idx.Security.ModeEnabled"; then
						dm_wifi_iface_field "$idx" encryption
						case "$DM_V" in none|"") batch_set wireless "$sec" encryption "wep-open" ;; esac
					fi ;;
				*) dm_set_fail 9008; return 1 ;;
			esac
			return 0 ;;

		Device._wlan.*)
			dm_wifi_preload
			rest=${path#Device._wlan.}
			idx=${rest%%.*}; fld=${rest#*.}
			[ "$fld" != "$rest" ] || { dm_set_fail 9007; return 1; }
			dm_wifi_iface_field "$idx" sec; sec="$DM_V"
			[ -n "$sec" ] || { dm_set_fail 9005; return 1; }
			dm_wifi_iface_field "$idx" radio_sec; local rsec="$DM_V"
			dm_wifi_iface_field "$idx" radio_idx; local ridx="$DM_V"
			case "$fld" in
				Enable)
					dm_norm_bool "$val" || { dm_set_fail 9007; return 1; }
					if [ "$DM_NORM" = "1" ]; then batch_set wireless "$sec" disabled "0"; else batch_set wireless "$sec" disabled "1"; fi ;;
				SSID)
					[ "${#val}" -le 32 ] || { dm_set_fail 9007; return 1; }
					batch_set wireless "$sec" ssid "$val" ;;
				Channel)
					case "$val" in ''|*[!0-9]*) dm_set_fail 9007; return 1 ;; esac
					[ "$val" -ge 1 ] && [ "$val" -le 233 ] || { dm_set_fail 9007; return 1; }
					[ -n "$rsec" ] || { dm_set_fail 9002; return 1; }
					batch_set wireless "$rsec" channel "$val" ;;
				AutoChannelEnable)
					dm_norm_bool "$val" || { dm_set_fail 9007; return 1; }
					[ -n "$rsec" ] || { dm_set_fail 9002; return 1; }
					if [ "$DM_NORM" = "1" ]; then batch_set wireless "$rsec" channel "auto"
					else
						dm_wifi_rad_field "$ridx" channel
						case "$DM_V" in ''|auto|AUTO) dm_wifi_rad_channel "$ridx"; local ch="$DM_CH"; [ "$ch" -gt 0 ] 2>/dev/null || ch=36; batch_set wireless "$rsec" channel "$ch" ;; esac
					fi ;;
				RadioEnabled)
					dm_norm_bool "$val" || { dm_set_fail 9007; return 1; }
					[ -n "$rsec" ] || { dm_set_fail 9002; return 1; }
					if [ "$DM_NORM" = "1" ]; then batch_set wireless "$rsec" disabled "0"; else batch_set wireless "$rsec" disabled "1"; fi ;;
				SSIDAdvertisementEnabled)
					dm_norm_bool "$val" || { dm_set_fail 9007; return 1; }
					if [ "$DM_NORM" = "0" ]; then batch_set wireless "$sec" hidden "1"; else batch_set wireless "$sec" hidden "0"; fi ;;
				BeaconType)
					dm_wifi_enc_from_beacon "$val" || { dm_set_fail 9007; return 1; }
					batch_set wireless "$sec" encryption "$DM_ENC" ;;
				PreSharedKey.1.KeyPassphrase|PreSharedKey.1.PreSharedKey)
					[ "${#val}" -le 64 ] || { dm_set_fail 9007; return 1; }
					batch_set wireless "$sec" key "$val"
					if ! dm_pending_get "Device._wlan.$idx.BeaconType"; then
						dm_wifi_iface_field "$idx" encryption
						case "$DM_V" in none|"") batch_set wireless "$sec" encryption "psk2" ;; esac
					fi ;;
				*) dm_set_fail 9008; return 1 ;;
			esac
			return 0 ;;

		Device.IPPingDiagnostics.*|Device.TraceRouteDiagnostics.*|Device.DownloadDiagnostics.*|Device.UploadDiagnostics.*|Device.NSLookupDiagnostics.*)
			diag_apply_set "$path" "$val"
			return $? ;;
		*)
			dm_set_fail 9008
			return 1 ;;
	esac
}

# Apply all pending SetParameterValues. Sets DM_APPLY_FAULT / DM_APPLY_FAULT_PARAM.
dm_apply_sets() {
	local seq="$PENDING_DIR/set_seq" n=1 last=0 p v rc req
	DM_APPLY_FAULT=""
	DM_APPLY_FAULT_PARAM=""
	[ -f "$seq" ] || { json_out_status 1; return 0; }
	IFS= read -r last < "$seq" 2>/dev/null || last=0
	case "$last" in ''|*[!0-9]*) last=0 ;; esac
	if [ "$last" -lt 1 ]; then json_out_status 1; return 0; fi
	batch_begin
	while [ "$n" -le "$last" ]; do
		p=""; v=""; req=""
		[ -f "$PENDING_DIR/set_${n}.path" ] && IFS= read -r p < "$PENDING_DIR/set_${n}.path"
		[ -f "$PENDING_DIR/set_${n}.req" ] && IFS= read -r req < "$PENDING_DIR/set_${n}.req"
		[ -f "$PENDING_DIR/set_${n}.val" ] && IFS= read -r v < "$PENDING_DIR/set_${n}.val" 2>/dev/null
		if ! dm_apply_set_canon "$p" "$v"; then
			DM_APPLY_FAULT="${DM_SET_FAULT:-9007}"
			DM_APPLY_FAULT_PARAM="$req"
			break
		fi
		n=$((n + 1))
	done
	if [ -n "$DM_APPLY_FAULT" ]; then
		# Discard batch
		: > "$BATCH_FILE"
		dm_stage_clear
		json_out_fault "$DM_APPLY_FAULT_PARAM" "$DM_APPLY_FAULT"
		return 1
	fi
	local werr=0
	batch_commit_run || werr=1
	# Launch diagnostics requested in this batch
	local dk
	for dk in $DIAG_LAUNCH_LIST; do
		diag_launch "$dk"
	done
	[ -n "$DIAG_LAUNCH_LIST" ] && dm_tree_invalidate
	dm_stage_clear
	if [ "$werr" = "1" ]; then
		json_out_fault "$DM_APPLY_FAULT_PARAM" "9002"
		return 1
	fi
	if [ "$BATCH_TRIGGER_TR069" = "1" ]; then
		json_out_status 1 "" 1
	else
		json_out_status 1
	fi
	return 0
}

# Apply staged notification attributes.
dm_apply_notifications() {
	local seq="$PENDING_DIR/notif_seq" n=1 last=0 p v line n0 p0
	local newf="$PENDING_DIR/notifications.new" staged="$PENDING_DIR/notif.staged"
	[ -f "$seq" ] || { json_out_status 1; return 0; }
	IFS= read -r last < "$seq" 2>/dev/null || last=0
	case "$last" in ''|*[!0-9]*) last=0 ;; esac
	: > "$staged"
	while [ "$n" -le "$last" ]; do
		p=""; v=""
		[ -f "$PENDING_DIR/notif_${n}.path" ] && IFS= read -r p < "$PENDING_DIR/notif_${n}.path"
		[ -f "$PENDING_DIR/notif_${n}.val" ] && IFS= read -r v < "$PENDING_DIR/notif_${n}.val"
		if [ -n "$p" ]; then printf '%s|%s\n' "$p" "$v" >> "$staged"; fi
		n=$((n + 1))
	done
	: > "$newf"
	if [ -r "$TR069_NOTIFY_FILE" ]; then
		while IFS= read -r line; do
			case "$line" in ''|'#'*) printf '%s\n' "$line" >> "$newf"; continue ;; esac
			p0=${line#* }
			[ -n "$p0" ] || continue
			local over=0 sp sv
			while IFS='|' read -r sp sv; do
				[ "$sp" = "$p0" ] && { over=1; break; }
			done < "$staged"
			[ "$over" = "1" ] || printf '%s\n' "$line" >> "$newf"
		done < "$TR069_NOTIFY_FILE"
	fi
	while IFS='|' read -r sp sv; do
		[ -n "$sp" ] || continue
		[ "$sv" = "0" ] && continue
		printf '%s %s\n' "$sv" "$sp" >> "$newf"
	done < "$staged"
	mkdir -p "$TR069_STATE_DIR" 2>/dev/null
	cp "$newf" "$TR069_NOTIFY_FILE" 2>/dev/null || cat "$newf" > "$TR069_NOTIFY_FILE"
	dm_notify_baseline_clear
	rm -f "$PENDING_DIR/notif_seq" 2>/dev/null
	json_out_status 1
	return 0
}

# ---------------------------------------------------------------------------
# AddObject / DeleteObject
# ---------------------------------------------------------------------------

dm_ucinew_name() { # pkg sec type -> DM_NEWSEC (tr069_N free)
	local pkg="$1" type="$2" i=1 n
	while :; do
		n="tr069_$i"
		if ! dm_tree_has_section "$pkg" "$type" "$n"; then DM_NEWSEC="$n"; return 0; fi
		i=$((i + 1))
	done
}

dm_tree_has_section() { # pkg type name
	local f="$DM_CACHE/uci_$1/sec_$2" line
	[ -f "$f" ] || return 1
	while IFS= read -r line; do
		[ "$line" = "$3" ] && return 0
	done < "$f"
	return 1
}

handle_add() {
	local path="$1" canon="" rest pool si fld
	dm_preload_base
	if [ "${path#InternetGatewayDevice.}" != "$path" ]; then
		dm_098_to_canon "$path" || { json_out_fault "" "9005"; return 0; }
		canon="$DM_CANON"
	else
		canon="$path"
	fi
	case "$canon" in
		Device.NAT.PortMapping.|Device.NAT.PortMapping)
			dm_uci_preload firewall
			dm_portmap_count
			local oldn="$DM_PORTMAP_COUNT"
			local i=1 nsec
			while :; do
				nsec="tr069_$i"
				if ! dm_tree_has_section firewall redirect "$nsec"; then break; fi
				i=$((i + 1))
			done
			batch_begin
			batch_cmd "set firewall.${nsec}=redirect"
			batch_pkg firewall
			batch_set firewall "$nsec" target "DNAT"
			batch_set firewall "$nsec" src "wan"
			batch_set firewall "$nsec" dest "lan"
			batch_set firewall "$nsec" proto "tcp"
			batch_set firewall "$nsec" enabled "1"
			if ! batch_commit_run; then json_out_fault "" "9002"; return 0; fi
			json_out_status 1 "$((oldn + 1))"
			return 0 ;;
		Device.DHCPv4.Server.Pool.*.StaticAddress.|Device.DHCPv4.Server.Pool.*.StaticAddress)
			dm_uci_preload dhcp
			rest=${canon#Device.DHCPv4.Server.Pool.}
			pool=${rest%%.*}
			case "$pool" in ''|*[!0-9]*) json_out_fault "" "9005"; return 0 ;; esac
			dm_pool_sec "$pool" || { json_out_fault "" "9005"; return 0; }
			dm_static_count
			local oldn="$DM_STATIC_COUNT"
			local i=1 nsec
			while :; do
				nsec="tr069_$i"
				if ! dm_tree_has_section dhcp host "$nsec"; then break; fi
				i=$((i + 1))
			done
			batch_begin
			batch_cmd "set dhcp.${nsec}=host"
			batch_pkg dhcp
			if ! batch_commit_run; then json_out_fault "" "9002"; return 0; fi
			json_out_status 1 "$((oldn + 1))"
			return 0 ;;
		*)
			json_out_fault "" "9005"; return 0 ;;
	esac
}

handle_delete() {
	local path="$1" canon="" rest idx fld2 fld
	dm_preload_base
	if [ "${path#InternetGatewayDevice.}" != "$path" ]; then
		dm_098_to_canon "$path" || { json_out_fault "" "9005"; return 0; }
		canon="$DM_CANON"
	else
		canon="$path"
	fi
	case "$canon" in
		Device.NAT.PortMapping.*.)
			dm_uci_preload firewall
			rest=${canon#Device.NAT.PortMapping.}
			idx=${rest%.}
			dm_portmap_sec "$idx" || { json_out_fault "" "9002"; return 0; }
			batch_begin
			printf 'delete firewall.%s\n' "$DM_PORTMAP_SEC" >> "$BATCH_FILE"
			batch_pkg firewall
			if ! batch_commit_run; then json_out_fault "" "9002"; return 0; fi
			json_out_status 1
			return 0 ;;
		Device.DHCPv4.Server.Pool.*.StaticAddress.*.)
			dm_uci_preload dhcp
			rest=${canon#Device.DHCPv4.Server.Pool.}
			fld=${rest%%.*}
			fld2=${rest#*.}
			idx=${fld2#StaticAddress.}; idx=${idx%.}
			dm_static_sec "$idx" || { json_out_fault "" "9005"; return 0; }
			batch_begin
			printf 'delete dhcp.%s\n' "$DM_STATIC_SEC" >> "$BATCH_FILE"
			batch_pkg dhcp
			if ! batch_commit_run; then json_out_fault "" "9002"; return 0; fi
			json_out_status 1
			return 0 ;;
		*)
			json_out_fault "" "9005"; return 0 ;;
	esac
}

# ---------------------------------------------------------------------------
# Firmware download / upload / reboot / factory reset
# ---------------------------------------------------------------------------

handle_download() {
	local url="$1" file_type="$2" file_size="$3" user_name="$4" password="$5"
	local out="$TR069_DOWNLOAD_DIR/firmware.bin" res rc=0 http_code size
	dm_uci_preload tr069
	dm_cfg_var tr069 local allow_firmware_upgrade; dm_bool_to_int "${DM_CFG:-0}"
	if [ "$DM_BOOL" != "1" ]; then
		dm_log "firmware download refused: allow_firmware_upgrade=0 (url=$url)"
		json_out_fault "" "9003"; return 0
	fi
	if [ "$file_type" != "1 Firmware Upgrade Image" ]; then
		dm_log "firmware download refused: unsupported FileType '$file_type'"
		json_out_fault "" "9003"; return 0
	fi
	case "$url" in
		http://?*|https://?*) ;;
		*) json_out_fault "" "9013"; return 0 ;;
	esac
	mkdir -p "$TR069_DOWNLOAD_DIR"
	rm -f "$out"
	set -- -fsS -L --proto "=http,https" --proto-redir "=http,https" \
		--connect-timeout 15 --max-time 900 --max-redirs 3 \
		--max-filesize 67108864 -o "$out" -w '%{http_code} %{size_download}'
	if [ -n "$user_name" ] || [ -n "$password" ]; then
		set -- "$@" -u "${user_name}:${password}"
	fi
	set -- "$@" "$url"
	res=$( "$TR069_CURL" "$@" 2>"$TR069_RUN_DIR/download.err" ) || rc=$?
	http_code=${res%% *}
	size=${res#* }
	case "$rc" in
		0) ;;
		6|7) json_out_fault "" "9015"; return 0 ;;
		28) json_out_fault "" "9017"; return 0 ;;
		63) json_out_fault "" "9018"; return 0 ;;
		22)
			case "$http_code" in
				401|403) json_out_fault "" "9012" ;;
				404|410) json_out_fault "" "9016" ;;
				*) json_out_fault "" "9010" ;;
			esac
			return 0 ;;
		*) json_out_fault "" "9017"; return 0 ;;
	esac
	case "$http_code" in
		2[0-9][0-9]) ;;
		401|403) json_out_fault "" "9012"; return 0 ;;
		404|410) json_out_fault "" "9016"; return 0 ;;
		*) json_out_fault "" "9010"; return 0 ;;
	esac
	[ -s "$out" ] || { json_out_fault "" "9018"; return 0; }
	case "$size" in ''|*[!0-9]*) size=0 ;; esac
	if [ "$size" -le 0 ]; then json_out_fault "" "9018"; return 0; fi
	case "$file_size" in
		''|0) ;;
		*[!0-9]*) ;;
		*)
			if [ "$size" != "$file_size" ]; then
				dm_log "firmware size mismatch: expected $file_size got $size"
				json_out_fault "" "9018"; return 0
			fi ;;
	esac
	dm_cfg_var tr069 local firmware_sha256
	if [ -n "$DM_CFG" ]; then
		local actual
		actual=$("$TR069_SHA256SUM" "$out" 2>/dev/null | cut -d' ' -f1)
		if [ "$actual" != "$DM_CFG" ]; then
			dm_log "firmware sha256 mismatch"
			json_out_fault "" "9018"; return 0
		fi
	fi
	# Strict platform/image validation (X2000T container+seal via platform.sh,
	# generic OpenWrt via validate_firmware_image/fwtool).
	if ! "$TR069_SYSUPGRADE" -T "$out" > "$TR069_RUN_DIR/download-validate.log" 2>&1; then
		dm_log "firmware image validation failed: $(tail -n 3 "$TR069_RUN_DIR/download-validate.log" 2>/dev/null | tr '\n' ' ')"
		json_out_fault "" "9018"; return 0
	fi
	dm_log "firmware downloaded and validated: $out ($size bytes)"
	json_out_status 1
}

handle_apply_download() {
	local img="$TR069_DOWNLOAD_DIR/firmware.bin" keep=1 rc=0
	dm_uci_preload tr069
	dm_cfg_var tr069 local firmware_keep_config; dm_bool_to_int "${DM_CFG:-1}"
	keep="$DM_BOOL"
	dm_cfg_var tr069 local allow_firmware_upgrade; dm_bool_to_int "${DM_CFG:-0}"
	if [ "$DM_BOOL" != "1" ]; then
		json_out_fault "" "9003"; return 0
	fi
	if [ ! -s "$img" ]; then
		json_out_fault "" "9010"; return 0
	fi
	if ! "$TR069_SYSUPGRADE" -T "$img" > "$TR069_RUN_DIR/download-validate.log" 2>&1; then
		json_out_fault "" "9018"; return 0
	fi
	dm_log "starting firmware upgrade (keep_config=$keep)"
	# Run sysupgrade synchronously while easycwmpd waits for our response. On a
	# successful flash the platform reboots (killing this process) before we
	# return, so procd never respawns the daemon to report TransferComplete too
	# early. If sysupgrade fails we report a fault and the daemon stays alive to
	# send TransferComplete with the fault code.
	local rc=0 wait_secs="${TR069_UPGRADE_WAIT:-120}"
	if [ "$keep" = "1" ]; then
		"$TR069_SYSUPGRADE" "$img" > "$TR069_RUN_DIR/upgrade.log" 2>&1 || rc=$?
	else
		"$TR069_SYSUPGRADE" -n "$img" > "$TR069_RUN_DIR/upgrade.log" 2>&1 || rc=$?
	fi
	# sysupgrade stage 1 prints "Commencing upgrade. Closing all shell sessions."
	# and hands off to stage 2/upgraded, which replaces procd and reboots. The
	# ubus call then reports "Connection failed" and the CLI exits non-zero
	# (observed rc=10) even though the upgrade succeeded. Treat that marker
	# (or a signal kill >=128) as stage2 takeover and block here until stage 2
	# kills us/reboots; never emit a fault on this path, otherwise we would
	# overwrite the pending TransferComplete result with a bogus fault 9010.
	# TR069_UPGRADE_WAIT=0 is only for host unit tests (return status without
	# a real reboot).
	case "$wait_secs" in ''|*[!0-9]*) wait_secs=120 ;; esac
	case "$rc" in
		0)
			if [ "$wait_secs" = "0" ]; then json_out_status 1; return 0; fi
			dm_log "sysupgrade stage1 returned 0; waiting for stage2/reboot"
			exec sleep 600 ;;
		*)
			if grep -q 'Commencing upgrade' "$TR069_RUN_DIR/upgrade.log" 2>/dev/null ||
			   [ "$rc" -ge 128 ] 2>/dev/null; then
				dm_log "sysupgrade stage2 takeover (rc=$rc); waiting for reboot"
				if [ "$wait_secs" = "0" ]; then json_out_status 1; return 0; fi
				exec sleep 600
			fi
			dm_log "sysupgrade failed (rc=$rc): $(tail -n 3 "$TR069_RUN_DIR/upgrade.log" 2>/dev/null | tr '\n' ' ')"
			json_out_fault "" "9010"
			return 0 ;;
	esac
}

handle_upload() {
	local url="$1" file_type="$2" user_name="$3" password="$4"
	local file="$TR069_DOWNLOAD_DIR/config-backup.tar.gz" res rc=0 http_code
	case "$url" in
		http://?*|https://?*) ;;
		*) json_out_fault "" "9013"; return 0 ;;
	esac
	case "$file_type" in
		"1 Vendor Configuration File"|"2 Vendor Log File") ;;
		*) json_out_fault "" "9003"; return 0 ;;
	esac
	mkdir -p "$TR069_DOWNLOAD_DIR"
	rm -f "$file"
	if [ "$file_type" = "1 Vendor Configuration File" ]; then
		if ! "$TR069_SYSUPGRADE" -b "$file" >/dev/null 2>&1 || [ ! -s "$file" ]; then
			json_out_fault "" "9011"; return 0
		fi
	else
		# Vendor log file: recent TR-069 related syslog lines
		if command -v logread >/dev/null 2>&1; then
			logread 2>/dev/null | grep -E 'tr069|easycwmp' > "$file" || true
		fi
		[ -s "$file" ] || printf 'no tr069 log entries\n' > "$file"
	fi
	set -- -fsS --proto "=http,https" --connect-timeout 15 --max-time 120 \
		-T "$file" -w '%{http_code}'
	if [ -n "$user_name" ] || [ -n "$password" ]; then
		set -- "$@" -u "${user_name}:${password}"
	fi
	set -- "$@" "$url"
	res=$( "$TR069_CURL" "$@" 2>"$TR069_RUN_DIR/upload.err" ) || rc=$?
	http_code="$res"
	case "$rc" in
		0) ;;
		6|7) json_out_fault "" "9015"; return 0 ;;
		26|55|18) json_out_fault "" "9011"; return 0 ;;
		22)
			case "$http_code" in
				401|403) json_out_fault "" "9012" ;;
				404|410) json_out_fault "" "9016" ;;
				*) json_out_fault "" "9011" ;;
			esac
			return 0 ;;
		*) json_out_fault "" "9011"; return 0 ;;
	esac
	case "$http_code" in
		2[0-9][0-9]) json_out_status 1 ;;
		401|403) json_out_fault "" "9012" ;;
		404|410) json_out_fault "" "9016" ;;
		*) json_out_fault "" "9011" ;;
	esac
}

handle_reboot() {
	( sleep 1; sync; "$TR069_REBOOT" ) </dev/null >/dev/null 2>&1 &
	json_out_status 1
}

handle_factory_reset() {
	(
		sleep 1
		sync
		if command -v "$TR069_FIRSTBOOT" >/dev/null 2>&1; then
			"$TR069_FIRSTBOOT" -y >/dev/null 2>&1
		elif command -v jffs2reset >/dev/null 2>&1; then
			jffs2reset -y >/dev/null 2>&1
		fi
		"$TR069_REBOOT"
	) </dev/null >/dev/null 2>&1 &
	json_out_status 1
}
