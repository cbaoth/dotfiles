# -*- mode: sh; sh-shell: bash; indent-tabs-mode: nil; tab-width: 2 -*-
# vim: ft=bash:et:ts=2:sts=2:sw=2
# code: language=bash insertSpaces=true tabSize=2
# shellcheck shell=bash disable=SC2148,SC2034
#
# 00-termux-base: System upgrade, base packages and zsh login shell (Termux).
#
# Sourced by bin/system-setup. Helpers (st::*) come from setup/lib/setup-lib.sh.

MODULE_DESC="Termux: package upgrade, base packages, zsh as login shell"
MODULE_PROFILES=(termux)
MODULE_DOC="docs/setup/termux.md"

module_run() {
  st::apt_update

  local -i upgradable
  upgradable="$(apt-get -s upgrade 2>/dev/null | grep -c '^Inst ' || true)"
  if (( upgradable == 0 )); then
    st::noop "no packages to upgrade"
  else
    st::run "upgrade ${upgradable} package(s)" -- apt-get upgrade -y
  fi

  st::apt_install_list termux

  # Termux's chsh only writes the ~/.termux/shell symlink.
  if [[ "$(readlink "${HOME}/.termux/shell" 2>/dev/null)" == */zsh ]]; then
    st::noop "zsh is already the login shell"
  else
    st::run "set zsh as the login shell" -- chsh -s zsh
  fi
}
