#!/bin/sh
# TR-069 diagnostics support (IPPing, TraceRoute, Download, Upload, NSLookup).
# Results are kept in $TR069_RUN_DIR/diag across external-script invocations.

diag_dir() {
	mkdir -p "$TR069_RUN_DIR/diag" 2>/dev/null
}

diag_read() { # kind field -> DM_DIAG_VAL
	local f="$TR069_RUN_DIR/diag/$1_$2"
	DM_DIAG_VAL=""
	[ -f "$f" ] && IFS= read -r DM_DIAG_VAL < "$f" 2>/dev/null
}

diag_write() { # kind field value
	diag_dir
	printf '%s\n' "$3" > "$TR069_RUN_DIR/diag/$1_$2"
}

diag_kind_field() { # canonical path -> sets DM_DIAG_KIND, DM_DIAG_FIELD (or DM_DIAG_HOP*)
	DM_DIAG_HOP=""
	case "$1" in
		Device.IPPingDiagnostics.*)
			DM_DIAG_KIND="ping"; DM_DIAG_FIELD="${1#Device.IPPingDiagnostics.}" ;;
		Device.TraceRouteDiagnostics.RouteHops.*)
			DM_DIAG_KIND="trace"
			local rest="${1#Device.TraceRouteDiagnostics.RouteHops.}"
			DM_DIAG_HOP="${rest%%.*}"
			DM_DIAG_FIELD="${rest#*.}"
			[ "$DM_DIAG_FIELD" != "$rest" ] || return 1 ;;
		Device.TraceRouteDiagnostics.*)
			DM_DIAG_KIND="trace"; DM_DIAG_FIELD="${1#Device.TraceRouteDiagnostics.}" ;;
		Device.DownloadDiagnostics.*)
			DM_DIAG_KIND="dl"; DM_DIAG_FIELD="${1#Device.DownloadDiagnostics.}" ;;
		Device.UploadDiagnostics.*)
			DM_DIAG_KIND="ul"; DM_DIAG_FIELD="${1#Device.UploadDiagnostics.}" ;;
		Device.NSLookupDiagnostics.*)
			DM_DIAG_KIND="ns"; DM_DIAG_FIELD="${1#Device.NSLookupDiagnostics.}" ;;
		*) return 1 ;;
	esac
	return 0
}

diag_allowed_field() { # kind field -> sets DM_DIAG_TYPE / DM_DIAG_RW
	case "$1:$2" in
		ping:DiagnosticsState) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=1 ;;
		ping:Host) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=1 ;;
		ping:NumberOfRepetitions) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=1 ;;
		ping:Timeout) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=1 ;;
		ping:DataBlockSize) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=1 ;;
		ping:DSCP) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=1 ;;
		ping:Interface) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=1 ;;
		ping:SuccessCount) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=0 ;;
		ping:FailureCount) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=0 ;;
		ping:AverageResponseTime) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=0 ;;
		ping:MinimumResponseTime) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=0 ;;
		ping:MaximumResponseTime) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=0 ;;

		trace:DiagnosticsState) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=1 ;;
		trace:Host) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=1 ;;
		trace:NumberOfTries) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=1 ;;
		trace:Timeout) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=1 ;;
		trace:DataBlockSize) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=1 ;;
		trace:DSCP) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=1 ;;
		trace:MaxHopCount) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=1 ;;
		trace:Interface) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=1 ;;
		trace:ResponseTime) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=0 ;;
		trace:RouteHopsNumberOfEntries) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=0 ;;
		trace:HopHost) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=0 ;;
		trace:HopHostAddress) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=0 ;;
		trace:HopRTTimes) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=0 ;;

		dl:DiagnosticsState) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=1 ;;
		dl:URL) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=1 ;;
		dl:Username) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=1 ;;
		dl:Password) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=1 ;;
		dl:Timeout) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=1 ;;
		dl:FileSize) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=1 ;;
		dl:TotalBytesReceived) DM_DIAG_TYPE="xsd:unsignedLong"; DM_DIAG_RW=0 ;;
		dl:BOMTime) DM_DIAG_TYPE="xsd:dateTime"; DM_DIAG_RW=0 ;;
		dl:EOMTime) DM_DIAG_TYPE="xsd:dateTime"; DM_DIAG_RW=0 ;;

		ul:DiagnosticsState) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=1 ;;
		ul:URL) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=1 ;;
		ul:Username) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=1 ;;
		ul:Password) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=1 ;;
		ul:Timeout) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=1 ;;
		ul:FileSize) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=1 ;;
		ul:TotalBytesSent) DM_DIAG_TYPE="xsd:unsignedLong"; DM_DIAG_RW=0 ;;
		ul:BOMTime) DM_DIAG_TYPE="xsd:dateTime"; DM_DIAG_RW=0 ;;
		ul:EOMTime) DM_DIAG_TYPE="xsd:dateTime"; DM_DIAG_RW=0 ;;

		ns:DiagnosticsState) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=1 ;;
		ns:Interface) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=1 ;;
		ns:HostName) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=1 ;;
		ns:DNSServer) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=1 ;;
		ns:Timeout) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=1 ;;
		ns:NumberOfRepetitions) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=1 ;;
		ns:SuccessCount) DM_DIAG_TYPE="xsd:unsignedInt"; DM_DIAG_RW=0 ;;
		ns:Status) DM_DIAG_TYPE="xsd:string"; DM_DIAG_RW=0 ;;
		*) return 1 ;;
	esac
	return 0
}

diag_defaults() { # kind field -> DM_DEF
	case "$1:$2" in
		*:DiagnosticsState) DM_DEF="None" ;;
		ping:NumberOfRepetitions|ns:NumberOfRepetitions) DM_DEF="3" ;;
		ping:Timeout|trace:Timeout|ns:Timeout) DM_DEF="5" ;;
		dl:Timeout|ul:Timeout) DM_DEF="30" ;;
		ping:DataBlockSize|trace:DataBlockSize) DM_DEF="56" ;;
		trace:NumberOfTries) DM_DEF="3" ;;
		trace:MaxHopCount) DM_DEF="30" ;;
		dl:FileSize|ul:FileSize) DM_DEF="0" ;;
		*:BOMTime|*:EOMTime) DM_DEF="0001-01-01T00:00:00Z" ;;
		*:SuccessCount|*:FailureCount|*:AverageResponseTime|*:MinimumResponseTime|*:MaximumResponseTime|*:ResponseTime|*:RouteHopsNumberOfEntries|*:TotalBytesReceived|*:TotalBytesSent) DM_DEF="0" ;;
		*) DM_DEF="" ;;
	esac
}

diag_get() { # canonical path
	local path="$1" val
	diag_kind_field "$path" || return 1
	diag_allowed_field "$DM_DIAG_KIND" "$DM_DIAG_FIELD" || return 1
	DM_TYPE="$DM_DIAG_TYPE"
	if [ ! -n "$DM_DIAG_HOP" ] && [ "$DM_DIAG_KIND" = "trace" ] && [ "$DM_DIAG_FIELD" = "RouteHopsNumberOfEntries" ]; then
		diag_read trace hops_count
		DM_VAL="${DM_DIAG_VAL:-0}"
		return 0
	fi
	if [ -n "$DM_DIAG_HOP" ]; then
		# Trace route hop fields
		case "$DM_DIAG_HOP" in ''|*[!0-9]*) return 1 ;; esac
		diag_read trace hops_count
		local hc="${DM_DIAG_VAL:-0}"
		case "$hc" in ''|*[!0-9]*) hc=0 ;; esac
		[ "$DM_DIAG_HOP" -ge 1 ] && [ "$DM_DIAG_HOP" -le "$hc" ] || return 1
		local hf="$TR069_RUN_DIR/diag/trace_hops" line
		line=$(sed -n "${DM_DIAG_HOP}p" "$hf" 2>/dev/null)
		local hop host addr rtts
		IFS='|' read -r hop host addr rtts <<EOF
$line
EOF
		case "$DM_DIAG_FIELD" in
			HopHost) DM_VAL="$host" ;;
			HopHostAddress) DM_VAL="$addr" ;;
			HopRTTimes) DM_VAL="$rtts" ;;
		esac
		return 0
	fi
	diag_read "$DM_DIAG_KIND" "$DM_DIAG_FIELD"
	val="$DM_DIAG_VAL"
	if [ -z "$val" ]; then
		diag_defaults "$DM_DIAG_KIND" "$DM_DIAG_FIELD"
		val="$DM_DEF"
	fi
	DM_VAL="$val"
	return 0
}

diag_apply_set() { # canonical path value
	local path="$1" val="$2"
	diag_kind_field "$path" || { DM_SET_FAULT=9005; return 1; }
	diag_allowed_field "$DM_DIAG_KIND" "$DM_DIAG_FIELD" || { DM_SET_FAULT=9005; return 1; }
	if [ "$DM_DIAG_RW" != "1" ] || [ -n "$DM_DIAG_HOP" ]; then
		DM_SET_FAULT=9008; return 1
	fi
	if [ "$DM_DIAG_FIELD" = "DiagnosticsState" ]; then
		case "$val" in
			None) diag_write "$DM_DIAG_KIND" DiagnosticsState "None"; return 0 ;;
			Requested)
				diag_write "$DM_DIAG_KIND" DiagnosticsState "Requested"
				DIAG_LAUNCH_LIST="${DIAG_LAUNCH_LIST:-} $DM_DIAG_KIND"
				return 0 ;;
			*) DM_SET_FAULT=9007; return 1 ;;
		esac
	fi
	case "$DM_DIAG_TYPE" in
		xsd:unsignedInt|xsd:unsignedLong)
			case "$val" in ''|*[!0-9]*) DM_SET_FAULT=9007; return 1 ;; esac ;;
		xsd:string)
			[ "${#val}" -le 1024 ] || { DM_SET_FAULT=9007; return 1; } ;;
	esac
	diag_write "$DM_DIAG_KIND" "$DM_DIAG_FIELD" "$val"
	return 0
}

diag_cfg_get() { # kind field default -> sets DM_DIAG_CFG
	diag_read "$1" "$2"
	if [ -z "$DM_DIAG_VAL" ]; then
		DM_DIAG_CFG="$3"
	else
		DM_DIAG_CFG="$DM_DIAG_VAL"
	fi
}

diag_finish() { # kind finalstate
	diag_write "$1" DiagnosticsState "$2"
	if command -v "$TR069_UBUS" >/dev/null 2>&1; then
		"$TR069_UBUS" call tr069 inform '{"event":"8 diagnostics complete"}' >/dev/null 2>&1 || true
	fi
}

diag_launch() { # kind
	local kind="$1"
	[ -n "$kind" ] || return 0
	diag_dir
	diag_read "$kind" DiagnosticsState
	if [ "$DM_DIAG_VAL" != "Requested" ]; then
		return 0
	fi
	case "$kind" in
		ping)
			diag_cfg_get ping Host ""
			if [ -z "$DM_DIAG_CFG" ]; then
				diag_write ping SuccessCount 0; diag_write ping FailureCount 0
				diag_finish ping "Error_MissingArgument"
				return 0
			fi
			# Reset previous results
			diag_write ping SuccessCount 0; diag_write ping FailureCount 0
			diag_write ping AverageResponseTime 0; diag_write ping MinimumResponseTime 0; diag_write ping MaximumResponseTime 0
			(
				host="$DM_DIAG_CFG"
				diag_cfg_get ping NumberOfRepetitions 3; reps="$DM_DIAG_CFG"
				diag_cfg_get ping Timeout 5; tout="$DM_DIAG_CFG"
				diag_cfg_get ping DataBlockSize 56; dsize="$DM_DIAG_CFG"
				diag_cfg_get ping Interface ""; iface="$DM_DIAG_CFG"
				if ! command -v "$TR069_PING" >/dev/null 2>&1; then
					diag_finish ping "Error_InternalError"; exit 0
				fi
				set -- -c "$reps" -W "$tout" -s "$dsize"
				[ -n "$iface" ] && set -- "$@" -I "$iface"
				set -- "$@" "$host"
				out=$( "$TR069_PING" "$@" 2>&1 )
				rc=$?
				trans=$(printf '%s\n' "$out" | sed -n 's/^\([0-9][0-9]*\) packets transmitted.*/\1/p' | head -n1)
				recv=$(printf '%s\n' "$out" | sed -n 's/^\([0-9][0-9]*\) packets transmitted, \([0-9][0-9]*\).*/\2/p' | head -n1)
				[ -n "$trans" ] || trans="$reps"
				[ -n "$recv" ] || recv=0
				fail=$((trans - recv)); [ "$fail" -ge 0 ] || fail=0
				line=$(printf '%s\n' "$out" | grep -E 'min/avg/max' | head -n1)
				rmin=0; ravg=0; rmax=0
				if [ -n "$line" ]; then
					vals=$(printf '%s\n' "$line" | sed -n 's/.*= *\([^ ]*\).*/\1/p')
					vals=$(printf '%s' "$vals" | tr '/' ' ')
					rmin=$(printf '%s\n' "$vals" | awk '{printf "%d", $1}')
					ravg=$(printf '%s\n' "$vals" | awk '{printf "%d", $2}')
					rmax=$(printf '%s\n' "$vals" | awk '{printf "%d", $3}')
				fi
				diag_write ping SuccessCount "$recv"
				diag_write ping FailureCount "$fail"
				diag_write ping MinimumResponseTime "${rmin:-0}"
				diag_write ping AverageResponseTime "${ravg:-0}"
				diag_write ping MaximumResponseTime "${rmax:-0}"
				diag_finish ping "Complete"
			) </dev/null >/dev/null 2>&1 &
			;;
		trace)
			diag_cfg_get trace Host ""
			if [ -z "$DM_DIAG_CFG" ]; then
				diag_finish trace "Error_MissingArgument"
				return 0
			fi
			diag_write trace hops_count 0
			: > "$TR069_RUN_DIR/diag/trace_hops"
			diag_write trace ResponseTime 0
			(
				host="$DM_DIAG_CFG"
				diag_cfg_get trace MaxHopCount 30; maxhop="$DM_DIAG_CFG"
				diag_cfg_get trace NumberOfTries 3; tries="$DM_DIAG_CFG"
				diag_cfg_get trace Timeout 5; tout="$DM_DIAG_CFG"
				if ! command -v "$TR069_TRACEROUTE" >/dev/null 2>&1; then
					diag_finish trace "Error_InternalError"; exit 0
				fi
				out=$( "$TR069_TRACEROUTE" -m "$maxhop" -q "$tries" -w "$tout" "$host" 2>&1 )
				rc=$?
				# Parse hop lines: " 1 192.168.1.1 1.234 ms ..."
				hops=0
				: > "$TR069_RUN_DIR/diag/trace_hops.tmp"
				while IFS= read -r line; do
					case "$line" in
						" "*|"	"*) ;;
						*) continue ;;
					esac
					hop=$(printf '%s\n' "$line" | awk '{print $1}')
					case "$hop" in ''|*[!0-9]*) continue ;; esac
					addr=$(printf '%s\n' "$line" | awk '{for(i=2;i<=NF;i++) if ($i ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) {print $i; exit}}')
					[ -n "$addr" ] || addr="*"
					rtts=$(printf '%s\n' "$line" | sed -n 's/^ *[0-9][0-9]* *[^ ]* *//p' | tr -s ' ' | sed 's/ms//g;s/^ *//;s/ *$//;s/  */,/g')
					hops=$((hops + 1))
					printf '%s|%s|%s|%s\n' "$hop" "$addr" "$addr" "$rtts" >> "$TR069_RUN_DIR/diag/trace_hops.tmp"
				done <<EOF
$out
EOF
				mv "$TR069_RUN_DIR/diag/trace_hops.tmp" "$TR069_RUN_DIR/diag/trace_hops"
				diag_write trace hops_count "$hops"
				if [ "$rc" = "0" ] || [ "$hops" -gt 0 ]; then
					diag_finish trace "Complete"
				else
					diag_finish trace "Error_InternalError"
				fi
			) </dev/null >/dev/null 2>&1 &
			;;
		dl)
			diag_cfg_get dl URL ""
			if [ -z "$DM_DIAG_CFG" ]; then
				diag_write dl TotalBytesReceived 0
				diag_finish dl "Error_MissingArgument"
				return 0
			fi
			diag_write dl TotalBytesReceived 0
			diag_write dl BOMTime "0001-01-01T00:00:00Z"
			diag_write dl EOMTime "0001-01-01T00:00:00Z"
			(
				url="$DM_DIAG_CFG"
				diag_cfg_get dl Username ""; user="$DM_DIAG_CFG"
				diag_cfg_get dl Password ""; pass="$DM_DIAG_CFG"
				diag_cfg_get dl Timeout 30; tout="$DM_DIAG_CFG"
				if ! command -v "$TR069_CURL" >/dev/null 2>&1; then
					diag_finish dl "Error_InternalError"; exit 0
				fi
				diag_write dl BOMTime "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
				set -- -fsS --proto "=http,https" --connect-timeout "$tout" --max-time "$tout" -o /dev/null -w '%{size_download}'
				if [ -n "$user" ] || [ -n "$pass" ]; then set -- "$@" -u "${user}:${pass}"; fi
				set -- "$@" "$url"
				out=$( "$TR069_CURL" "$@" 2>/dev/null ); rc=$?
				diag_write dl EOMTime "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
				case "$out" in ''|*[!0-9]*) out=0 ;; esac
				diag_write dl TotalBytesReceived "$out"
				if [ "$rc" = "0" ]; then diag_finish dl "Complete"; else diag_finish dl "Error_InternalError"; fi
			) </dev/null >/dev/null 2>&1 &
			;;
		ul)
			diag_cfg_get ul URL ""
			if [ -z "$DM_DIAG_CFG" ]; then
				diag_write ul TotalBytesSent 0
				diag_finish ul "Error_MissingArgument"
				return 0
			fi
			diag_write ul TotalBytesSent 0
			diag_write ul BOMTime "0001-01-01T00:00:00Z"
			diag_write ul EOMTime "0001-01-01T00:00:00Z"
			(
				url="$DM_DIAG_CFG"
				diag_cfg_get ul Username ""; user="$DM_DIAG_CFG"
				diag_cfg_get ul Password ""; pass="$DM_DIAG_CFG"
				diag_cfg_get ul Timeout 30; tout="$DM_DIAG_CFG"
				diag_cfg_get ul FileSize 0; fsize="$DM_DIAG_CFG"
				if ! command -v "$TR069_CURL" >/dev/null 2>&1; then
					diag_finish ul "Error_InternalError"; exit 0
				fi
				case "$fsize" in ''|*[!0-9]*|0) fsize=65536 ;; esac
				[ "$fsize" -gt 10485760 ] && fsize=10485760
				uf="$TR069_RUN_DIR/diag/upload.bin"
				if [ "$fsize" -ge 1024 ]; then
					dd if=/dev/zero of="$uf" bs=1024 count=$((fsize / 1024)) >/dev/null 2>&1
				else
					dd if=/dev/zero of="$uf" bs=1 count="$fsize" >/dev/null 2>&1
				fi
				diag_write ul BOMTime "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
				set -- -fsS --proto "=http,https" --connect-timeout "$tout" --max-time "$tout" -T "$uf" -w '%{size_upload}'
				if [ -n "$user" ] || [ -n "$pass" ]; then set -- "$@" -u "${user}:${pass}"; fi
				set -- "$@" "$url"
				out=$( "$TR069_CURL" "$@" 2>/dev/null ); rc=$?
				diag_write ul EOMTime "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
				case "$out" in ''|*[!0-9]*) out=0 ;; esac
				diag_write ul TotalBytesSent "$out"
				rm -f "$uf"
				if [ "$rc" = "0" ]; then diag_finish ul "Complete"; else diag_finish ul "Error_InternalError"; fi
			) </dev/null >/dev/null 2>&1 &
			;;
		ns)
			diag_cfg_get ns HostName ""
			if [ -z "$DM_DIAG_CFG" ]; then
				diag_write ns SuccessCount 0
				diag_finish ns "Error_MissingArgument"
				return 0
			fi
			diag_write ns SuccessCount 0
			diag_write ns Status ""
			(
				host="$DM_DIAG_CFG"
				diag_cfg_get ns DNSServer ""; dns="$DM_DIAG_CFG"
				diag_cfg_get ns NumberOfRepetitions 3; reps="$DM_DIAG_CFG"
				if ! command -v "$TR069_NSLOOKUP" >/dev/null 2>&1; then
					diag_finish ns "Error_InternalError"; exit 0
				fi
				ok=0; i=0; last=""
				while [ "$i" -lt "$reps" ]; do
					i=$((i + 1))
					set -- "$host"
					[ -n "$dns" ] && set -- "$@" "$dns"
					out=$( "$TR069_NSLOOKUP" "$@" 2>&1 ); rc=$?
					if [ "$rc" = "0" ] && printf '%s\n' "$out" | grep -q 'Address'; then ok=$((ok + 1)); fi
					last=$(printf '%s\n' "$out" | head -n 2 | tr '\n' ' ')
				done
				diag_write ns SuccessCount "$ok"
				diag_write ns Status "$last"
				if [ "$ok" -gt 0 ]; then diag_finish ns "Complete"; else diag_finish ns "Error_InternalError"; fi
			) </dev/null >/dev/null 2>&1 &
			;;
		*)
			return 0 ;;
	esac
	return 0
}

# Emit TraceRoute RouteHops object and current hop entries (used by tree.sh).
dm_diag_trace_hops() {
	local p="$1" hc=0 i=1 line
	t_obj "$p.RouteHops"
	diag_read trace hops_count
	hc="${DM_DIAG_VAL:-0}"
	case "$hc" in ''|*[!0-9]*) hc=0 ;; esac
	while [ "$i" -le "$hc" ]; do
		t_obj "$p.RouteHops.$i"
		t_leaf "$p.RouteHops.$i.HopHost" 0 xsd:string
		t_leaf "$p.RouteHops.$i.HopHostAddress" 0 xsd:string
		t_leaf "$p.RouteHops.$i.HopRTTimes" 0 xsd:string
		i=$((i + 1))
	done
}
