# -*- mode: sh; sh-shell: bash; indent-tabs-mode: nil; tab-width: 2 -*-
# vim: ft=bash:et:ts=2:sts=2:sw=2
# code: language=bash insertSpaces=true tabSize=2
# shellcheck shell=bash disable=SC2148,SC2034
#
# 06-unattended-upgrades: keep NVIDIA driver and kernel out of unattended-upgrades.
#
# SC2034: MODULE_* is read by bin/system-setup, which sources this file.
#
# Sourced by bin/system-setup. Helpers (st::*) come from setup/lib/setup-lib.sh.

MODULE_DESC="Hold NVIDIA driver + kernel back from unattended-upgrades"
MODULE_PROFILES=(desktop)
MODULE_DOC="docs/setup/unattended-upgrades.md"

# A drop-in: apt appends its list items to those of the packaged
# 50unattended-upgrades, which stays untouched.
declare -r UU_DROPIN="/etc/apt/apt.conf.d/51unattended-upgrades-hold-gpu"

# Declared with its value in one statement, see 55-sysctl.sh.
declare -r UU_DROPIN_CONTENT='// Managed by dotfiles: setup/modules/06-unattended-upgrades.sh
// Docs: docs/setup/unattended-upgrades.md
//
// A driver update breaks the GPU for new processes until a reboot, so it is
// applied by hand (pkgu, then reboot). The kernel is held with it: a new kernel
// without its matching NVIDIA module package would boot without the GPU.
// Python regexes, matched at the start of the package name. The login message
// in ~/.zshrc reads this list too (as awk regexes): keep the syntax simple.
Unattended-Upgrade::Package-Blacklist {
  "nvidia-";
  "libnvidia-";
  "xserver-xorg-video-nvidia";
  "linux-(generic|image|headers|modules|main-modules|tools)";
};'

module_run() {
  if ! st::have_cmd unattended-upgrade; then
    st::skip "unattended-upgrades is not installed"
    return 0
  fi
  # Ubuntu's driver packages only; without them there is nothing to hold.
  if ! dpkg-query -W -f='${db:Status-Status}\n' 'nvidia-driver-*' 2>/dev/null | st::grep_q -x installed; then
    st::skip "no NVIDIA driver package on this host"
    return 0
  fi
  st::file_content "${UU_DROPIN}" "${UU_DROPIN_CONTENT}" 644
}
