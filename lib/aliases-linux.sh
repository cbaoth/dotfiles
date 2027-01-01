# -*- mode: sh; sh-shell: bash; indent-tabs-mode: nil; tab-width: 2 -*-
# vim: ft=bash:et:ts=2:sts=2:sw=2
# code: language=bash insertSpaces=true tabSize=2
# shellcheck shell=bash disable=SC2148,SC2139
#
# ~/lib/aliases-linux.sh: Linux-specific aliases.

# {{{ = COMMON ===============================================================
# {{{ - GENERAL --------------------------------------------------------------
# LC_COLLATE=C will sort all uppercase before all lowercase.
# uutils coreutils 0.8.0 (Ubuntu 26.04) breaks --group-directories-first for
# ALL sort modes — directories group first but are not sorted within the group.
# Fixed upstream in 5a25c70c1; drop the flag only on that known-buggy version,
# so this self-heals on package upgrade and on GNU-coreutils hosts.
# Bug: https://github.com/uutils/coreutils/issues/12393
# Fix: https://github.com/uutils/coreutils/commit/5a25c70c1
# See docs/troubleshooting/uutils-ls-group-directories-first.md
_ls_group_dirs="--group-directories-first"
if command ls --version 2>/dev/null | grep -qF '(uutils coreutils) 0.8.0'; then
  _ls_group_dirs=""
fi
# C.UTF-8, not C: same codepoint order, but uutils ls (0.12.0) also takes
# LC_COLLATE=C as "not UTF-8" and shows non-ASCII names escaped ('hall'$'\303\266''chen').
# See docs/troubleshooting/uutils-ls-collate-c-escapes.md
LS_CMD="LC_COLLATE=C.UTF-8 ls --color=auto ${_ls_group_dirs} --time-style=long-iso"
unset _ls_group_dirs
# list all files, long version with human readable file size
alias ls="$LS_CMD -aF"
alias ll="$LS_CMD -aFlh"
# list by modification time (oldest first)
alias lst="$LS_CMD -aFtr"
alias llt="$LS_CMD -aFtrlh"
# list by size (smallest first), long version with allocated space
alias lss="$LS_CMD -aFSr"
alias lls="$LS_CMD -aFSrslh"
# list . files and directories only
alias ls.="$LS_CMD -aFd .*"
alias ll.="$LS_CMD -aFdlh .*"
# list files and grep
alias lsg="ls -a | grep -Ei --color"
alias llg="ls -al | grep -Ei --color"
# }}} - GENERAL --------------------------------------------------------------

# {{{ - SYSTEM ---------------------------------------------------------------
alias fontcache-refresh="xset fp rehash; sudo fc-cache -f -v"
alias remount-exec="sudo mount -o remount,exec"
alias fsck-ntfs-clear-dirty="sudo ntfsfix --clear-dirty"
# lm-sensors
alias sensors-all='sensors'
alias sensors-drives='sensors drivetemp-scsi-* nvme-pci-* 2>/dev/null'
# list hwmon chip names with index numbers — useful for conky ${hwmon N type index} config
alias sensors-hwmon='grep . /sys/class/hwmon/hwmon*/name | sed "s|/sys/class/hwmon/hwmon||;s|/name:|\t|" | LC_ALL=C sort -n'
# }}} - SYSTEM ---------------------------------------------------------------

# {{{ - POWER MANAGEMENT -----------------------------------------------------
# See systemctl(1)
# Avoid SysV compatibility poweroff(8), reboot, and halt
alias pm-enable-all="sudo systemctl unmask sleep.target suspend.target hibernate.target hybrid-sleep.target"
alias pm-disable-all="sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target"
# Sleep: suspend-then-hibernate > suspend > hibernate (deault sequence)
alias pm-sleep="systemctl sleep"
# Suspend: to ram, power consumed
alias pm-suspend="systemctl suspend"
alias suspend="pm-suspend"
# Hibernate: to disk/swap, power off
alias pm-hibernate="systemctl hibernate"
alias hibernate="pm-hibernate"
# Suspend then Hibernate: suspend and hibernate e.g. battery low
alias pm-suspend-then-hibernate="systemctl suspend-then-hibernate"
alias suspend-then-hibernate="pm-suspend-then-hibernate"
# Hibernate and Suspend: suspend to ram and disk/swap like hibernate but power consumed
alias pm-suspend-hybrid="systemctl hybrid-sleep"
alias suspend-hybrid="pm-suspend-hybrid"

# reboot: shut kernel and reboot system
alias reboot="systemctl reboot"
# Halt: shut down kernel but power stays on
# Opposed to many SysV halt implementations that also power off
alias halt="systemctl halt"
# poweroff: shut down kernel and power off
alias poweroff="systemctl poweroff"

# List inhibitors (e.g. processes that block suspend/shutdown)
alias pm-inhibitors-list="systemd-inhibit --list"
# }}} - POWER MANAGEMENT -----------------------------------------------------

# {{{ - NETWORK --------------------------------------------------------------
alias route-newdefault='sudo route delete default; sudo route add default gw'
# shellcheck disable=SC2142  # \$2 is awk field ref, not shell positional param
alias wifi-status='nmcli d wifi list; echo; iw dev $(iw dev | awk "/Interface/{print \$2; exit}") link'
# }}} - NETWORK --------------------------------------------------------------

# {{{ - MULTIMEDIA -----------------------------------------------------------
#alias tvrec-kill='pkill -f "cat /dev/video0"'
#alias burndvd='growisofs -Z /dev/dvd -R -J'
alias midi-keyboard-output="aconnect \$(aconnect -i \
  | grep -E 'client.*Keystation Mini 32' \
  | sed -E 's/^client ([0-9]+).*/\1/') \$(aconnect -o \
  | grep -E 'client.*FLUID Synth' \
  | sed -E 's/^client ([0-9]+).*/\1/') >/dev/null \
  || printf 'Unable to connect Keystation Midi 32 to FLUYID Synth\n' >&2"
# }}} - MULTIMEDIA -----------------------------------------------------------

# {{{ - SWAY -----------------------------------------------------------------
# Reach a running sway from outside its session (TTY, SSH), where SWAYSOCK is
# unset. Here, not in aliases-linux_desktop.sh: that file is not loaded on a TTY.

# sway-sock: IPC sockets of running sway instances, newest first.
sway-sock() {
  local sock pid
  while IFS= read -r sock; do
    pid="${sock%.sock}"; pid="${pid##*.}"
    kill -0 "${pid}" 2>/dev/null && printf '%s\n' "${sock}"
  done < <(find "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}" -maxdepth 1 -type s \
             -name 'sway-ipc.*.sock' -printf '%T@ %p\n' 2>/dev/null \
             | sort -rn | cut -d' ' -f2-)
}

# swaymsg-sock ARGS..: swaymsg with SWAYSOCK set to the newest running sway,
# unless it already points to a live socket. E.g. from a TTY:
# swaymsg-sock reload
swaymsg-sock() {
  local sock="${SWAYSOCK:-}"
  if [[ ! -S "${sock}" ]]; then
    sock="$(sway-sock | head -n 1)"
    [[ -n "${sock}" ]] || { printf 'swaymsg-sock: no running sway found\n' >&2; return 1; }
  fi
  SWAYSOCK="${sock}" swaymsg "$@"
}
# }}} - SWAY -----------------------------------------------------------------

# {{{ - MISC -----------------------------------------------------------------
#alias incoming="xterm -fn edges -fb edges -T isdn-incoming -g 100x8+0-63 -e socket bateau 9444 &"
# }}} - MISC -----------------------------------------------------------------
# }}} = COMMON ===============================================================

# ...
# }}} = NON-NATIVE & CONTAINERIZATION ========================================

# {{{ - V12N & CONTAINERIZATION ----------------------------------------------
# https://en.wikipedia.org/wiki/Virtualization
# https://en.wikipedia.org/wiki/Containerization_(computing)
# ...
# }}} - V12N & CONTAINERIZATION ----------------------------------------------

# {{{ - WINDOWS COMPATIBILITY LAYER ------------------------------------------
# https://en.wikipedia.org/wiki/Compatibility_layer
# http://www.winehq.com
# https://github.com/ValveSoftware/Proton

alias winer='wine start /unix'  # run executable or location (file explorer) using unix path

# Inspect Windows PE binaries (.exe/.dll) from Linux — apt package 'readpe'.
# Named exe-* because that is what you have in hand and what you will type at
# a completion prompt; the underlying tools (peres, readpe) are impossible to
# recall from the task. pe-* duplicates exist for the same reason.
alias exe-version='peres -v'    # File Version from the PE resource directory
alias exe-info='peres -i -s'    # resource info + statistics (does NOT extract)
alias exe-headers='readpe -H'   # DOS/COFF/optional headers
alias exe-extract='peres -X'    # extract embedded resources (icons, manifests)
alias pe-version='exe-version'
alias pe-info='exe-info'
alias pe-headers='exe-headers'
# }}} - WINDOWS COMPATIBILITY LAYER ------------------------------------------

# {{{ - BINARY TRANSLATION / EMULATION ---------------------------------------
# https://en.wikipedia.org/wiki/Binary_translation
# ...
# }}} - BINARY TRANSLATION / EMULATION ---------------------------------------
# }}} = NON-NATIVE & CONTAINERIZATION ========================================

# {{{ = DISTRIBUTION SPECIFIC ================================================
# {{{ - DEB ------------------------------------------------------------------
# dpkg
if [[ -n "$(command -v dpkg 2>/dev/null)" ]]; then
  # install / configure
  alias dpi='sudo dpkg -i'
  alias dpca='sudo dpkg --configure -a' # configure unpackde but on yet configured packages (e.g. continue interrupted upgrade)
  ZSH_AUTO_REHASH_CMDS+=(dpi)

  # remove
  alias dpr='sudo dpkg -r' # remove package (keep config files)
  alias dpr!='sudo dpkg --force-all --purge' # purge package (remove including config files)

  # list
  alias dpgs='dpkg --get-selections'
  alias dpgsg='dpkg --get-selections | grep -iE --color'
  alias dpl='dpkg -l --no-pager'
  alias dplg='dpl | grep -iE --color'
  alias dpli='dpkg --get-selections --no-pager'
  alias dplig='dpli --no-pager | grep -iE --color'
fi

# apt-cache
if [[ -n "$(command -v apt-cache 2>/dev/null)" ]]; then
  alias ac="apt-cache"

  # search
  alias acs="apt-cache search"
  acsg() { apt-cache search "$@" | grep -iE --color "$@"; }
  alias acsn='apt-cache search --names-only'
  alias acsf='apt-cache search --full'
  #alias acsB='apt-cache -t buster-backports search'

  # details
  alias aci="apt-cache show"
fi

# dpkg-query
if [[ -n "$(command -v dpkg-query 2>/dev/null)" ]]; then
  # list
  alias dpq='dpkg-query -l'
  alias dpqg='dpkg-query -l | grep -iE --color'
  # shellcheck disable=SC2154  # ${Package}/${Version} are dpkg format specifiers, not shell vars
  alias dpqv=$'dpkg-query -W -f=\'${Package}\t${Version}\n\''
  alias dpqvg=$'dpkg-query -W -f=\'${Package}\t${Version}\n\' | grep -iE --color'
fi

# apt-get
if [[ -n "$(command -v apt-get 2>/dev/null)" ]]; then
  alias ag="sudo apt-get"

  # update
  alias agu!="sudo apt-get update" # apt update
  # update cache, but no more than ones per hour (if sucessfull)
  # until implemented: https://bugs.launchpad.net/ubuntu/+source/apt/+bug/1709603
  alias agu='if (( $(( $(date +%s) - $(cat "${XDG_CACHE_HOME:-$HOME/.cache}/last_apt_update" 2>/dev/null || echo 0) )) > 3600 )); then
                agu! && mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}" && date +%s > "${XDG_CACHE_HOME:-$HOME/.cache}/last_apt_update"
              else
                echo "> last apt update less than an hour ago, skipping (use agu! to force) ..."
              fi'

  # install
  alias agi='sudo apt-get install'
  alias 'agi!'='sudo apt-get install -f' # fix broken dependencies for individual packages (vs. dist-upgrade for all, fixes unmet dependencies e.g. for "packages have been kept back")
  alias agiu='sudo apt-get install --only-upgrade' # force upgrade (e.g. for early access to "upgrades have been deferred due to phasing")
  ZSH_AUTO_REHASH_CMDS+=(agi 'agi!' agiu)

  # remove
  alias agr="sudo apt-get remove"
  alias agra="sudo apt-get autoremove"
  alias agr!="sudo apt-get purge"

  # upgrade
  alias agup='agu && sudo apt-get -y upgrade && agra' # apt-get update/upgrade/auto-remove
  alias agupf='agu && sudo apt-get full-upgrade && agra' # apt-get update/(full-|dist-)upgrade/auto-remove
  ZSH_AUTO_REHASH_CMDS+=(agup agupf)
fi

# apt-mark
if [[ -n "$(command -v apt-mark 2>/dev/null)" ]]; then
  # change mark
  alias ama="sudo apt-mark auto"
  alias amm="sudo apt-mark manual"
  alias ammm="sudo apt-mark minimize-manual"
  alias amh="sudo apt-mark hold"
  alias amhu="sudo apt-mark unhold"

  # show by mark
  alias amla="apt-mark showauto"
  alias amlm="apt-mark showmanual"
  alias amlh="apt-mark showhold"
fi

# apt-file: "which package ships this file?". Paths in its index are absolute,
# so "/NAME$" matches a file name only, never a directory component.
# Searches refresh the index first (weekly), since a stale or empty index makes
# a missing file look like it exists in no package.
if [[ -n "$(command -v apt-file 2>/dev/null)" ]]; then
  alias af="apt-file"

  # update (afu! forces; afu skips if the last update is < 1 week old)
  _af_update() {
    sudo apt-file update || return
    mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}"
    date +%s > "${XDG_CACHE_HOME:-$HOME/.cache}/last_apt_file_update"
  }
  alias afu!='_af_update'
  afu() {
    local stamp="${XDG_CACHE_HOME:-$HOME/.cache}/last_apt_file_update"
    if (( $(date +%s) - $(cat "${stamp}" 2>/dev/null || echo 0) > 604800 )); then
      echo "> apt-file index older than a week (or never updated), updating ..." >&2
      _af_update || echo "> apt-file update failed, searching a stale index" >&2
    fi
  }

  # escape regex metacharacters of a literal string
  _af_re_escape() { printf '%s' "$1" | sed 's/[][\.*^$+?(){}|]/\\&/g'; }

  # search: path contains TEXT
  afs() { afu && apt-file search -i "$@"; }
  afsg() { afu && apt-file search -i "$1" | grep -iE --color "$1"; }
  # search: regex on the path
  afsr() { afu && apt-file search -i --regexp "$@"; }
  # search: file name is exactly NAME (afsn libfoo.so.1)
  afsn() { afu && apt-file search -i --regexp "/$(_af_re_escape "$1")\$"; }
  # search: file name contains TEXT (afsc fira)
  afsc() { afu && apt-file search -i --regexp "/[^/]*$(_af_re_escape "$1")[^/]*\$"; }

  # list: files in a package
  alias afl="apt-file list"
fi

# aptitude
if [[ -n "$(command -v aptitude 2>/dev/null)" ]]; then
  alias at="sudo aptitude"

  # install
  alias ati='sudo aptitude install'
  alias 'ati!'='sudo aptitude install -f'
  ZSH_AUTO_REHASH_CMDS+=(ati 'ati!')

  # remove
  alias atr="sudo aptitude remove"
  alias atra="sudo aptitude autoremove"
  alias atr!="sudo aptitude purge"
  alias atr!o='sudo aptitude purge \?obsolete'

  # upgrade
  alias atup='apu && sudo aptitude -o Aptitude::Delete-Unused=1 -y safe-upgrade'
  alias 'atup!'='apu && sudo aptitude -o Aptitude::Delete-Unused=1 upgrade'
  alias 'atup!!'='apu && sudo aptitude -o Aptitude::Delete-Unused=1 full-upgrade'
  ZSH_AUTO_REHASH_CMDS+=(atup 'atup!' 'atup!!')

  # search / list
  alias atso='aptitude search \?obsolete'
  alias atsog='aptitude search \?obsolete | grep -iE --color'

  # list — user-installed packages (manual, excluding base-priority set)
  alias amlim="aptitude search -F '%p' '~i !~M !~prequired !~pimportant !~pstandard' | LC_ALL=C sort -u"
  alias amlimg="amlim | grep -iE --color"
fi

# TODO finally decide if this is the prefered way, or if it should be removed (again)
# TODO if kept, extend to cover the scenarios above
# apt
if [[ -n "$(command -v apt 2>/dev/null)" ]]; then
  alias ap="sudo apt"

  # update
  alias apu!="sudo apt update"
  alias apu='if (( $(( $(date +%s) - $(cat "${XDG_CACHE_HOME:-$HOME/.cache}/last_apt_update" 2>/dev/null || echo 0) )) > 3600 )); then
                apu! && mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}" && date +%s > "${XDG_CACHE_HOME:-$HOME/.cache}/last_apt_update"
              else
                echo "> last apt update less than an hour ago, skipping (use apu! to force) ..."
              fi'

  # install
  alias api='sudo apt install'
  alias 'api!'='sudo apt install -f'
  ZSH_AUTO_REHASH_CMDS+=(api 'api!')
  # update
  alias apu="sudo apt update" # update package database

  # upgrade
  alias apug='sudo apt update && sudo apt -y upgrade && sudo apt autoremove' # update/upgrade/auto-remove
  ZSH_AUTO_REHASH_CMDS+=(apug)

  # search
  aps() { apt search "$@" | grep --color -vE '^$' | sed -E ':a;N;$!ba;s/\n\s+/    /g'; }
  apsg() { aps "$@" | grep -iE --color "$@"; }
  alias apsn='apt search --names-only' # search package names only
  apsnx() { apt search --names-only "^$*$"; } # search package names for an exact match only
  alias apsf='apt search --full' # search full text
  #alias apsB='apt -t buster-backports search' # search back

  # list
  alias apli="apt list --installed" # list installed packages
  alias aplig="apli | grep -iE --color" # list installed packages and grep
fi
# {{{ - DEB ------------------------------------------------------------------

# {{{ - SNAP -----------------------------------------------------------------
if [[ -n "$(command -v snap 2>/dev/null)" ]]; then
  alias sn='sudo snap'
  alias sns='snap search'
  snsg() { snap search "$@" | grep -iE --color "$@"; }
  alias sni='sudo snap install'
  alias snu='sudo snap refresh'
  alias snr='sudo snap remove'
  alias snr!='sudo snap remove --purge' # remove without keeping a snapshot of the app data
  ZSH_AUTO_REHASH_CMDS+=(sni snu)
  alias snl='snap list'
  alias snlg='snap list | grep -iE --color'
  alias snn='snap info'
  alias snh='snap changes'
fi
# }}} - SNAP -----------------------------------------------------------------

# {{{ - Flatpak --------------------------------------------------------------
if [[ -n "$(command -v flatpak 2>/dev/null)" ]]; then
  alias fp='flatpak'
  alias fps='flatpak search'
  fpsg() { flatpak search "$@" | grep -iE --color "$@"; }
  alias fpi='flatpak install'
  alias fpu='flatpak update'
  alias fpr='flatpak uninstall'
  # Uninstall incl. app data (~/.var/app/ID). Needs an app: without one,
  # --delete-data deletes the data of every app that is no longer installed.
  _fp_purge() {
    local arg
    for arg in "$@"; do
      if [[ "${arg}" != -* ]]; then
        flatpak uninstall --delete-data "$@"
        return
      fi
    done
    echo "Usage: fpr! [OPTION..] APP.." >&2
    return 1
  }
  alias fpr!='_fp_purge'
  ZSH_AUTO_REHASH_CMDS+=(fpi fpu)
  alias fpl='flatpak list'
  alias fplg='flatpak list | grep -i --color'
  alias fpn='flatpak info'
  alias fpnl='flatpak info --show-location'
  alias fph='flatpak history'
fi

# flatpak app functions: zsh-specific (compdef, whence, ${(q)}) — see aliases-linux.zsh
# }}} - Flatpak --------------------------------------------------------------

# {{{ - PACMAN ---------------------------------------------------------------
if [[ -n "$(command -v pacman 2>/dev/null)" ]]; then
  alias pmi='sudo pacman -S'
  alias pms="sudo pacman -Ss"
  pmsg() { sudo pacman -Ss "$@" | grep -iE --color "$@"; }
  alias pmr="sudo pacman -Rs"
  alias pml="pacman -Q"
  alias pmlg="pacman -Q | grep -iE --color"
  alias pmy="sudo pacman -Sy"
  alias pmu='sudo pacman -Syu'
  alias aurb="makepkg"
  alias auri='sudo pacman -U'
  aurbui() { makepkg && sudo pacman -U ./*.pkg.tar.xz; }
  ZSH_AUTO_REHASH_CMDS+=(pmi pmu auri aurbui)
fi
# }}} - PACMAN ---------------------------------------------------------------

# {{{ - PKG (*) --------------------------------------------------------------
# Aliases that combine multiple package managers
# Note: Similarly named aliases may exist for FreeBSD (pkg), this is Linux specific

# pkgu - update package database and upgrade all packages
pkgu() {
  if [[ -n "$(command -v apt 2>/dev/null)" ]]; then
    echo "> Updating and upgrading apt packages (incl. auto-remove) ..."
    agupf || echo -e "[\e[33mWARNING:\e[0m Apt update/upgrade failed]"
    echo
  fi
  if [[ -n "$(command -v snap 2>/dev/null)" ]]; then
    echo "> Updating snap packages ..."
    snu || echo -e "[\e[33mWARNING:\e[0m Snap update failed]"
    echo
  fi
  if [[ -n "$(command -v flatpak 2>/dev/null)" ]]; then
    echo "> Updating flatpak packages ..."
    fpu || echo -e "[\e[33mWARNING:\e[0m Flatpak update failed]"
    echo
  fi
  if [[ -n "$(command -v pacman 2>/dev/null)" ]]; then
    echo "> Updating and upgrading pacman packages ..."
    pmu || echo -e "[\e[33mWARNING:\e[0m Pacman update/upgrade failed]"
    echo
  fi
}
ZSH_AUTO_REHASH_CMDS+=(pkgu)

# pkgl - list installed packages from all package managers
pkgl() {
  if [[ -n "$(command -v apt 2>/dev/null)" ]]; then
    { dpli || echo -e "[\e[33mWARNING:\e[0m Apt list failed]"; } \
      |& sed -r 's/^/apt: /'
    echo
  fi
  if [[ -n "$(command -v snap 2>/dev/null)" ]]; then
    { snl || echo -e "[\e[33mWARNING:\e[0m Snap list failed]"; } \
      |& sed -r 's/^/snap: /'
    echo
  fi
  if [[ -n "$(command -v flatpak 2>/dev/null)" ]]; then
    { fpl || echo -e "[\e[33mWARNING:\e[0m Flatpak list failed]"; } \
      |& sed -r 's/^/flatpak: /'
    echo
  fi
  if [[ -n "$(command -v pacman 2>/dev/null)" ]]; then
    { pml || echo -e "[\e[33mWARNING:\e[0m Pacman list failed]"; } \
      |& sed -r 's/^/pacman: /'
    echo
  fi
}

alias pkglg='pkgl | grep -iE --color' # list installed packages from all package managers and grep
# }}} - PKG (*) --------------------------------------------------------------
# }}} = DISTRIBUTION SPECIFIC ================================================

return 0
