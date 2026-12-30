# -*- mode: sh; sh-shell: bash; indent-tabs-mode: nil; tab-width: 2 -*-
# vim: ft=bash:et:ts=2:sts=2:sw=2
# code: language=bash insertSpaces=true tabSize=2
# shellcheck shell=bash disable=SC2148,SC2034
#
# 56-termux-sshd: key-only policy for the Termux sshd (Termux).
#
# Sourced by bin/system-setup. Helpers (st::*) come from setup/lib/setup-lib.sh.

MODULE_DESC="Termux: key-only sshd policy (does not start sshd)"
MODULE_PROFILES=(termux)
MODULE_DOC="docs/setup/termux.md"

declare -r TX_PREFIX="${PREFIX:-/data/data/com.termux/files/usr}"
declare -r TX_SSHD_DROPIN="${TX_PREFIX}/etc/ssh/sshd_config.d/10-hardening.conf"
declare -r TX_SSHD_CONTENT="# Managed by dotfiles: setup/modules/56-termux-sshd.sh
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no"

module_run() {
  if ! st::have_cmd sshd; then
    st::war "sshd not found (run '00-termux-base' first)"
    return 0
  fi

  st::file_content "${TX_SSHD_DROPIN}" "${TX_SSHD_CONTENT}"

  # No lockout risk (the local terminal always works), so only a hint. Which
  # keys may log in is a per-device decision and stays manual.
  if [[ -s "${HOME}/.ssh/authorized_keys" ]]; then
    st::skip "authorized_keys present"
  else
    st::war "${HOME}/.ssh/authorized_keys is empty: nobody can log in yet"
  fi
}
