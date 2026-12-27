# -*- mode: sh; sh-shell: bash; indent-tabs-mode: nil; tab-width: 2 -*-
# vim: ft=bash:et:ts=2:sts=2:sw=2
# code: language=bash insertSpaces=true tabSize=2
# shellcheck shell=bash disable=SC2148,SC2034
#
# 59-ethernet-tso: turn off TCP segmentation offload on Realtek RTL8126 NICs.
#
# SC2034: MODULE_* is read by bin/system-setup, which sources this file.
#
# Sourced by bin/system-setup. Helpers (st::*) come from setup/lib/setup-lib.sh.

MODULE_DESC="Turn off TSO on RTL8126 Ethernet (oversized frames, slow uploads)"
MODULE_PROFILES=(desktop)
MODULE_DOC="docs/troubleshooting/rtl8126-tso-slow-uploads.md"

# With TSO on, the RTL8126 (r8169 driver, kernel 7.3) sent frames larger than
# the MTU: the receiver dropped them and TCP fell back to retransmits, so 1 MiB
# took 3-5 s to upload instead of 0.5 s. Downloads were unaffected.
#
# Persisted in the NetworkManager profile (ethtool.feature-tso), which NM
# applies on every activation, so it survives reboots and link flaps. A udev
# rule would race NM; a dispatcher script would be one more file to manage.
declare -r TSO_PCI_VENDOR="0x10ec"
declare -r TSO_PCI_DEVICE="0x8126"
declare -r TSO_DRIVER="r8169"

# Interfaces with the affected chip, bound to the affected driver.
tso_ifaces() {
  local dev iface
  for dev in /sys/class/net/*/device; do
    [[ -e "${dev}" ]] || continue
    iface="${dev%/device}"; iface="${iface##*/}"
    [[ "$(< "${dev}/vendor")" == "${TSO_PCI_VENDOR}" ]] || continue
    [[ "$(< "${dev}/device")" == "${TSO_PCI_DEVICE}" ]] || continue
    [[ "$(basename "$(readlink -f "${dev}/driver")")" == "${TSO_DRIVER}" ]] || continue
    printf '%s\n' "${iface}"
  done
}

# NM profiles for $1: bound to it by name, plus whatever is active on it now
# (a profile without interface-name would otherwise be missed). One UUID a line.
tso_profiles() {
  local -r iface="$1"
  local uuid type
  {
    while IFS=: read -r uuid type; do
      [[ "${type}" == "802-3-ethernet" ]] || continue
      [[ "$(nmcli -g connection.interface-name connection show "${uuid}")" \
           == "${iface}" ]] && printf '%s\n' "${uuid}"
    done < <(nmcli -t -f UUID,TYPE connection show)
    nmcli -g GENERAL.CON-UUID device show "${iface}" 2> /dev/null
  } | awk 'NF && !seen[$0]++'
}

module_run() {
  if ! st::have_cmd nmcli || ! st::have_cmd ethtool; then
    st::skip "nmcli or ethtool missing"
    return 0
  fi

  local -a ifaces=()
  mapfile -t ifaces < <(tso_ifaces)
  if (( ${#ifaces[@]} == 0 )); then
    st::skip "no RTL8126 (${TSO_DRIVER}) interface on this host"
    return 0
  fi

  local iface uuid name
  local -a profiles=()
  for iface in "${ifaces[@]}"; do
    mapfile -t profiles < <(tso_profiles "${iface}")
    if (( ${#profiles[@]} == 0 )); then
      st::war "${iface}: no NetworkManager profile found, TSO not persisted"
    fi
    for uuid in "${profiles[@]}"; do
      name="$(nmcli -g connection.id connection show "${uuid}")"
      if [[ "$(nmcli -g ethtool.feature-tso connection show "${uuid}")" == "off" ]]; then
        st::noop "${iface}: profile '${name}' already has TSO off"
      else
        st::run "${iface}: set TSO off in profile '${name}'" -- \
          sudo nmcli connection modify "${uuid}" ethtool.feature-tso off
      fi
    done

    # The profile applies on the next activation; fix the running link now so
    # no reconnect is needed.
    if ethtool -k "${iface}" | st::grep_q -x 'tcp-segmentation-offload: on'; then
      st::run "${iface}: turn TSO off now" -- sudo ethtool -K "${iface}" tso off
    else
      st::noop "${iface}: TSO already off on the running link"
    fi
  done
}
