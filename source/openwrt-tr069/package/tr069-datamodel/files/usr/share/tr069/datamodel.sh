#!/bin/sh
# Top-level JSON protocol handlers for the EasyCwmp external script.

dm_emit_inform_param() {
	if dm_get_requested "$1"; then
		json_out_param_value "$1" "$DM_VAL" "$DM_TYPE"
	fi
}

handle_inform() {
	local class="$1" v
	dm_preload_base
	case "$class" in
		device_id)
			dm_cfg_var tr069 device manufacturer; local mfr="${DM_CFG:-OpenWrt}"
			dm_cfg_var tr069 device oui; local oui="${DM_CFG:-FFFFFF}"
			dm_cfg_var tr069 device product_class; local prod="${DM_CFG:-OpenWrt}"
			dm_cfg_var tr069 device serial_number; local serial="$DM_CFG"
			[ -n "$serial" ] || serial="000000000000"
			json_out_device_id "$mfr" "$oui" "$prod" "$serial"
			;;
		parameter|"")
			dm_emit_inform_param "InternetGatewayDevice.DeviceInfo.Manufacturer"
			dm_emit_inform_param "InternetGatewayDevice.DeviceInfo.ManufacturerOUI"
			dm_emit_inform_param "InternetGatewayDevice.DeviceInfo.ModelName"
			dm_emit_inform_param "InternetGatewayDevice.DeviceInfo.Description"
			dm_emit_inform_param "InternetGatewayDevice.DeviceInfo.ProductClass"
			dm_emit_inform_param "InternetGatewayDevice.DeviceInfo.SerialNumber"
			dm_emit_inform_param "InternetGatewayDevice.DeviceInfo.HardwareVersion"
			dm_emit_inform_param "InternetGatewayDevice.DeviceInfo.SoftwareVersion"
			dm_emit_inform_param "InternetGatewayDevice.DeviceInfo.ProvisioningCode"
			dm_emit_inform_param "InternetGatewayDevice.ManagementServer.ConnectionRequestURL"
			dm_emit_inform_param "InternetGatewayDevice.ManagementServer.ConnectionRequestUsername"
			dm_emit_inform_param "InternetGatewayDevice.ManagementServer.ConnectionRequestPassword"
			dm_emit_inform_param "InternetGatewayDevice.ManagementServer.ParameterKey"
			dm_emit_inform_param "InternetGatewayDevice.RootDataModelVersion"
			;;
	esac
}

handle_get() {
	local class="$1" param="$2" arg="$3"
	local root="180" nl="" line path wr ty out

	case "$class" in
		value)
			if dm_get_requested "$param"; then
				json_out_param_value "$param" "$DM_VAL" "$DM_TYPE"
			else
				json_out_fault "$param" "${DM_FAULT:-9005}"
			fi
			;;
		name)
			case "$arg" in
				1|true|TRUE|True|yes) nl="1" ;;
				0|false|FALSE|False|no) nl="0" ;;
				*) json_out_fault "$param" "9003"; return 0 ;;
			esac

			case "$param" in
				InternetGatewayDevice|InternetGatewayDevice.)
					root="098"; param="InternetGatewayDevice." ;;
				InternetGatewayDevice.*)
					root="098" ;;
				Device|Device.)
					root="181"; param="Device." ;;
				Device.*)
					root="181" ;;
				"")
					root="both" ;;
				*)
					json_out_fault "$param" "9005"; return 0 ;;
			esac

			if [ "$root" = "both" ]; then
				if [ "$nl" = "1" ]; then
					json_out_param_name "InternetGatewayDevice." "0"
				else
					dm_tree_list "098" "" 0 | while IFS='|' read -r path wr; do
						json_out_param_name "$path" "$wr"
					done
				fi
				return 0
			fi

			# Tree emission only preloads snapshots overlapping this prefix;
			# no dm_preload_base is needed for schema-only requests.
			DM_QUERY_PREFIX="$param"
			DM_QUERY_NL="$nl"

			# exact leaf or object handling when path lacks trailing dot
			local tree="$root"
			if dm_tree_exact "$tree" "$param"; then
				line="$DM_TREE_LINE"
				ty=${line##*|}
				wr=${line#*|}; wr=${wr%%|*}
				if [ "$ty" != "-" ]; then
					json_out_param_name "$param" "$wr"
					return 0
				fi
			else
				case "$param" in
					*.) ;;
					*)
						if dm_tree_exact "$tree" "${param}."; then
							param="${param}."
						else
							json_out_fault "$param" "9005"; return 0
						fi ;;
				esac
			fi

			out=$(dm_tree_list "$tree" "$param" "$nl")
			if [ -z "$out" ]; then
				# Exact object with no children still succeeded? Return empty list.
				if dm_tree_exact "$tree" "$param"; then
					return 0
				fi
				json_out_fault "$param" "9005"
				return 0
			fi
			printf '%s\n' "$out" | while IFS='|' read -r path wr; do
				json_out_param_name "$path" "$wr"
			done
			;;
		notification)
			case "$param" in
				InternetGatewayDevice.*|InternetGatewayDevice.) root="098" ;;
				Device.*|Device.) root="181" ;;
				*) json_out_fault "$param" "9005"; return 0 ;;
			esac
			if dm_tree_exact "$root" "$param"; then
				:
			else
				case "$param" in
					*.) json_out_fault "$param" "9005"; return 0 ;;
					*)
						if dm_tree_exact "$root" "${param}."; then
							param="${param}."
						else
							json_out_fault "$param" "9005"; return 0
						fi ;;
				esac
			fi
			dm_notify_lookup "$param"
			json_out_param_notification "$param" "$DM_NOTIF"
			;;
		*)
			json_out_fault "$param" "9003"
			;;
	esac
}

handle_set() {
	local class="$1" param="$2" arg="$3"
	local root="" line wr ty canon

	dm_preload_base
	case "$class" in
		value)
			case "$param" in
				InternetGatewayDevice.*|InternetGatewayDevice.) root="098" ;;
				Device.*|Device.) root="181" ;;
				*) json_out_fault "$param" "9005"; return 0 ;;
			esac
			if ! dm_tree_exact "$root" "$param"; then
				json_out_fault "$param" "9005"; return 0
			fi
			line="$DM_TREE_LINE"
			wr=${line#*|}; wr=${wr%%|*}
			ty=${line##*|}
			if [ "$ty" = "-" ]; then
				json_out_fault "$param" "9005"; return 0
			fi
			if [ "$wr" != "1" ]; then
				json_out_fault "$param" "9008"; return 0
			fi
			if ! dm_validate_value "$ty" "$arg"; then
				json_out_fault "$param" "9007"; return 0
			fi
			if [ "$root" = "098" ]; then
				if ! dm_098_to_canon "$param"; then
					json_out_fault "$param" "9005"; return 0
				fi
				canon="$DM_CANON"
			else
				canon="$param"
			fi
			dm_stage_set "$param" "$canon" "$arg"
			;;
		notification)
			case "$arg" in
				0|1|2) ;;
				*) json_out_fault "$param" "9003"; return 0 ;;
			esac
			case "$param" in
				InternetGatewayDevice.*|InternetGatewayDevice.) root="098" ;;
				Device.*|Device.) root="181" ;;
				*) json_out_fault "$param" "9005"; return 0 ;;
			esac
			if ! dm_tree_exact "$root" "$param"; then
				case "$param" in
					*.) json_out_fault "$param" "9005"; return 0 ;;
					*)
						if dm_tree_exact "$root" "${param}."; then
							param="${param}."
						else
							json_out_fault "$param" "9005"; return 0
						fi ;;
				esac
			fi
			dm_stage_notif "$param" "$arg"
			;;
		*)
			json_out_fault "$param" "9003"
			;;
	esac
}

handle_apply() {
	local class="$1" arg="$2"
	dm_preload_base
	case "$class" in
		value)
			dm_apply_sets
			;;
		notification)
			dm_apply_notifications
			;;
		object)
			# Core does not wait for a response on apply object.
			:
			;;
		download)
			handle_apply_download
			;;
		service)
			# Called at end of every session; nothing to flush.
			:
			;;
	esac
}

# ---------------------------------------------------------------------------
# Value change monitoring
# ---------------------------------------------------------------------------

dm_has_notifications() {
	local line
	[ -r "$TR069_NOTIFY_FILE" ] || return 1
	while IFS= read -r line; do
		case "$line" in ''|'#'*) continue ;; esac
		return 0
	done < "$TR069_NOTIFY_FILE"
	return 1
}

# Build leaf list into $DM_CACHE/notified.list as "notif|path"
dm_build_notified_list() {
	local list="$DM_CACHE/notified.list" line n p root path w
	: > "$list"
	[ -r "$TR069_NOTIFY_FILE" ] || return 0
	while IFS= read -r line; do
		case "$line" in ''|'#'*) continue ;; esac
		n=${line%% *}
		p=${line#* }
		[ -n "$p" ] || continue
		case "$n" in 1|2) ;; *) continue ;; esac
		case "$p" in
			*.)
				case "$p" in
					InternetGatewayDevice.*) root="098" ;;
					Device.*) root="181" ;;
					*) continue ;;
				esac
				dm_preload_base
				dm_tree_list "$root" "$p" 0 | while IFS='|' read -r path w; do
					printf '%s|%s\n' "$n" "$path" >> "$list"
				done
				;;
			*)
				printf '%s|%s\n' "$n" "$p" >> "$list"
				;;
		esac
	done < "$TR069_NOTIFY_FILE"
}

handle_update_value_change() {
	local n p val
	dm_has_notifications || return 0
	dm_preload_base
	dm_build_notified_list
	[ -s "$DM_CACHE/notified.list" ] || return 0
	while IFS='|' read -r n p; do
		[ -n "$p" ] || continue
		if dm_get_requested "$p"; then
			dm_notify_baseline_set "$p" "$DM_VAL"
		fi
	done < "$DM_CACHE/notified.list"
}

handle_check_value_change() {
	local n p val type
	dm_has_notifications || return 0
	dm_preload_base
	dm_build_notified_list
	[ -s "$DM_CACHE/notified.list" ] || return 0
	while IFS='|' read -r n p; do
		[ -n "$p" ] || continue
		if ! dm_get_requested "$p"; then continue; fi
		val="$DM_VAL"; type="$DM_TYPE"
		if dm_notify_baseline_get "$p"; then
			if [ "$DM_BASE_VAL" != "$val" ]; then
				json_out_value_change "$p" "$val" "$n" "$type"
				dm_notify_baseline_set "$p" "$val"
			fi
		else
			dm_notify_baseline_set "$p" "$val"
		fi
	done < "$DM_CACHE/notified.list"
}
