# -*- mode: sh; sh-shell: bash; indent-tabs-mode: nil; tab-width: 2 -*-
# vim: ft=bash:et:ts=2:sts=2:sw=2
# code: language=bash insertSpaces=true tabSize=2
# shellcheck shell=bash disable=SC2148
#
# setup/lib/setup-lib.sh: Shared helpers for setup modules (st:: namespace).
#
# Sourced by bin/system-setup, which then sources each module in a subshell.
# Deliberately self-contained: system-setup runs on fresh machines where
# ~/lib/commons.sh has not been linked yet (dotfiles-link may not have run).
#
# Every st::* mutation honours ST_DRY_RUN and bumps ST_CHANGED only when it
# actually changes something. A module that reports 0 changes on a re-run is
# the definition of idempotent here.

# {{{ = STATE ================================================================

# Set by bin/system-setup before sourcing a module.
declare -i ST_DRY_RUN="${ST_DRY_RUN:-0}"
declare ST_PROFILE="${ST_PROFILE:-}"  # --profile as given/resolved; see st::profile
declare -i ST_CHANGED=0   # mutations actually applied (or would be, in dry-run)
declare -i ST_SKIPPED=0   # no-ops: already in the desired state
declare -i ST_FAILED=0    # steps that ran and returned non-zero

# ST_FAILED exists because a module's exit status is the status of its LAST
# command, so a step failing in the middle used to vanish: the run reported
# "N changed" and exited 0 while an apt upgrade had actually errored out. The
# summary is the whole contract here — it has to be able to say "this broke".

# }}} = STATE ================================================================

# {{{ = LOGGING ==============================================================

# Colours degrade to empty strings on dumb/absent terminals.
if [[ -n "${TERM:-}" && "${TERM}" != *dumb* ]] && command -v tput >/dev/null 2>&1; then
  ST_C_RESET="$(tput sgr0)"
  ST_C_BOLD="$(tput bold)"
  ST_C_DIM="$(tput dim)"
  ST_C_RED="$(tput setaf 1)"
  ST_C_GREEN="$(tput setaf 2)"
  ST_C_YELLOW="$(tput setaf 3)"
  ST_C_BLUE="$(tput setaf 4)"
else
  ST_C_RESET="" ST_C_BOLD="" ST_C_DIM="" ST_C_RED="" ST_C_GREEN="" ST_C_YELLOW="" ST_C_BLUE=""
fi
declare -r ST_C_RESET ST_C_BOLD ST_C_DIM ST_C_RED ST_C_GREEN ST_C_YELLOW ST_C_BLUE

# section header, e.g. a module starting
st::hdr() {
  printf '\n%s==>%s %s%s%s\n' \
    "${ST_C_BLUE}" "${ST_C_RESET}" "${ST_C_BOLD}" "$*" "${ST_C_RESET}"
}

# something is about to change / has changed
st::msg() {
  printf '  %s+%s %s\n' "${ST_C_GREEN}" "${ST_C_RESET}" "$*"
}

# already in the desired state — the quiet, boring, good case
st::skip() {
  printf '  %s.%s %s%s%s\n' \
    "${ST_C_DIM}" "${ST_C_RESET}" "${ST_C_DIM}" "$*" "${ST_C_RESET}"
}

st::war() {
  printf '  %s!%s %s\n' "${ST_C_YELLOW}" "${ST_C_RESET}" "$*" >&2
}

st::err() {
  printf '  %sx%s %s\n' "${ST_C_RED}" "${ST_C_RESET}" "$*" >&2
}

# }}} = LOGGING ==============================================================

# {{{ = EXECUTION ============================================================

# Run a command, unless in dry-run. Counts as a change either way.
# Usage: st::run DESCRIPTION -- CMD..
# Note the counter order: ST_CHANGED is bumped only AFTER the command succeeds,
# so "changed" means changed rather than attempted.
st::run() {
  local desc="$1"; shift
  [[ "${1:-}" == "--" ]] && shift

  if (( ST_DRY_RUN )); then
    (( ST_CHANGED++ ))
    st::msg "${desc} ${ST_C_DIM}[dry-run: $*]${ST_C_RESET}"
    return 0
  fi

  st::msg "${desc}"
  local -i rc=0
  "$@" || rc=$?
  if (( rc != 0 )); then
    (( ST_FAILED++ ))
    st::err "failed (exit ${rc}): ${desc}"
    return "${rc}"
  fi
  (( ST_CHANGED++ ))
  return 0
}

# Same, but the command is a shell string (needed for pipes/redirects/heredocs).
# Prefer st::run where possible — this one can't be checked by shellcheck.
st::run_sh() {
  local -r desc="$1"
  local -r cmd="$2"

  if (( ST_DRY_RUN )); then
    (( ST_CHANGED++ ))
    st::msg "${desc} ${ST_C_DIM}[dry-run: ${cmd}]${ST_C_RESET}"
    return 0
  fi

  st::msg "${desc}"
  local -i rc=0
  bash -c "${cmd}" || rc=$?
  if (( rc != 0 )); then
    (( ST_FAILED++ ))
    st::err "failed (exit ${rc}): ${desc}"
    return "${rc}"
  fi
  (( ST_CHANGED++ ))
  return 0
}

# Record a no-op (already correct). Keeps the change counter honest.
st::noop() {
  (( ST_SKIPPED++ ))
  st::skip "$*"
}

# Grep stdin without the SIGPIPE trap.
#
# `some_cmd | grep -q PAT` is a landmine under `set -o pipefail`: grep -q exits
# the instant it matches, some_cmd gets SIGPIPE (141), and pipefail turns the
# whole pipeline non-zero — so a *successful* match reports failure. It only
# bites on producers big enough not to fit the pipe buffer (fc-list does), which
# makes it a wonderfully intermittent bug. Draining the input avoids it.
# Usage: some_cmd | st::grep_q [GREP_OPTS..] PATTERN
st::grep_q() {
  grep "$@" >/dev/null
}

# }}} = EXECUTION ============================================================

# {{{ = PACKAGE LISTS ========================================================

# Read a setup/packages/<name>.list into the named array.
# Blank lines and #-comments are stripped.
# Usage: st::read_list NAME ARRAY_NAME
#
# The internal array is _st_items, NOT the obvious 'pkgs': callers pass an array
# they declared locally, and a same-named local here would shadow the very
# variable the nameref points at (bash resolves namerefs through dynamic scope).
st::read_list() {
  local -r list_name="$1"
  local -r out_var="$2"
  local -r file="${ST_SETUP_DIR}/packages/${list_name}.list"

  if [[ ! -f "${file}" ]]; then
    st::err "package list not found: ${file}"
    return 1
  fi

  local -a _st_items=()
  local line
  while IFS= read -r line || [[ -n "${line}" ]]; do
    # strip comments: '#' at line start or after whitespace only, so a '#'
    # inside an entry survives (nix flake refs: nixpkgs#foo)
    [[ "${line}" =~ ^[[:space:]]*# ]] && continue
    line="${line%%[[:space:]]#*}"
    line="${line#"${line%%[![:space:]]*}"}"  # ltrim
    line="${line%"${line##*[![:space:]]}"}"  # rtrim
    [[ -z "${line}" ]] && continue
    _st_items+=("${line}")
  done < "${file}"

  # shellcheck disable=SC2178  # nameref to the caller's array
  local -n _st_out="${out_var}"
  # shellcheck disable=SC2034
  _st_out=("${_st_items[@]}")
}

# }}} = PACKAGE LISTS ========================================================

# {{{ = APT ==================================================================

# Privilege prefix for apt: Termux has no sudo, its prefix is owned by the user.
declare -a ST_SUDO=(sudo)

# Real packages that provide a given virtual package name (empty if not virtual).
st::apt_providers() {
  apt-cache showpkg "$1" 2>/dev/null \
    | sed -n '/^Reverse Provides:/,$p' | tail -n +2 | awk 'NF { print $1 }'
}

# Does apt have a real (installable) record for this name, as opposed to it
# being merely a virtual name that something else Provides?
st::apt_is_real() {
  apt-cache show "$1" 2>/dev/null | st::grep_q '^Filename:'
}

# Is the package installed?
#
# Virtual packages are the trap here. `exiftool` and `p7zip-full` have no real
# package record any more — they are only Provides: of libimage-exiftool-perl
# and 7zip. dpkg-query will therefore NEVER report them installed, so a naive
# check makes apt reinstall them on every single run and the "0 changed on
# re-run" contract silently dies. Worse, p7zip-full still shows as installed on
# machines that upgraded through the transitional package, so the bug only
# appears on a FRESH box — exactly where it is least visible.
st::apt_installed() {
  local -r pkg="$1"

  dpkg-query -W -f='${db:Status-Status}' "${pkg}" 2>/dev/null \
    | st::grep_q -x 'installed' && return 0

  # Not a real installed package — but if it is a virtual name, it counts as
  # installed when any of its providers is.
  local provider
  while read -r provider; do
    [[ -z "${provider}" ]] && continue
    dpkg-query -W -f='${db:Status-Status}' "${provider}" 2>/dev/null \
      | st::grep_q -x 'installed' && return 0
  done < <(st::apt_providers "${pkg}")

  return 1
}

# Could apt install this name at all — real package, or a virtual name with at
# least one provider?
st::apt_available() {
  st::apt_is_real "$1" && return 0
  [[ -n "$(st::apt_providers "$1")" ]]
}

# Install only the packages that are actually missing — this is what makes a
# re-run report zero changes instead of handing everything to apt again.
#
# Unavailable packages are warned about and skipped rather than failing the
# batch: one bad name in a list would otherwise abort the install of every
# other package alongside it, and lists are shared across profiles/releases.
#
# Prefer the st::apt_install / st::apt_install_recommends wrappers below.
# Usage: st::apt_install_opts APT_OPT PKG..
st::apt_install_opts() {
  local -r apt_opt="$1"; shift

  local -a missing=() unavailable=()
  local pkg providers
  for pkg in "$@"; do
    # Nudge virtual names towards their real package. st::apt_installed copes
    # with them, but a list that says what it means is worth having.
    if ! st::apt_is_real "${pkg}"; then
      providers="$(st::apt_providers "${pkg}" | tr '\n' ' ')"
      [[ -n "${providers}" ]] \
        && st::war "'${pkg}' is a virtual package — prefer the real name: ${providers% }"
    fi

    if st::apt_installed "${pkg}"; then
      (( ST_SKIPPED++ ))
    elif ! st::apt_available "${pkg}"; then
      unavailable+=("${pkg}")
    else
      missing+=("${pkg}")
    fi
  done

  (( ${#unavailable[@]} > 0 )) \
    && st::war "not available in apt, skipped: ${unavailable[*]}"

  if (( ${#missing[@]} == 0 )); then
    st::skip "all ${#} apt packages already installed"
    return 0
  fi

  st::run "install ${#missing[@]} apt package(s): ${missing[*]}" -- \
    "${ST_SUDO[@]}" apt-get install -y "${apt_opt}" "${missing[@]}"
}

# The default: no Recommends. Package lists here are meant to be explicit about
# what lands on a machine, and Recommends quietly undermine that.
# Usage: st::apt_install PKG..
st::apt_install() {
  st::apt_install_opts --no-install-recommends "$@"
}

# For the packages where the Recommends are the difference between "installed"
# and "usable". winehq-stable is the reason this exists: its Recommends carry
# gnutls, SDL2, the printing stack and half the font handling, and WineHQ's own
# instructions say --install-recommends for exactly that reason. Use sparingly.
# Usage: st::apt_install_recommends PKG..
st::apt_install_recommends() {
  st::apt_install_opts --install-recommends "$@"
}

# Install every package from a setup/packages/<name>.list
st::apt_install_list() {
  local -a pkgs=()
  st::read_list "$1" pkgs || return 1
  (( ${#pkgs[@]} == 0 )) && { st::skip "package list '$1' is empty"; return 0; }
  st::apt_install "${pkgs[@]}"
}

# Remove the packages that are still installed (the inverse of st::apt_install).
# Only real, dpkg-installed packages count: a removal has no use for the virtual
# name handling in st::apt_installed. Config files are kept (no --purge).
# Usage: st::apt_remove PKG..
st::apt_remove() {
  local -a present=()
  local pkg
  for pkg in "$@"; do
    if dpkg-query -W -f='${db:Status-Status}' "${pkg}" 2>/dev/null \
         | st::grep_q -x 'installed'; then
      present+=("${pkg}")
    else
      (( ST_SKIPPED++ ))
    fi
  done

  if (( ${#present[@]} == 0 )); then
    st::skip "all ${#} obsolete apt packages already absent"
    return 0
  fi

  st::run "remove ${#present[@]} obsolete apt package(s): ${present[*]}" -- \
    "${ST_SUDO[@]}" apt-get remove -y "${present[@]}"
}

# Remove every package named in a setup/packages/<name>.list
st::apt_remove_list() {
  local -a pkgs=()
  st::read_list "$1" pkgs || return 1
  (( ${#pkgs[@]} == 0 )) && { st::skip "package list '$1' is empty"; return 0; }
  st::apt_remove "${pkgs[@]}"
}

# Refresh the apt cache: once per run, and only if it is over an hour stale.
#
# Deliberately NOT counted as a change — refreshing a cache mutates nothing on
# the system, and counting it would mean every run reports at least one change,
# destroying the "a re-run reports 0 changed" contract that the whole thing
# leans on.
# Enable a foreign dpkg architecture (i386 being the only one that comes up in
# practice, for 32-bit libraries). Forces an apt refresh when it changes: the
# new architecture has no package indices until apt fetches them, so an install
# straight afterwards would fail with "unable to locate package".
# Usage: st::dpkg_add_architecture ARCH
st::dpkg_add_architecture() {
  local -r arch="$1"

  if dpkg --print-foreign-architectures 2>/dev/null | st::grep_q -x "${arch}"; then
    st::noop "dpkg foreign architecture already enabled: ${arch}"
    return 0
  fi

  st::run "enable dpkg foreign architecture: ${arch}" -- \
    sudo dpkg --add-architecture "${arch}"
  st::apt_update --force
}

declare -i ST_APT_UPDATED=0
declare -ri ST_APT_MAX_AGE=3600
# --force refreshes even on a fresh cache: use it right after changing the apt
# sources (a new mirror), where the on-disk index no longer matches reality and
# the age heuristic would wrongly declare it fresh.
st::apt_update() {
  local -i force=0
  [[ "${1:-}" == "--force" ]] && force=1

  (( ST_APT_UPDATED && ! force )) && return 0
  ST_APT_UPDATED=1

  # Termux keeps the apt state below $PREFIX.
  local root=""
  if st::is_termux; then root="${PREFIX:-/data/data/com.termux/files/usr}"; fi
  local -r stamp="${root}/var/lib/apt/periodic/update-success-stamp"
  local -r lists="${root}/var/lib/apt/lists"
  local -i age=999999
  local -r newest="${stamp}"
  # No package index at all means stale, whatever the mtimes say. Container
  # images end their apt layers with `rm -rf /var/lib/apt/lists/*`, which
  # makes the lists dir look freshly updated: without this check every package
  # is then judged "not available" and skipped with only a warning.
  local -a indices=("${lists}"/*_Packages*)
  if [[ ! -e "${indices[0]}" ]]; then
    age=999999
  elif [[ -e "${newest}" ]]; then
    age=$(( $(date +%s) - $(stat -c %Y "${newest}" 2>/dev/null || echo 0) ))
  elif [[ -d "${lists}" ]]; then
    age=$(( $(date +%s) - $(stat -c %Y "${lists}" 2>/dev/null || echo 0) ))
  fi

  if (( ! force && age < ST_APT_MAX_AGE )); then
    st::skip "apt cache is fresh (${age}s old)"
    return 0
  fi

  local -r why="$( (( force )) && printf 'forced after sources change' \
                                || printf '%ss stale' "${age}" )"
  if (( ST_DRY_RUN )); then
    st::skip "apt cache ${why} [dry-run: would apt-get update]"
    return 0
  fi
  # Not routed through st::run (that would count it as a change), so the
  # failure has to be caught by hand — a broken refresh otherwise leaves every
  # install after it acting on a stale index.
  st::skip "refreshing apt cache (${why})"
  local -i rc=0
  "${ST_SUDO[@]}" apt-get update || rc=$?
  if (( rc != 0 )); then
    (( ST_FAILED++ ))
    st::err "failed (exit ${rc}): apt cache refresh"
    return "${rc}"
  fi
  return 0
}

# }}} = APT ==================================================================

# {{{ = FLATPAK ==============================================================

st::flatpak_installed() {
  flatpak info "$1" >/dev/null 2>&1
}

st::flatpak_install() {
  local -a missing=()
  local app
  for app in "$@"; do
    if st::flatpak_installed "${app}"; then
      (( ST_SKIPPED++ ))
    else
      missing+=("${app}")
    fi
  done

  if (( ${#missing[@]} == 0 )); then
    st::skip "all ${#} flatpak app(s) already installed"
    return 0
  fi

  st::run "install ${#missing[@]} flatpak app(s): ${missing[*]}" -- \
    flatpak install -y flathub "${missing[@]}"
}

st::flatpak_install_list() {
  local -a apps=()
  st::read_list "$1" apps || return 1
  (( ${#apps[@]} == 0 )) && { st::skip "flatpak list '$1' is empty"; return 0; }
  st::flatpak_install "${apps[@]}"
}

# }}} = FLATPAK ==============================================================

# {{{ = SNAP =================================================================

# Is snapd present *and* answering? The CLI can exist where the daemon cannot
# run (WSL without systemd), so ask the daemon rather than PATH.
st::snap_available() {
  command -v snap >/dev/null 2>&1 && snap list >/dev/null 2>&1
}

st::snap_installed() {
  snap list "$1" >/dev/null 2>&1
}

# Is SNAP:PLUG connected? `snap connections` shows "-" in the Slot column for a
# disconnected plug. awk reads all input, so no SIGPIPE under pipefail.
# Usage: st::snap_connected SNAP:PLUG
st::snap_connected() {
  local -r plug="$1"
  snap connections "${plug%%:*}" 2>/dev/null \
    | awk -v p="${plug}" '$2 == p && $3 != "-" { found = 1 } END { exit !found }'
}

# Install snaps from a setup/packages/<name>.list and connect their plugs.
# Line format:  NAME [--install-opt..] [plug..]
#   words starting with --  are passed to `snap install` (--classic, --channel=…)
#   any other word          is a plug of NAME to connect (NAME:plug)
# Plugs are part of the list because strict snaps often ship with their key
# plugs disconnected; without them the app runs, just quietly crippled.
st::snap_install_list() {
  local -a lines=()
  st::read_list "$1" lines || return 1
  (( ${#lines[@]} == 0 )) && { st::skip "snap list '$1' is empty"; return 0; }

  local line name word
  local -a words=() opts=() plugs=()
  for line in "${lines[@]}"; do
    IFS=$' \t' read -r -a words <<< "${line}"
    name="${words[0]}"; opts=(); plugs=()
    for word in "${words[@]:1}"; do
      if [[ "${word}" == --* ]]; then opts+=("${word}"); else plugs+=("${word}"); fi
    done

    if st::snap_installed "${name}"; then
      st::noop "snap ${name} already installed"
    else
      st::run "install snap ${name}" -- sudo snap install "${name}" "${opts[@]}" || continue
    fi

    for word in "${plugs[@]}"; do
      if st::snap_connected "${name}:${word}"; then
        st::noop "${name}:${word} already connected"
      else
        st::run "connect ${name}:${word}" -- sudo snap connect "${name}:${word}"
      fi
    done
  done
}

# }}} = SNAP =================================================================

# {{{ = FILES ================================================================

# Ensure LINE exists in FILE (appending if absent). Root-owned files get sudo.
# Usage: st::line_in_file FILE LINE
st::line_in_file() {
  local -r file="$1"
  local -r line="$2"

  if [[ -f "${file}" ]] && grep -qxF -- "${line}" "${file}" 2>/dev/null; then
    st::noop "already present in ${file}: ${line}"
    return 0
  fi

  st::run_sh "append to ${file}: ${line}" \
    "printf '%s\n' $(printf '%q' "${line}") | ${ST_SUDO[*]} tee -a $(printf '%q' "${file}") >/dev/null"
}

# Write CONTENT to FILE only if it differs. Avoids pointless churn on re-runs.
# Usage: st::file_content FILE CONTENT [MODE]
st::file_content() {
  local -r file="$1"
  local -r content="$2"
  local -r mode="${3:-}"

  if [[ -f "${file}" ]] && [[ "$(cat "${file}" 2>/dev/null)" == "${content}" ]]; then
    st::noop "already up to date: ${file}"
    return 0
  fi

  st::run_sh "write ${file}" \
    "printf '%s\n' $(printf '%q' "${content}") | ${ST_SUDO[*]} tee $(printf '%q' "${file}") >/dev/null"
  [[ -n "${mode}" ]] && st::run "chmod ${mode} ${file}" -- "${ST_SUDO[@]}" chmod "${mode}" "${file}"
  return 0
}

# }}} = FILES ================================================================

# {{{ = PREDICATES ===========================================================

st::have_cmd() {
  command -v "$1" >/dev/null 2>&1
}

# Are we inside WSL?
st::is_wsl() {
  [[ -n "${WSL_DISTRO_NAME:-}" ]] || grep -qi microsoft /proc/version 2>/dev/null
}

# Are we inside a container (docker, podman)? Same test as IS_DOCKER in
# home/.common_env.
st::is_container() {
  [[ -f /.dockerenv || -f /run/.containerenv ]]
}

# Are we in a distro rootfs on an Android kernel (PRoot: DroidDeck,
# proot-distro)? apt and sudo may work, but there is no systemd, no kernel
# tuning and no real root. Same test as IS_PROOT in home/.common_env.
st::is_proot() {
  [[ "$(uname -r)" == *android* && -f /etc/os-release ]]
}

# Are we in Termux itself? Its own apt repos and package names, no sudo, no
# /etc/os-release: only modules that list the 'termux' profile apply. No
# 'uname -r' test: many vendor kernels do not say "android". Same test as
# IS_TERMUX.
st::is_termux() {
  [[ ! -f /etc/os-release && -d /data/data/com.termux/files/usr/bin ]]
}
if st::is_termux; then ST_SUDO=(); fi

# Is a graphical session running? Only a hint for --profile auto: it is false
# on a desktop reached via TTY/SSH. Installed packages (gnome-shell used to be
# checked) are worse: a server with leftover desktop packages looks like one.
st::is_desktop() {
  [[ -n "${WAYLAND_DISPLAY:-}${DISPLAY:-}" ]]
}

# Profile of this host from setup/hosts.list, empty if it is not listed.
st::host_profile() {
  local -r list="${ST_SETUP_DIR:-}/hosts.list"
  [[ -r "${list}" ]] || return 0
  awk -v host="$(hostname -s)" '!/^[[:space:]]*(#|$)/ && $1 == host { print $2; exit }' "${list}"
}

# Guess the profile for --profile auto: a setup/hosts.list entry wins over
# the environment hints.
st::guess_profile() {
  local listed
  listed="$(st::host_profile)"
  if [[ -n "${listed}" ]]; then
    printf '%s' "${listed}"
  elif st::is_termux; then
    printf 'termux'
  elif st::is_container; then
    printf 'container'
  elif st::is_proot; then
    printf 'proot'
  elif st::is_wsl; then
    printf 'wsl'
  elif st::is_desktop; then
    printf 'desktop'
  else
    printf 'server'
  fi
}

# The profile this run is for: the one passed via --profile, else a guess
# (e.g. when modules are named explicitly). Modules use this, not a guess of
# their own, so an explicit --profile always wins.
st::profile() {
  if [[ -n "${ST_PROFILE}" ]]; then
    printf '%s' "${ST_PROFILE}"
  else
    st::guess_profile
  fi
}

# }}} = PREDICATES ===========================================================
