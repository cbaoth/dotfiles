# -*- mode: sh; sh-shell: bash; indent-tabs-mode: nil; tab-width: 2 -*-
# vim: ft=bash:et:ts=2:sts=2:sw=2
# code: language=bash insertSpaces=true tabSize=2
# shellcheck shell=bash disable=SC2148,SC2034
#
# 00-termux-base: System upgrade, base packages, Nerd Font and zsh login shell
# (Termux).
#
# Sourced by bin/system-setup. Helpers (st::*) come from setup/lib/setup-lib.sh.

MODULE_DESC="Termux: package upgrade, base packages, Nerd Font, zsh as login shell"
MODULE_PROFILES=(termux)
MODULE_DOC="docs/setup/termux.md"

# Same release pin as 40-fonts (bump both). Termux takes exactly one font file,
# ~/.termux/font.ttf (OpenType works too); the "Mono" variant keeps icons one
# cell wide.
declare -r TX_NF_URL="https://github.com/ryanoasis/nerd-fonts/releases/download/v3.5.1/FiraMono.tar.xz"
declare -r TX_NF_SHA256="e3112075b65d9a900ef6ca562c30f1b5eb1d1a928e97de7469962ac8c45e93d6"
declare -r TX_NF_FILE="FiraMonoNerdFontMono-Regular.otf"
declare -r TX_FONT="${HOME}/.termux/font.ttf"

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

  # An existing font is left alone: it may be the user's own choice.
  if [[ -e "${TX_FONT}" ]]; then
    st::noop "Termux font already set (${TX_FONT})"
  else
    st::run_sh "install FiraMono Nerd Font as ${TX_FONT}" "
      set -euo pipefail
      tmp=\"\$(mktemp -d)\"
      trap 'rm -rf \"\${tmp}\"' EXIT
      curl -fsSL -o \"\${tmp}/font.tar.xz\" '${TX_NF_URL}'
      printf '%s  %s\\n' '${TX_NF_SHA256}' \"\${tmp}/font.tar.xz\" | sha256sum -c --quiet -
      tar -xJf \"\${tmp}/font.tar.xz\" -C \"\${tmp}\" '${TX_NF_FILE}'
      mkdir -p '${TX_FONT%/*}'
      cp \"\${tmp}/${TX_NF_FILE}\" '${TX_FONT}'
      termux-reload-settings"
  fi

  # Termux's chsh only writes the ~/.termux/shell symlink.
  if [[ "$(readlink "${HOME}/.termux/shell" 2>/dev/null)" == */zsh ]]; then
    st::noop "zsh is already the login shell"
  else
    st::run "set zsh as the login shell" -- chsh -s zsh
  fi
}
