#!/bin/sh
# Shared helpers and runtime caches for tr069-datamodel.

TR069_PROMPT="easycwmp>"
DM_CACHE=""
PENDING_DIR=""
DM_QUERY_PREFIX=""
DM_QUERY_NL=""
DM_SKIP_IW=0
DM_SKIP_ASSOC=0

# True when the current GetParameterNames request is at or below path.
dm_q_under() {
	local q="${DM_QUERY_PREFIX:-}" p="$1"
	[ -n "$q" ] || return 1
	q=${q%.}; p=${p%.}
	[ "$q" = "$p" ] && return 0
	case "$q" in "$p".*) return 0 ;; esac
	return 1
}

# True when the current GetParameterNames request overlaps path (ancestor or descendant).
dm_q_overlap() {
	local q="${DM_QUERY_PREFIX:-}" p="$1"
	[ -n "$q" ] || return 0
	q=${q%.}; p=${p%.}
	[ "$q" = "$p" ] && return 0
	case "$q" in "$p".*) return 0 ;; esac
	case "$p" in "$q".*) return 0 ;; esac
	return 1
}

dm_setup_dirs() {
	mkdir -p "$TR069_RUN_DIR" "$TR069_STATE_DIR" "$TR069_RUN_DIR/diag" \
		"$TR069_RUN_DIR/notify_base" 2>/dev/null
	DM_CACHE="$TR069_RUN_DIR/cache.$$"
	PENDING_DIR="$TR069_RUN_DIR/pending.$$"
	rm -rf "$DM_CACHE" "$PENDING_DIR"
	mkdir -p "$DM_CACHE" "$PENDING_DIR"
}

dm_cleanup() {
	[ -n "$DM_CACHE" ] && rm -rf "$DM_CACHE"
	[ -n "$PENDING_DIR" ] && rm -rf "$PENDING_DIR"
}

dm_log() {
	command -v logger >/dev/null 2>&1 && logger -t tr069 "$*" 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# JSON output helpers (avoid forks for ordinary values)
# ---------------------------------------------------------------------------

# Sets DM_ESC to a JSON string without surrounding quotes.
dm_json_escape() {
	local s="$1"
	case "$s" in
		*[\\\"]*|*[[:cntrl:]]*)
			DM_ESC=$(printf '%s' "$s" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' \
				-e 's/	/\\t/g' -e 's/\r/\\r/g' | tr '\n' ' ')
			;;
		*)
			DM_ESC="$s"
			;;
	esac
}

dm_json_str() {
	dm_json_escape "$1"
	printf '"%s"' "$DM_ESC"
}

json_out_param_value() {
	dm_json_escape "$1"; local n="$DM_ESC"
	dm_json_escape "$2"; local v="$DM_ESC"
	dm_json_escape "${3:-xsd:string}"; local t="$DM_ESC"
	printf '{"parameter":"%s","value":"%s","type":"%s"}\n' "$n" "$v" "$t"
}

json_out_param_name() {
	dm_json_escape "$1"; local n="$DM_ESC"
	printf '{"parameter":"%s","writable":"%s"}\n' "$n" "${2:-0}"
}

json_out_param_notification() {
	dm_json_escape "$1"; local n="$DM_ESC"
	printf '{"parameter":"%s","notification":"%s"}\n' "$n" "${2:-0}"
}

json_out_fault() {
	if [ -n "$1" ]; then
		dm_json_escape "$1"; local n="$DM_ESC"
		printf '{"parameter":"%s","fault_code":"%s"}\n' "$n" "$2"
	else
		printf '{"fault_code":"%s"}\n' "$2"
	fi
}

json_out_status() {
	local status="$1" instance="$2" cfg="$3"
	if [ -n "$instance" ]; then
		printf '{"status":"%s","instance":"%s"}\n' "$status" "$instance"
	elif [ "$cfg" = "1" ]; then
		printf '{"status":"%s","config_load":"1"}\n' "$status"
	else
		printf '{"status":"%s"}\n' "$status"
	fi
}

json_out_device_id() {
	dm_json_escape "$1"; local m="$DM_ESC"
	dm_json_escape "$2"; local o="$DM_ESC"
	dm_json_escape "$3"; local p="$DM_ESC"
	dm_json_escape "$4"; local s="$DM_ESC"
	printf '{"manufacturer":"%s","oui":"%s","product_class":"%s","serial_number":"%s"}\n' \
		"$m" "$o" "$p" "$s"
}

json_out_value_change() {
	dm_json_escape "$1"; local n="$DM_ESC"
	dm_json_escape "$2"; local v="$DM_ESC"
	local notif="$3"
	dm_json_escape "${4:-xsd:string}"; local t="$DM_ESC"
	printf '{"parameter":"%s","value":"%s","notification":"%s","type":"%s"}\n' \
		"$n" "$v" "$notif" "$t"
}

# ---------------------------------------------------------------------------
# File / type helpers
# ---------------------------------------------------------------------------

# Reads first line of a file into DM_FILE (no fork).
dm_read_first_line() {
	DM_FILE=""
	[ -r "$1" ] && IFS= read -r DM_FILE < "$1" 2>/dev/null
}

# Reads a single cached value file into DM_CACHE_VAL.
dm_cache_get() {
	DM_CACHE_VAL=""
	[ -f "$1" ] && IFS= read -r DM_CACHE_VAL < "$1" 2>/dev/null
}

dm_bool_to_int() {
	case "$1" in
		1|true|TRUE|True|yes|YES|on|ON) DM_BOOL=1 ;;
		*) DM_BOOL=0 ;;
	esac
}

# Normalize a CWMP/xsd boolean into 1 or 0; returns 1 on invalid.
dm_norm_bool() {
	case "$1" in
		1|true|TRUE|True|yes|YES) DM_NORM="1"; return 0 ;;
		0|false|FALSE|False|no|NO) DM_NORM="0"; return 0 ;;
		*) return 1 ;;
	esac
}

dm_uptime_seconds() {
	local up rest
	up="0"
	read -r up rest < "$TR069_UPTIME" 2>/dev/null
	up=${up%%.*}
	case "$up" in ''|*[!0-9]*) up=0 ;; esac
	DM_UPTIME="$up"
}

dm_meminfo_bytes() {
	local key val unit line total=0 free=0
	[ -r "$TR069_MEMINFO" ] || { DM_MEM_TOTAL=0; DM_MEM_FREE=0; return 0; }
	while read -r key val unit; do
		case "$key" in
			MemTotal:) total=$val ;;
			MemFree:) free=$val ;;
		esac
		[ -n "$total" ] && [ "$free" -gt 0 ] && break
	done < "$TR069_MEMINFO"
	case "$total" in ''|*[!0-9]*) total=0 ;; esac
	case "$free" in ''|*[!0-9]*) free=0 ;; esac
	DM_MEM_TOTAL=$((total * 1024))
	DM_MEM_FREE=$((free * 1024))
}

# IPv4 conversions: set IP_INT, IP_STR, PREFIX_LEN, MASK_STR.
dm_ip2int() {
	local s="$1" a b c d rest
	a=${s%%.*}; rest=${s#*.}
	b=${rest%%.*}; rest=${rest#*.}
	c=${rest%%.*}; rest=${rest#*.}
	d=${rest%%.*}
	case "$a$b$c$d" in ''|*[!0-9]*) return 1 ;; esac
	[ "$a" -le 255 ] && [ "$b" -le 255 ] && [ "$c" -le 255 ] && [ "$d" -le 255 ] || return 1
	IP_INT=$(( (a << 24) | (b << 16) | (c << 8) | d ))
	return 0
}

dm_int2ip() {
	local n="$1"
	IP_STR="$(( (n >> 24) & 255 )).$(( (n >> 16) & 255 )).$(( (n >> 8) & 255 )).$(( n & 255 ))"
}

dm_prefix2mask() {
	local p="$1" n
	case "$p" in ''|*[!0-9]*) p=-1 ;; esac
	if [ "$p" -lt 0 ] || [ "$p" -gt 32 ]; then MASK_STR=""; return 1; fi
	if [ "$p" -eq 0 ]; then n=0; else n=$(( (0xFFFFFFFF << (32 - p)) & 0xFFFFFFFF )); fi
	dm_int2ip "$n"
	MASK_STR="$IP_STR"
}

dm_mask2prefix() {
	local s="$1" a b c d n bits=0 x
	dm_ip2int "$s" || return 1
	n=$IP_INT
	# count leading one bits
	while [ "$n" -ne 0 ]; do
		if [ $(( n & 0x80000000 )) -ne 0 ]; then
			bits=$((bits + 1)); n=$(( (n << 1) & 0xFFFFFFFF ))
		else
			break
		fi
	done
	# validate contiguous mask
	x=$((bits == 0 ? 0 : (0xFFFFFFFF << (32 - bits)) & 0xFFFFFFFF))
	[ "$x" -eq "$IP_INT" ] || return 1
	PREFIX_LEN=$bits
	return 0
}

# ---------------------------------------------------------------------------
# UCI snapshot cache (one `uci show` per package, values in temp files)
# ---------------------------------------------------------------------------

dm_uc_parse_line() { # $1 = line, sets DM_LHS/DM_RHS
	local line="$1" lhs rhs
	lhs=${line%%=*}
	rhs=${line#*=}
	DM_LHS="$lhs"
	case "$rhs" in
		\'*\')
			rhs=${rhs#\'}
			rhs=${rhs%\'}
			while :; do
				case "$rhs" in
					*"'\''"*)
						rhs="${rhs%%"'\''"*}'${rhs#*"'\''"}"
						;;
					*) break ;;
				esac
			done
			;;
	esac
	DM_RHS="$rhs"
}

dm_uci_preload() {
	local pkg="$1" d
	[ -f "$DM_CACHE/uci_${pkg}.loaded" ] && return 0
	d="$DM_CACHE/uci_$pkg"
	rm -rf "$d"
	mkdir -p "$d"
	# Parse once in awk instead of a shell loop + per-option append fork.
	"$TR069_UCI" -q show "$pkg" 2>/dev/null | awk -v pkg="$pkg" -v dir="$d" '
		function unquote(s) {
			if (length(s) >= 2 && substr(s, 1, 1) == "\047" && substr(s, length(s), 1) == "\047") {
				s = substr(s, 2, length(s) - 2)
				gsub("\047\\\\\047\047", "\047", s)
			}
			return s
		}
		{
			eq = index($0, "=")
			if (eq == 0) next
			lhs = substr($0, 1, eq - 1)
			rhs = substr($0, eq + 1)
			if (index(lhs, pkg ".") != 1) next
			rest = substr(lhs, length(pkg) + 2)
			dot = index(rest, ".")
			if (dot > 0) {
				sec = substr(rest, 1, dot - 1)
				opt = substr(rest, dot + 1)
				file = dir "/opt_" sec "_" opt
				print unquote(rhs) >> file
				close(file)
			} else {
				file = dir "/sec_" unquote(rhs)
				print rest >> file
				close(file)
			}
		}
	'
	: > "$DM_CACHE/uci_${pkg}.loaded"
}

# Read option into DM_CFG.
dm_cfg_var() {
	local f="$DM_CACHE/uci_$1/opt_$2_$3"
	DM_CFG=""
	[ -f "$f" ] && IFS= read -r DM_CFG < "$f" 2>/dev/null
}

# Read all lines of a (list) option into DM_CFG (newline separated).
dm_cfg_list() {
	local f="$DM_CACHE/uci_$1/opt_$2_$3"
	DM_CFG=""
	[ -f "$f" ] && DM_CFG=$(cat "$f" 2>/dev/null)
}

# Get the N-th section of a given type into DM_SEC; returns 1 if missing.
dm_sec_nth() {
	local f="$DM_CACHE/uci_$1/sec_$2" i=0 line
	DM_SEC=""
	[ -f "$f" ] || return 1
	while IFS= read -r line; do
		i=$((i + 1))
		if [ "$i" -eq "$3" ]; then
			DM_SEC="$line"
			return 0
		fi
	done < "$f"
	DM_SEC=""
	return 1
}

# Count sections of a type into DM_COUNT.
dm_sec_count() {
	local f="$DM_CACHE/uci_$1/sec_$2" line n=0
	DM_COUNT=0
	[ -f "$f" ] || return 0
	while IFS= read -r line; do
		[ -n "$line" ] && n=$((n + 1))
	done < "$f"
	DM_COUNT=$n
}

# Iterate all sections: sets DM_SEC_LIST (file path) and DM_COUNT.
dm_sec_list_prepare() {
	local f="$DM_CACHE/uci_$1/sec_$2"
	DM_SEC_LIST="$f"
	dm_sec_count "$1" "$2"
}

dm_preload_base() {
	[ -f "$DM_CACHE/base.loaded" ] && return 0
	dm_uci_preload tr069
	dm_uci_preload network
	dm_uci_preload wireless
	dm_uci_preload dhcp
	dm_uci_preload firewall
	dm_uci_preload system
	: > "$DM_CACHE/base.loaded"
}

# Resolve anonymous system/timeserver sections.
dm_system_sections() {
	dm_uci_preload system
	DM_SYS_SEC=""
	DM_NTP_SEC=""
	if dm_sec_nth system system 1; then DM_SYS_SEC="$DM_SEC"; fi
	if dm_sec_nth system timeserver 1; then DM_NTP_SEC="$DM_SEC"; fi
}

# Sorted names of sections of a type, one per line; caller uses read loop.
# Usage: dm_sec_dump pkg type

# ---------------------------------------------------------------------------
# Runtime snapshot: network interfaces (ubus network.interface dump)
# ---------------------------------------------------------------------------

dm_net_set() { printf '%s\n' "$3" > "$DM_CACHE/net_$1_$2"; }

dm_net_preload() {
	[ -f "$DM_CACHE/net.loaded" ] && return 0
	local dump="$DM_CACHE/net.json" idx=0
	local name up proto device l3dev addr mask gw dns v6 v6plen autostart metric uptime
	local t k keys ta tr td t6 tgt rmask nh rk rkeys dk dkeys dv w
	dm_uci_preload network
	"$TR069_UBUS" call network.interface dump > "$dump" 2>/dev/null || : > "$dump"
	if [ -s "$dump" ]; then
		if json_load_file "$dump" 2>/dev/null; then
			json_get_type t interface 2>/dev/null
			if [ "$t" = "array" ]; then
				json_select interface
				json_get_keys keys
				for k in $keys; do
					json_select "$k"
					name=""
					json_get_var name interface
					if [ -z "$name" ]; then
						json_select ..
						continue
					fi
					up=""; proto=""; device=""; l3dev=""; addr=""; mask=""
					gw=""; dns=""; v6=""; autostart=""; metric=""; uptime=""
					json_get_var up up
					json_get_var proto proto
					json_get_var device device
					json_get_var l3dev l3_device
					json_get_var autostart autostart
					json_get_var metric metric
					json_get_var uptime uptime
					ta=""
					json_get_type ta ipv4-address 2>/dev/null
					if [ "$ta" = "array" ]; then
						json_select ipv4-address
						if json_select 1 2>/dev/null; then
							json_get_var addr address
							json_get_var mask mask
							json_select ..
						fi
						json_select ..
					fi
					tr=""
					json_get_type tr route 2>/dev/null
					if [ "$tr" = "array" ]; then
						json_select route
						json_get_keys rkeys
						for rk in $rkeys; do
							tgt=""; rmask=""; nh=""
							json_select "$rk"
							json_get_var tgt target
							json_get_var rmask mask
							json_get_var nh nexthop
							json_select ..
							if [ "$tgt" = "0.0.0.0" ] && [ "$rmask" = "0" ] && [ -n "$nh" ]; then
								gw="$nh"
							fi
						done
						json_select ..
					fi
					td=""
					json_get_type td dns-server 2>/dev/null
					if [ "$td" = "array" ]; then
						json_select dns-server
						json_get_keys dkeys
						for dk in $dkeys; do
							dv=""
							json_get_var dv "$dk"
							[ -n "$dv" ] || continue
							dns="${dns:+$dns,}$dv"
						done
						json_select ..
					fi
					t6=""; v6plen=""
					json_get_type t6 ipv6-address 2>/dev/null
					if [ "$t6" = "array" ]; then
						json_select ipv6-address
						if json_select 1 2>/dev/null; then
							json_get_var v6 address
							json_get_var v6plen mask
							json_select ..
						fi
						json_select ..
					fi
					json_select ..

					dm_bool_to_int "$up"; up="$DM_BOOL"
					dm_bool_to_int "$autostart"; autostart="$DM_BOOL"
					[ -n "$metric" ] || metric=0
					[ -n "$uptime" ] || uptime=0
					idx=$((idx + 1))
					dm_net_set "$idx" name "$name"
					dm_net_set "$idx" up "$up"
					dm_net_set "$idx" proto "$proto"
					dm_net_set "$idx" device "$device"
					dm_net_set "$idx" l3dev "$l3dev"
					dm_net_set "$idx" addr "$addr"
					dm_net_set "$idx" plen "$mask"
					dm_net_set "$idx" gw "$gw"
					dm_net_set "$idx" dns "$dns"
					dm_net_set "$idx" v6 "$v6"
					dm_net_set "$idx" v6plen "$v6plen"
					dm_net_set "$idx" autostart "$autostart"
					dm_net_set "$idx" metric "$metric"
					dm_net_set "$idx" uptime "$uptime"
					printf '%s\n' "$idx" > "$DM_CACHE/net_map_$name"
				done
				json_select ..
			fi
		fi
	fi

	if [ "$idx" -eq 0 ]; then
		local sec proto dev ipaddr netmask gw dns autostart up
		if [ -f "$DM_CACHE/uci_network/sec_interface" ]; then
			while IFS= read -r sec; do
				[ -n "$sec" ] || continue
				dm_cfg_var network "$sec" proto; proto="$DM_CFG"
				dm_cfg_var network "$sec" device; dev="$DM_CFG"
				[ -n "$dev" ] || { dm_cfg_var network "$sec" ifname; dev="$DM_CFG"; }
				dm_cfg_var network "$sec" ipaddr; ipaddr="$DM_CFG"
				dm_cfg_var network "$sec" netmask; netmask="$DM_CFG"
				dm_cfg_var network "$sec" gateway; gw="$DM_CFG"
				dm_cfg_var network "$sec" dns; dns="$DM_CFG"
				dm_cfg_var network "$sec" auto; autostart="$DM_CFG"
				[ -n "$autostart" ] || autostart=1
				dm_bool_to_int "$autostart"; autostart="$DM_BOOL"
				up=0
				if [ -n "$dev" ] && [ -e "$TR069_SYSFS/$dev" ]; then
					dm_read_first_line "$TR069_SYSFS/$dev/operstate"
					[ "$DM_FILE" = "up" ] && up=1
				fi
				idx=$((idx + 1))
				dm_net_set "$idx" name "$sec"
				dm_net_set "$idx" up "$up"
				dm_net_set "$idx" proto "$proto"
				dm_net_set "$idx" device "$dev"
				dm_net_set "$idx" l3dev "$dev"
				dm_net_set "$idx" addr "$ipaddr"
				if [ -n "$netmask" ]; then
					if dm_mask2prefix "$netmask"; then mask="$PREFIX_LEN"; else mask=24; fi
				else
					mask=24
				fi
				dm_net_set "$idx" plen "$mask"
				dm_net_set "$idx" gw "$gw"
				dm_net_set "$idx" dns "$dns"
				dm_net_set "$idx" v6 ""
				dm_net_set "$idx" autostart "$autostart"
				dm_net_set "$idx" metric 0
				dm_net_set "$idx" uptime 0
				printf '%s\n' "$idx" > "$DM_CACHE/net_map_$sec"
			done < "$DM_CACHE/uci_network/sec_interface"
		fi
	fi
	printf '%s\n' "$idx" > "$DM_CACHE/net_count"
	touch "$DM_CACHE/net.loaded"
}

dm_net_field() { # idx field -> DM_V
	dm_cache_get "$DM_CACHE/net_${1}_${2}"
	DM_V="$DM_CACHE_VAL"
}

dm_net_find() { # name -> DM_NET_IDX (or empty)
	DM_NET_IDX=""
	if [ -f "$DM_CACHE/net_map_$1" ]; then
		IFS= read -r DM_NET_IDX < "$DM_CACHE/net_map_$1" 2>/dev/null
	fi
}

# Determine WAN logical interface: named "wan", else first non-lan/loopback with default route.
dm_wan_resolve() {
	dm_net_preload
	local n=0 i name proto up gw best="" best_idx="" first="" first_idx=""
	dm_cache_get "$DM_CACHE/net_count"; n="${DM_CACHE_VAL:-0}"
	if [ -f "$DM_CACHE/net_map_wan" ]; then
		IFS= read -r WAN_IDX < "$DM_CACHE/net_map_wan" 2>/dev/null
		dm_net_field "$WAN_IDX" name; WAN_NAME="$DM_V"
		return 0
	fi
	i=1
	while [ "$i" -le "$n" ]; do
		dm_net_field "$i" name; name="$DM_V"
		dm_net_field "$i" proto; proto="$DM_V"
		dm_net_field "$i" gw; gw="$DM_V"
		dm_net_field "$i" up; up="$DM_V"
		case "$name" in
			lan|loopback|"") i=$((i + 1)); continue ;;
		esac
		[ -n "$first" ] || { first="$name"; first_idx="$i"; }
		if [ -n "$gw" ] || [ "$proto" = "dhcp" ] || [ "$proto" = "pppoe" ] || [ "$proto" = "ppp" ]; then
			best="$name"; best_idx="$i"
			[ -n "$gw" ] && break
		fi
		i=$((i + 1))
	done
	WAN_NAME="${best:-$first}"
	WAN_IDX="${best_idx:-$first_idx}"
	[ -n "$WAN_IDX" ] || WAN_IDX=0
	return 0
}

# Connection request URL into DM_CR_URL
dm_cr_url() {
	local want port addr="" n=0 i l3 dv ipout
	dm_uci_preload tr069
	dm_net_preload
	dm_cfg_var tr069 local interface; want="$DM_CFG"; [ -n "$want" ] || want="wan"
	dm_cfg_var tr069 local port; port="$DM_CFG"; [ -n "$port" ] || port="7547"
	if [ -f "$DM_CACHE/net_map_$want" ]; then
		IFS= read -r i < "$DM_CACHE/net_map_$want" 2>/dev/null
		[ -n "$i" ] && dm_net_field "$i" addr && addr="$DM_V"
	fi
	if [ -z "$addr" ]; then
		dm_cache_get "$DM_CACHE/net_count"; n="${DM_CACHE_VAL:-0}"
		i=1
		while [ "$i" -le "$n" ]; do
			dm_net_field "$i" l3dev; l3="$DM_V"
			dm_net_field "$i" device; dv="$DM_V"
			if [ "$l3" = "$want" ] || [ "$dv" = "$want" ]; then
				dm_net_field "$i" addr; addr="$DM_V"
				[ -n "$addr" ] && break
			fi
			i=$((i + 1))
		done
	fi
	if [ -z "$addr" ] && [ -e "$TR069_SYSFS/$want" ]; then
		ipout=$("$TR069_IP" -4 addr show dev "$want" 2>/dev/null | awk '/inet /{sub(/\/.*/,"",$2); print $2; exit}')
		addr="$ipout"
	fi
	if [ -n "$addr" ]; then
		DM_CR_URL="http://$addr:$port/"
	else
		DM_CR_URL=""
	fi
}

# ---------------------------------------------------------------------------
# Runtime snapshot: ethernet interfaces
# ---------------------------------------------------------------------------

dm_eth_preload() {
	[ -f "$DM_CACHE/eth.loaded" ] && return 0
	local d name idx=0
	: > "$DM_CACHE/eth_list"
	for d in "$TR069_SYSFS"/*; do
		[ -e "$d" ] || continue
		name=${d##*/}
		case "$name" in
			lo|br-*|bat*|wlan*|phy*|ppp*|tun*|tap*|teql*|sit*|gre*|erspan*|ip6tnl*|ifb*|docker*|veth*|mon.*) continue ;;
			*.*) continue ;;
		esac
		case "$name" in
			eth*|lan*|wan|sw*) ;;
			*) continue ;;
		esac
		idx=$((idx + 1))
		printf '%s\n' "$name" >> "$DM_CACHE/eth_list"
	done
	printf '%s\n' "$idx" > "$DM_CACHE/eth_count"
	touch "$DM_CACHE/eth.loaded"
}

dm_eth_nth() { # n -> DM_ETH_NAME
	local f="$DM_CACHE/eth_list" i=0 line
	DM_ETH_NAME=""
	[ -f "$f" ] || return 1
	while IFS= read -r line; do
		i=$((i + 1))
		if [ "$i" -eq "$1" ]; then DM_ETH_NAME="$line"; return 0; fi
	done < "$f"
	return 1
}

dm_eth_idx() { # name -> DM_ETH_IDX
	local f="$DM_CACHE/eth_list" i=0 line
	DM_ETH_IDX=""
	[ -f "$f" ] || return 1
	while IFS= read -r line; do
		i=$((i + 1))
		if [ "$line" = "$1" ]; then DM_ETH_IDX="$i"; return 0; fi
	done < "$f"
	return 1
}

dm_dev_stat() { # dev statname -> DM_V
	dm_cache_get "$TR069_SYSFS/$1/statistics/$2"
	DM_V="${DM_CACHE_VAL:-0}"
}

dm_dev_field() { # dev relpath -> DM_V
	dm_cache_get "$TR069_SYSFS/$1/$2"
	DM_V="$DM_CACHE_VAL"
}

# ---------------------------------------------------------------------------
# Runtime snapshot: bridges
# ---------------------------------------------------------------------------

dm_bridge_preload() {
	[ -f "$DM_CACHE/br.loaded" ] && return 0
	local d name idx=0 p pidx
	: > "$DM_CACHE/br_list"
	for d in "$TR069_SYSFS"/br-*; do
		[ -d "$d" ] || continue
		name=${d##*/}
		idx=$((idx + 1))
		printf '%s\n' "$name" >> "$DM_CACHE/br_list"
		: > "$DM_CACHE/br_${idx}_ports"
		if [ -d "$d/brif" ]; then
			for p in "$d/brif"/*; do
				[ -e "$p" ] || continue
				printf '%s\n' "${p##*/}" >> "$DM_CACHE/br_${idx}_ports"
			done
		fi
	done
	printf '%s\n' "$idx" > "$DM_CACHE/br_count"
	touch "$DM_CACHE/br.loaded"
}

# ---------------------------------------------------------------------------
# Runtime snapshot: Wi-Fi (UCI wireless + iw)
# ---------------------------------------------------------------------------

# Map wireless UCI sections to netdev names via netifd's ubus status.
# This avoids `iw dev`, which can block for seconds under load on mt76.
dm_wifi_status_preload() {
	[ -f "$DM_CACHE/wifi_map.loaded" ] && return 0
	local dump="$DM_CACHE/wifi_status.json"
	rm -f "$DM_CACHE"/wifi_map_*
	"$TR069_UBUS" call network.wireless status > "$dump" 2>/dev/null || : > "$dump"
	if [ -s "$dump" ]; then
		# netifd emits "section" before "ifname" for each interface; parse
		# in awk to avoid the shell jshn loops (hundreds of ms on WR840N).
		awk -v dir="$DM_CACHE" '
			/"section":/ {
				s = $0
				sub(/^.*"section": *"/, "", s)
				sub(/".*$/, "", s)
				sec = s
				next
			}
			/"ifname":/ {
				if (sec != "") {
					x = $0
					sub(/^.*"ifname": *"/, "", x)
					sub(/".*$/, "", x)
					if (x != "") {
						sub(/[^A-Za-z0-9_.-]/, "_", sec)
						print x > (dir "/wifi_map_" sec)
					}
					sec = ""
				}
			}
		' "$dump"
	fi
	touch "$DM_CACHE/wifi_map.loaded"
}

dm_iw_parse() {
	"$TR069_IW" dev 2>/dev/null | awk '
		function flush() {
			if (ifname != "")
				print ifname "|" phy "|" type "|" addr "|" ssid "|" channel "|" width
		}
		/^phy#/ { phy = substr($1, 5) + 0; next }
		$1 == "Interface" { flush(); ifname = $2; type = ""; addr = ""; ssid = ""; channel = ""; width = ""; next }
		$1 == "type" { type = $2 }
		$1 == "addr" { addr = $2 }
		$1 == "ssid" { ssid = $2 }
		$1 == "channel" { channel = $2; for (i = 1; i <= NF; i++) if ($i == "width:") { width = $(i + 1); break } }
		END { flush() }
	' > "$DM_CACHE/iw_ifaces"
}

dm_wifi_preload() {
	[ -f "$DM_CACHE/wifi.loaded" ] && return 0
	dm_uci_preload wireless
	local sec idx=0 r=0 band disabled channel htmode country txpower phy
	local dev mode ifname ssid mesh_id encryption key hidden network status
	local iw_line iw_if iw_phy iw_type iw_addr iw_ssid iw_chan iw_width
	local used_ifaces="" phy_num phy_cfg match found iw_parsed=0
	if [ "${DM_SKIP_IW:-0}" != "1" ]; then
		dm_wifi_status_preload
	fi

	: > "$DM_CACHE/wifi_radios"
	if [ -f "$DM_CACHE/uci_wireless/sec_wifi-device" ]; then
		while IFS= read -r sec; do
			[ -n "$sec" ] || continue
			r=$((r + 1))
			printf '%s\n' "$sec" >> "$DM_CACHE/wifi_radios"
			printf '%s\n' "$r" > "$DM_CACHE/wifi_radio_idx_$sec"
			dm_cfg_var wireless "$sec" band; band="$DM_CFG"
			dm_cfg_var wireless "$sec" hwmode; [ -n "$band" ] || band="$DM_CFG"
			dm_cfg_var wireless "$sec" disabled; disabled="$DM_CFG"
			dm_cfg_var wireless "$sec" channel; channel="$DM_CFG"
			dm_cfg_var wireless "$sec" htmode; htmode="$DM_CFG"
			dm_cfg_var wireless "$sec" country; country="$DM_CFG"
			dm_cfg_var wireless "$sec" txpower; txpower="$DM_CFG"
			dm_cfg_var wireless "$sec" phy; phy="$DM_CFG"
			[ -n "$disabled" ] || disabled="0"
			DM_W_R_SEC="$sec"
			printf '%s\n' "$sec" > "$DM_CACHE/wifi_rad_${r}_sec"
			printf '%s\n' "$band" > "$DM_CACHE/wifi_rad_${r}_band"
			printf '%s\n' "$disabled" > "$DM_CACHE/wifi_rad_${r}_disabled"
			printf '%s\n' "$channel" > "$DM_CACHE/wifi_rad_${r}_channel"
			printf '%s\n' "$htmode" > "$DM_CACHE/wifi_rad_${r}_htmode"
			printf '%s\n' "$country" > "$DM_CACHE/wifi_rad_${r}_country"
			printf '%s\n' "$txpower" > "$DM_CACHE/wifi_rad_${r}_txpower"
			printf '%s\n' "$phy" > "$DM_CACHE/wifi_rad_${r}_phy"
			case "$band" in
				2g|11g|11b) printf '%s\n' "2.4GHz" > "$DM_CACHE/wifi_rad_${r}_freq" ;;
				5g|11a) printf '%s\n' "5GHz" > "$DM_CACHE/wifi_rad_${r}_freq" ;;
				6g|11axa) printf '%s\n' "6GHz" > "$DM_CACHE/wifi_rad_${r}_freq" ;;
				*) printf '%s\n' "2.4GHz" > "$DM_CACHE/wifi_rad_${r}_freq" ;;
			esac
		done < "$DM_CACHE/uci_wireless/sec_wifi-device"
	fi
	printf '%s\n' "$r" > "$DM_CACHE/wifi_radio_count"

	: > "$DM_CACHE/iw_ifaces"

	idx=0
	if [ -f "$DM_CACHE/uci_wireless/sec_wifi-iface" ]; then
		while IFS= read -r sec; do
			[ -n "$sec" ] || continue
			idx=$((idx + 1))
			printf '%s\n' "$idx" > "$DM_CACHE/wifi_iface_idx_$sec"
			dm_cfg_var wireless "$sec" device; dev="$DM_CFG"
			dm_cfg_var wireless "$sec" mode; mode="$DM_CFG"
			dm_cfg_var wireless "$sec" ifname; ifname="$DM_CFG"
			dm_cfg_var wireless "$sec" ssid; ssid="$DM_CFG"
			dm_cfg_var wireless "$sec" mesh_id; mesh_id="$DM_CFG"
			dm_cfg_var wireless "$sec" encryption; encryption="$DM_CFG"
			dm_cfg_var wireless "$sec" key; key="$DM_CFG"
			dm_cfg_var wireless "$sec" hidden; hidden="$DM_CFG"
			dm_cfg_var wireless "$sec" disabled; disabled="$DM_CFG"
			dm_cfg_var wireless "$sec" network; network="$DM_CFG"
			[ -n "$encryption" ] || encryption="none"
			[ -n "$hidden" ] || hidden="0"
			[ -n "$disabled" ] || disabled="0"

			# Map radio section to index
			local ridx=""
			if [ -n "$dev" ] && [ -f "$DM_CACHE/wifi_radio_idx_$dev" ]; then
				IFS= read -r ridx < "$DM_CACHE/wifi_radio_idx_$dev" 2>/dev/null
			fi
			[ -n "$ridx" ] || ridx=0

			# Prefer the netifd section->ifname map; only use iw as fallback.
			if [ -z "$ifname" ] || [ ! -e "$TR069_SYSFS/$ifname" ]; then
				[ -f "$DM_CACHE/wifi_map_$sec" ] && IFS= read -r ifname < "$DM_CACHE/wifi_map_$sec" 2>/dev/null
			fi
			if [ "${DM_SKIP_IW:-0}" = "1" ]; then
				:
			elif [ -z "$ifname" ] || [ ! -e "$TR069_SYSFS/$ifname" ]; then
				if [ "$iw_parsed" = "0" ]; then
					: > "$DM_CACHE/iw_ifaces"
					if command -v "$TR069_IW" >/dev/null 2>&1; then
						dm_iw_parse
					fi
					iw_parsed=1
				fi
				found=""
				phy_cfg=""
				[ "$ridx" -gt 0 ] && { dm_cache_get "$DM_CACHE/wifi_rad_${ridx}_phy"; phy_cfg="$DM_CACHE_VAL"; }
				phy_num=""
				case "$phy_cfg" in
					phy*) phy_num=${phy_cfg#phy} ;;
				esac
				[ -f "$DM_CACHE/iw_ifaces" ] || : > "$DM_CACHE/iw_ifaces"
				while IFS='|' read -r iw_if iw_phy iw_type iw_addr iw_ssid iw_chan iw_width; do
					[ -n "$iw_if" ] || continue
					case " $used_ifaces " in *" $iw_if "*) continue ;; esac
					match=0
					if [ -n "$ifname" ] && [ "$iw_if" = "$ifname" ]; then match=1; fi
					if [ "$match" -eq 0 ] && [ -n "$phy_num" ] && [ "$iw_phy" = "$phy_num" ]; then match=1; fi
					if [ "$match" -eq 0 ] && [ -n "$ssid" ] && [ "$iw_ssid" = "$ssid" ]; then
						case "$mode" in ap|sta) match=1 ;; esac
					fi
					if [ "$match" -eq 1 ]; then
						[ -n "$ifname" ] || ifname="$iw_if"
						found="$iw_if"
						break
					fi
				done < "$DM_CACHE/iw_ifaces"
				[ -n "$found" ] && used_ifaces="$used_ifaces $found"
			else
				used_ifaces="$used_ifaces $ifname"
			fi

			# Status/bssid from sysfs; fallback to iw address
			local bssid="" st="0" oper=""
			if [ -n "$ifname" ]; then
				dm_read_first_line "$TR069_SYSFS/$ifname/address"; bssid="$DM_FILE"
				dm_read_first_line "$TR069_SYSFS/$ifname/operstate"; oper="$DM_FILE"
			fi
			# Prefer real kernel state (vendor X2000T mesh may be up while the
			# LuCI-facing wireless section still carries disabled=1).
			if [ "$oper" = "up" ]; then st=1; fi
			[ -n "$bssid" ] || {
				# fallback to iw addr
				if [ -f "$DM_CACHE/iw_ifaces" ]; then
					while IFS='|' read -r iw_if iw_phy iw_type iw_addr iw_ssid iw_chan iw_width; do
						[ "$iw_if" = "$ifname" ] && { bssid="$iw_addr"; break; }
					done < "$DM_CACHE/iw_ifaces"
				fi
			}

			if [ -z "$ssid" ] && [ "$mode" = "mesh" ]; then ssid="$mesh_id"; fi

			printf '%s\n' "$sec" > "$DM_CACHE/wifi_if_${idx}_sec"
			printf '%s\n' "$dev" > "$DM_CACHE/wifi_if_${idx}_radio_sec"
			printf '%s\n' "$ridx" > "$DM_CACHE/wifi_if_${idx}_radio_idx"
			printf '%s\n' "$mode" > "$DM_CACHE/wifi_if_${idx}_mode"
			printf '%s\n' "$ifname" > "$DM_CACHE/wifi_if_${idx}_ifname"
			printf '%s\n' "$ssid" > "$DM_CACHE/wifi_if_${idx}_ssid"
			printf '%s\n' "$encryption" > "$DM_CACHE/wifi_if_${idx}_encryption"
			printf '%s\n' "$key" > "$DM_CACHE/wifi_if_${idx}_key"
			printf '%s\n' "$hidden" > "$DM_CACHE/wifi_if_${idx}_hidden"
			printf '%s\n' "$disabled" > "$DM_CACHE/wifi_if_${idx}_disabled"
			printf '%s\n' "$network" > "$DM_CACHE/wifi_if_${idx}_network"
			printf '%s\n' "$bssid" > "$DM_CACHE/wifi_if_${idx}_bssid"
			printf '%s\n' "$st" > "$DM_CACHE/wifi_if_${idx}_status"
		done < "$DM_CACHE/uci_wireless/sec_wifi-iface"
	fi
	printf '%s\n' "$idx" > "$DM_CACHE/wifi_iface_count"

	# Radio status: Up when enabled and at least one of its ifaces is up.
	local ri=1 rstatus any
	while [ "$ri" -le "$r" ]; do
		dm_cache_get "$DM_CACHE/wifi_rad_${ri}_disabled"; disabled="$DM_CACHE_VAL"
		rstatus=0
		any=0
		local ii=1 n_ifaces="$idx"
		while [ "$ii" -le "$n_ifaces" ]; do
			dm_cache_get "$DM_CACHE/wifi_if_${ii}_radio_idx"; local rr="$DM_CACHE_VAL"
			if [ "$rr" = "$ri" ]; then
				dm_cache_get "$DM_CACHE/wifi_if_${ii}_status"
				[ "$DM_CACHE_VAL" = "1" ] && any=1
			fi
			ii=$((ii + 1))
		done
		if [ "$any" -eq 1 ]; then rstatus=1; fi
		printf '%s\n' "$rstatus" > "$DM_CACHE/wifi_rad_${ri}_status"
		ri=$((ri + 1))
	done
	touch "$DM_CACHE/wifi.loaded"
}

dm_wifi_assoc_preload() { # iface index
	local idx="$1" ifname=""
	[ "${DM_SKIP_ASSOC:-0}" = "1" ] && return 0
	[ -f "$DM_CACHE/wifi_assoc_${idx}.loaded" ] && return 0
	dm_cache_get "$DM_CACHE/wifi_if_${idx}_ifname"; ifname="$DM_CACHE_VAL"
	: > "$DM_CACHE/wifi_assoc_${idx}"
	if [ -n "$ifname" ] && [ -d "$TR069_SYSFS/$ifname" ] && command -v "$TR069_IW" >/dev/null 2>&1; then
		"$TR069_IW" dev "$ifname" station dump 2>/dev/null | awk '
			function flush() {
				if (mac != "")
					print mac "|" sig "|" rx "|" tx "|" conn
			}
			/^Station / { flush(); mac = $2; sig = ""; rx = 0; tx = 0; conn = 0; next }
			/signal:/ { if (sig == "") sig = $2 }
			/rx bytes:/ { rx = $3 }
			/tx bytes:/ { tx = $3 }
			/connected time:/ { conn = $3 }
			END { flush() }
		' > "$DM_CACHE/wifi_assoc_${idx}"
	fi
	touch "$DM_CACHE/wifi_assoc_${idx}.loaded"
}

dm_wifi_assoc_count() {
	local line n=0
	dm_wifi_assoc_preload "$1"
	if [ -f "$DM_CACHE/wifi_assoc_$1" ]; then
		while IFS= read -r line; do [ -n "$line" ] && n=$((n + 1)); done < "$DM_CACHE/wifi_assoc_$1"
	fi
	DM_ASSOC_COUNT="$n"
}

dm_wifi_iface_field() { # idx field -> DM_V
	dm_cache_get "$DM_CACHE/wifi_if_${1}_${2}"
	DM_V="$DM_CACHE_VAL"
}

dm_wifi_rad_field() { # idx field -> DM_V
	dm_cache_get "$DM_CACHE/wifi_rad_${1}_${2}"
	DM_V="$DM_CACHE_VAL"
}

# ---------------------------------------------------------------------------
# Runtime snapshot: hosts (DHCP leases + ARP)
# ---------------------------------------------------------------------------

dm_host_upsert() { # mac ip name active lease
	local mac="$1" ip="$2" name="$3" active="$4" lease="$5"
	local i=0 m
	if [ -f "$DM_CACHE/hosts_seen" ]; then
		while IFS= read -r m; do
			i=$((i + 1))
			[ -n "$m" ] || continue
			if [ "$m" = "$mac" ]; then
				dm_cache_get "$DM_CACHE/host_${i}_ip"; local oip="$DM_CACHE_VAL"
				dm_cache_get "$DM_CACHE/host_${i}_name"; local oname="$DM_CACHE_VAL"
				[ -n "$ip" ] || ip="$oip"
				[ -n "$name" ] || name="$oname"
				[ -n "$ip" ] && printf '%s\n' "$ip" > "$DM_CACHE/host_${i}_ip"
				[ -n "$name" ] && printf '%s\n' "$name" > "$DM_CACHE/host_${i}_name"
				[ "$active" = "1" ] && printf '1\n' > "$DM_CACHE/host_${i}_active"
				[ "$lease" -gt 0 ] && printf '%s\n' "$lease" > "$DM_CACHE/host_${i}_lease"
				return 0
			fi
		done < "$DM_CACHE/hosts_seen"
	fi
	HOST_COUNT=$((HOST_COUNT + 1))
	printf '%s\n' "$mac" >> "$DM_CACHE/hosts_seen"
	printf '%s\n' "$mac" > "$DM_CACHE/host_${HOST_COUNT}_mac"
	printf '%s\n' "$ip" > "$DM_CACHE/host_${HOST_COUNT}_ip"
	printf '%s\n' "$name" > "$DM_CACHE/host_${HOST_COUNT}_name"
	printf '%s\n' "$active" > "$DM_CACHE/host_${HOST_COUNT}_active"
	printf '%s\n' "$lease" > "$DM_CACHE/host_${HOST_COUNT}_lease"
	printf 'Ethernet\n' > "$DM_CACHE/host_${HOST_COUNT}_iftype"
}

dm_hosts_preload() {
	[ -f "$DM_CACHE/hosts.loaded" ] && return 0
	local now expiry mac ip name clientid hwtype flags mask dev line
	local ipre hwaddr
	HOST_COUNT=0
	: > "$DM_CACHE/hosts_seen"
	now=$(date +%s)
	if [ -r "$TR069_LEASES" ]; then
		while read -r expiry mac ip name clientid; do
			[ -n "$mac" ] || continue
			case "$expiry" in ''|*[!0-9]*) continue ;; esac
			if [ "$expiry" -gt 0 ] && [ "$expiry" -le "$now" ]; then continue; fi
			[ "$name" = "*" ] && name=""
			if [ "$expiry" -gt 0 ]; then expiry=$((expiry - now)); else expiry=0; fi
			dm_host_upsert "$mac" "$ip" "$name" 1 "$expiry"
		done < "$TR069_LEASES"
	fi
	if [ -r "$TR069_ARP" ]; then
		while read -r ip hwtype flags mac mask dev; do
			case "$ip" in
				[0-9]*.[0-9]*.[0-9]*.[0-9]*) ;;
				*) continue ;;
			esac
			case "$flags" in 0x2|0x6|0x0) ;; *) continue ;; esac
			[ "$flags" = "0x2" ] || continue
			case "$mac" in
				""|00:00:00:00:00:00|ff:ff:ff:ff:ff:ff) continue ;;
			esac
			dm_host_upsert "$mac" "$ip" "" 1 0
		done < "$TR069_ARP"
	fi
	printf '%s\n' "$HOST_COUNT" > "$DM_CACHE/hosts_count"
	touch "$DM_CACHE/hosts.loaded"
}

# ---------------------------------------------------------------------------
# Runtime snapshot: routing table via ip -4 route show
# ---------------------------------------------------------------------------

dm_routes_preload() {
	[ -f "$DM_CACHE/routes.loaded" ] && return 0
	: > "$DM_CACHE/routes"
	if command -v "$TR069_IP" >/dev/null 2>&1; then
		"$TR069_IP" -4 route show 2>/dev/null | awk '
			function mask(p,   o1, o2, o3, o4, rem) {
				if (p < 0) p = 0; if (p > 32) p = 32
				o1 = 0; o2 = 0; o3 = 0; o4 = 0; rem = p
				if (rem >= 8) { o1 = 255; rem -= 8 } else if (rem > 0) { o1 = 256 - 2 ^ (8 - rem); rem = 0 }
				if (rem >= 8) { o2 = 255; rem -= 8 } else if (rem > 0) { o2 = 256 - 2 ^ (8 - rem); rem = 0 }
				if (rem >= 8) { o3 = 255; rem -= 8 } else if (rem > 0) { o3 = 256 - 2 ^ (8 - rem); rem = 0 }
				if (rem >= 8) { o4 = 255; rem -= 8 } else if (rem > 0) { o4 = 256 - 2 ^ (8 - rem); rem = 0 }
				return o1 "." o2 "." o3 "." o4
			}
			$1 == "default" { dest = "0.0.0.0"; p = 0 }
			$1 != "default" && $1 ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/ {
				split($1, a, "/")
				dest = a[1]
				p = (a[2] == "" ? 32 : a[2])
			}
			$1 == "default" || $1 ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+/ {
				gw = ""; dev = ""; metric = 0
				for (i = 1; i <= NF; i++) {
					if ($i == "via") gw = $(i + 1)
					if ($i == "dev") dev = $(i + 1)
					if ($i == "metric") metric = $(i + 1)
				}
				if (dev != "")
					print dest "|" mask(p) "|" gw "|" dev "|" metric
			}
		' > "$DM_CACHE/routes"
	fi
	local n=0 line
	while IFS= read -r line; do [ -n "$line" ] && n=$((n + 1)); done < "$DM_CACHE/routes"
	printf '%s\n' "$n" > "$DM_CACHE/routes_count"
	touch "$DM_CACHE/routes.loaded"
}

# ---------------------------------------------------------------------------
# Notification attribute helpers
# ---------------------------------------------------------------------------

# Look up notification value for a parameter path (exact or object prefix).
# Sets DM_NOTIF (default 0).
dm_notify_lookup() {
	local path="$1" line n p best="" bestn="0" probe
	DM_NOTIF=0
	[ -r "$TR069_NOTIFY_FILE" ] || return 0
	while IFS= read -r line; do
		case "$line" in ''|'#'*) continue ;; esac
		n=${line%% *}
		p=${line#* }
		[ -n "$p" ] || continue
		if [ "$p" = "$path" ]; then
			DM_NOTIF="$n"
			return 0
		fi
		# object-prefix match (ends with '.')
		case "$p" in
			*.)
				case "$path" in
					"$p"*)
						if [ "${#p}" -gt "${#best}" ]; then best="$p"; bestn="$n"; fi
						;;
				esac
				;;
		esac
	done < "$TR069_NOTIFY_FILE"
	[ -n "$best" ] && DM_NOTIF="$bestn"
	return 0
}

# Baseline filenames use the parameter path directly (paths have no slashes).
dm_notify_baseline_get() {
	local f="$TR069_RUN_DIR/notify_base/$1"
	DM_BASE_VAL=""
	[ -f "$f" ] || return 1
	IFS= read -r DM_BASE_VAL < "$f" 2>/dev/null
	return 0
}

dm_notify_baseline_set() {
	local f="$TR069_RUN_DIR/notify_base/$1"
	mkdir -p "$TR069_RUN_DIR/notify_base" 2>/dev/null
	printf '%s\n' "$2" > "$f"
}

dm_notify_baseline_clear() {
	rm -f "$TR069_RUN_DIR/notify_base/"* 2>/dev/null || true
}
