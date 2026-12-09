# -*- mode: sh; sh-shell: bash; indent-tabs-mode: nil; tab-width: 2 -*-
# vim: ft=bash:et:ts=2:sts=2:sw=2
# code: language=bash insertSpaces=true tabSize=2
# shellcheck shell=bash disable=SC2148,SC2034
#
# 45-keyd: Extend layer (hold CapsLock) via keyd, config in /etc/keyd.
#
# Copies setup/files/keyd/extend.conf to /etc/keyd/ (a copy, not a link: root
# must not depend on a user's clone) and keeps keyd.service enabled. The
# config's [ids] lists every host's keyboard, so a new host only needs its ID
# added there. Try config changes with `keyd-test` before running this.
#
# Debian/Ubuntu ship the binary as keyd.rvaiya; the service is keyd.service.
# The package enables and starts the service itself; without a config keyd
# grabs nothing.
#
# SC2034: MODULE_* is read by bin/system-setup, which sources this file.
#
# Sourced by bin/system-setup. Helpers (st::*) come from setup/lib/setup-lib.sh.

MODULE_DESC="keyd: Extend layer on CapsLock (/etc/keyd/extend.conf)"
MODULE_PROFILES=(desktop)
MODULE_DOC="docs/setup/extend-layer.md"
MODULE_HOSTS=(motoko puppet)

declare -r KEYD_SRC="${ST_SETUP_DIR}/files/keyd/extend.conf"
declare -r KEYD_DST="/etc/keyd/extend.conf"

module_run() {
  st::apt_install keyd

  # /etc/keyd is not readable for users on motoko, so every check needs sudo.
  # keyd-test swaps /etc/keyd and restores it on a timer; deploying now would
  # be overwritten by that restore.
  if sudo test -d /etc/keyd/.keyd-test; then
    st::war "a keyd-test is active (or was interrupted): run 'keyd-test --revert' first, then re-run"
    return 0
  fi

  local -i changed=0
  if sudo cmp -s "${KEYD_SRC}" "${KEYD_DST}"; then
    st::noop "already up to date: ${KEYD_DST}"
  else
    st::run "install ${KEYD_DST}" -- \
      sudo install -D -m 0644 -o root -g root "${KEYD_SRC}" "${KEYD_DST}" && changed=1
  fi

  local conf
  while IFS= read -r conf; do
    [[ "${conf}" != "${KEYD_DST}" ]] || continue
    st::war "unexpected config ${conf} (keyd loads every *.conf; a device ID may be in only one)"
  done < <(sudo find /etc/keyd -maxdepth 1 -name '*.conf' 2>/dev/null)

  if [[ "$(systemctl is-enabled keyd 2>/dev/null)" == enabled ]]; then
    st::noop "keyd.service already enabled"
  else
    st::run "enable keyd.service" -- sudo systemctl enable keyd
  fi

  # restart, not reload: also starts a stopped service.
  if (( changed )) || ! systemctl -q is-active keyd; then
    st::run "restart keyd.service" -- sudo systemctl restart keyd
  else
    st::noop "keyd.service already running with this config"
  fi
}
