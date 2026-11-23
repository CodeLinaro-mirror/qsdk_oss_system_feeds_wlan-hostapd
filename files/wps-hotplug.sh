#!/bin/sh

wps_catch_credentials() {
	local iface ifaces ifc ifname ssid encryption key radio radios mld mlds
	local found=0

	. /usr/share/libubox/jshn.sh
	ubus -S -t 30 listen wps_credentials | while read creds; do
		json_init
		json_load "$creds"
		json_select wps_credentials || continue
		json_get_vars ifname ssid key encryption
		local ifcname="$ifname"
		json_init
		json_load "$(ubus -S call network.wireless status)"
		json_get_keys radios
		for radio in $radios; do
			json_select $radio
			json_select interfaces
			json_get_keys ifaces
			for ifc in $ifaces; do
				json_select $ifc
				json_get_vars ifname
				[ "$ifname" = "$ifcname" ] && {
					credfile="/etc/wireless/wps_creds-${ifname}.conf"
					if ! grep -q "ssid=\"$ssid\"" "$credfile" 2>/dev/null; then
						mkdir -p /etc/wireless
						cat >> "$credfile" <<EOF
network={
	scan_ssid=1
	ssid="$ssid"
	psk="$key"
	key_mgmt=WPA-PSK SAE SAE-EXT-KEY
	proto=RSN
	ieee80211w=1
}
EOF
					fi
					# If MLD section exists, update the MLD section with the same SSID,
					# encryption and key that the iface section will be updated with
					mlds="$(ubus -S call uci get "{\"config\":\"wireless\", \"type\":\"wifi-iface\", \
								\"match\": { \"device\": \"$radio\", \"encryption\": \"wps\" } }" \
								2>/dev/null | jsonfilter -e '@.values.*.mld' | sort -u)"
					for mld in $mlds; do
						uci -q get wireless."$mld" >/dev/null || continue
						uci set wireless."$mld".ssid="$ssid"
						uci set wireless."$mld".key="$key"
						uci set wireless."$mld".encryption="$encryption"
					done
					ubus -S call uci set "{\"config\":\"wireless\", \"type\":\"wifi-iface\",		\
								\"match\": { \"device\": \"$radio\", \"encryption\": \"wps\" },	\
								\"values\": { \"encryption\": \"$encryption\", 			\
										\"ssid\": \"$ssid\", 				\
										\"key\": \"$key\" } }"
					ubus -S call uci commit '{"config": "wireless"}'
					ubus -S call uci apply
				}
				json_select ..
			done
			json_select ..
			json_select ..
		done
	done
}

if [ "$ACTION" = "released" ] && [ "$BUTTON" = "wps" ]; then
	# If the button was pressed for 3 seconds or more, trigger WPS on
	# wpa_supplicant only, no matter if hostapd is running or not.  If
	# was pressed for less than 3 seconds, try triggering on
	# hostapd. If there is no hostapd instance to trigger it on or WPS
	# is not enabled on them, trigger it on wpa_supplicant.
	if [ "$SEEN" -lt 3 ] ; then
		wps_done=0
		ubusobjs="$( ubus -S list hostapd.* )"
		for ubusobj in $ubusobjs; do
			ubus -S call $ubusobj wps_start && wps_done=1
		done
		[ $wps_done = 0 ] || return 0
	fi
	wps_done=0
	ubusobjs="$( ubus -S list wpa_supplicant.* )"
	for ubusobj in $ubusobjs; do
		ifname="$(echo "$ubusobj" | cut -d'.' -f2)"
		if [ -e "/var/run/wpa_supplicant-${ifname}.conf.is_multiap" ]; then
			multi_ap_profile="$(ubus -S call uci get "{
				\"config\": \"wireless\",
				\"type\": \"wifi-iface\",
				\"match\": {
					\"mode\": \"sta\",
					\"ifname\": \"$ifname\"
				}
			}" 2>/dev/null | jsonfilter -e '@.values.*.multi_ap_profile' | head -n 1)"

			if [ -n "$multi_ap_profile" ]; then
				ubus -S call "$ubusobj" wps_start "{ \"multi_ap\": $multi_ap_profile }" && wps_done=1
			else
				ubus -S call "$ubusobj" wps_start "{ \"multi_ap\": 1 }" && wps_done=1
			fi
		else
			ubus -S call "$ubusobj" wps_start && wps_done=1
		fi
	done
	[ $wps_done = 0 ] || wps_catch_credentials &
fi

return 0
