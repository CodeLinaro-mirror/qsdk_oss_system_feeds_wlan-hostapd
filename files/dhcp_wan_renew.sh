#!/bin/sh
#
# Copyright (c) Qualcomm Technologies, Inc. and/or its subsidiaries.
# SPDX-License-Identifier: ISC
#
# dhcp_wan_renew.sh - OpenWrt/QSDK adaptor for WAN DHCP renew after 802.1X success
#
# Deploy target:
#   /etc/802.1x/dhcp_wan_renew.sh
#
# This script is intentionally small and platform-specific.
# It is invoked by the policy layer script (8021x_action.sh).
#
# Invocation:
#   $1=<ifname> (authenticated port, for logging only)
#   RENEW_IFACES env: space separated netifd interfaces (8021x-client -r)
#
# Behavior:
#   - Trigger netifd renew for each interface in RENEW_IFACES
#     (default: wan wan6)
#   - Log OK/ERROR per interface with its device; the binding of the
#     interface to <ifname> is not checked
#   - Return non-zero if any interface is missing or renew fails

set -u

LOG_TAG="${LOG_TAG:-dhcp_wan_renew}"

AUTH_IFNAME="${1:-unknown}"
RENEW_IFACES="${RENEW_IFACES:-wan wan6}"

log_msg() {
  logger -t "$LOG_TAG" "$*"
}

# Basic sanity check
if ! command -v ubus >/dev/null 2>&1; then
  log_msg "ERROR: ubus not found"
  exit 127
fi

rc=0

for iface in $RENEW_IFACES; do
  if ! status=$(ubus call "network.interface.$iface" status 2>/dev/null); then
    log_msg "ERROR: auth=$AUTH_IFNAME renew $iface: interface not found"
    rc=1
    continue
  fi

  dev=$(echo "$status" | jsonfilter -e '@.device' 2>/dev/null)
  [ -n "$dev" ] || dev="unknown"

  if ! ubus call "network.interface.$iface" renew >/dev/null 2>&1; then
    log_msg "ERROR: auth=$AUTH_IFNAME renew $iface (device=$dev): ubus renew failed"
    rc=1
    continue
  fi

  log_msg "OK: auth=$AUTH_IFNAME renew $iface (device=$dev) triggered"
done

exit "$rc"
