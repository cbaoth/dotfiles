# -*- mode: sh; sh-shell: bash; indent-tabs-mode: nil; tab-width: 2 -*-
# vim: ft=bash:et:ts=2:sts=2:sw=2
# code: language=bash insertSpaces=true tabSize=2
# shellcheck shell=bash disable=SC2148,SC2034,SC2016
#
# 57-wifi-resume: unload the Qualcomm ath12k Wi-Fi driver around suspend.
#
# SC2034: MODULE_* is read by bin/system-setup, which sources this file.
# SC2016: the helper script below is literal text, its $vars expand at run time.
#
# Sourced by bin/system-setup. Helpers (st::*) come from setup/lib/setup-lib.sh.

MODULE_DESC="Reload the ath12k Wi-Fi driver across suspend/hibernate (resume bug)"
MODULE_PROFILES=(desktop)
MODULE_DOC="docs/troubleshooting/ath12k-resume-failure.md"

# A systemd unit pulled in by sleep.target, not a system-sleep hook. The hook
# this module installed until 2026-12 sat in /etc/systemd/system-sleep/, which
# systemd-sleep(8) on this host (systemd 261) does not list: the driver resumed
# in place on every resume since 2026-10 and the hook never logged a line. A
# unit is the mechanism systemd-sleep(8) recommends, and the journal records
# every start/stop, so "did it run?" is answerable.
declare -r WIFI_OLD_HOOK="/etc/systemd/system-sleep/50-ath12k-reload"
declare -r WIFI_HELPER="/usr/local/sbin/ath12k-sleep"
declare -r WIFI_UNIT_NAME="ath12k-sleep.service"
declare -r WIFI_UNIT="/etc/systemd/system/${WIFI_UNIT_NAME}"

# pre: unload, so the card is initialised from scratch on resume instead of
# being asked to wake from a low-power state it does not survive.
# post: load again. The driver needs large physically contiguous buffers
# (order-8, 1 MiB) for its DMA rings; after days of uptime memory can be too
# fragmented for that (2026-12-19: "failed to init DP: -12"). Compacting memory
# first makes that allocation likely to succeed; one retry covers the rest.
# Every outcome is logged (journalctl -t ath12k-sleep).
declare -r WIFI_HELPER_CONTENT='#!/bin/sh
# Managed by dotfiles: setup/modules/57-wifi-resume.sh -- do not edit by hand.
# Docs: docs/troubleshooting/ath12k-resume-failure.md
# Usage: ath12k-sleep pre|post   (called by ath12k-sleep.service)

log() { logger -t ath12k-sleep "$*"; }
compact() { echo 1 > /proc/sys/vm/compact_memory 2> /dev/null || true; }
# A bound device with a net interface means the probe got all the way through.
has_iface() { ls -d /sys/bus/pci/drivers/ath12k_wifi7_pci/*/net > /dev/null 2>&1; }

case "$1" in
  pre)
    if modprobe -r ath12k_wifi7 ath12k; then
      log "pre: driver unloaded"
    else
      log "pre: unload FAILED, the driver will resume in place"
      exit 1
    fi
    ;;
  post)
    for try in 1 2; do
      compact
      modprobe ath12k_wifi7 || log "post: modprobe FAILED (try ${try})"
      i=0
      while [ "${i}" -lt 20 ]; do
        if has_iface; then
          log "post: driver loaded, interface up (try ${try})"
          exit 0
        fi
        sleep 0.5
        i=$((i + 1))
      done
      log "post: no interface 10s after load (try ${try})"
      modprobe -r ath12k_wifi7 ath12k 2> /dev/null
    done
    log "post: giving up, no Wi-Fi (recover: wifi-driver-reload)"
    exit 1
    ;;
  *)
    echo "usage: ath12k-sleep pre|post" >&2
    exit 2
    ;;
esac'

# StopWhenUnneeded + RemainAfterExit: started before sleep.target is reached,
# stopped (ExecStop) as soon as sleep.target goes away again after resume.
declare -r WIFI_UNIT_CONTENT="# Managed by dotfiles: setup/modules/57-wifi-resume.sh -- do not edit by hand.
# Docs: docs/troubleshooting/ath12k-resume-failure.md
[Unit]
Description=Unload the ath12k Wi-Fi driver across sleep (resume bug)
Before=sleep.target
StopWhenUnneeded=yes

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=${WIFI_HELPER} pre
ExecStop=${WIFI_HELPER} post

[Install]
WantedBy=sleep.target"

module_run() {
  # Gate on the hardware, not just the profile: other desktops (Intel/MediaTek
  # cards) have nothing to unload, and the unit would only log noise.
  if [[ ! -d /sys/bus/pci/drivers/ath12k_wifi7_pci ]]; then
    st::skip "no ath12k_wifi7 device bound on this host"
    return 0
  fi

  # The old hook would unload the driver a second time if the systemd version
  # here ever does run /etc hooks; one mechanism only.
  if [[ -e "${WIFI_OLD_HOOK}" ]]; then
    st::run "remove old sleep hook ${WIFI_OLD_HOOK}" -- sudo rm -f "${WIFI_OLD_HOOK}"
  else
    st::noop "old sleep hook already gone"
  fi

  local -i before="${ST_CHANGED:-0}"
  st::file_content "${WIFI_HELPER}" "${WIFI_HELPER_CONTENT}" 0755
  st::file_content "${WIFI_UNIT}" "${WIFI_UNIT_CONTENT}" 0644
  if (( "${ST_CHANGED:-0}" > before )); then
    st::run "reload systemd units" -- sudo systemctl daemon-reload
  fi

  if systemctl is-enabled --quiet "${WIFI_UNIT_NAME}" 2> /dev/null; then
    st::noop "${WIFI_UNIT_NAME} already enabled"
  else
    st::run "enable ${WIFI_UNIT_NAME}" -- sudo systemctl enable "${WIFI_UNIT_NAME}"
  fi
}
