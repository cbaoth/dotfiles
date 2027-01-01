#!/usr/bin/env bash
# -*- mode: sh; sh-shell: bash; indent-tabs-mode: nil; tab-width: 2 -*-
# vim: ft=bash:et:ts=2:sts=2:sw=2
# code: language=bash insertSpaces=true tabSize=2
# shellcheck shell=bash disable=SC2034
# SC2034: some globals (BASE_* windows, allowance ledger vars) are produced here
# but consumed by the sourced bedtime-lib.sh, which shellcheck cannot follow.
#
# Force system shutdown at a configured bedtime.
# For installation and configuration, see README.md or run: sudo ./install.sh

# {{{ = COMMONS ==============================================================
# -e: exit on error
# -u: treat unset variables as an error
# -o pipefail: return exit code of the last command in the pipeline that failed
set -euo pipefail  # Fail if any command in a pipeline fails

# Global constants
declare -ri VERBOSITY_DEFAULT=0

# File descriptor for the flock guard (assigned by _acquire_lock).
declare LOCK_FD=""

# Global variables
declare CONFIG_FILE="/etc/bedtime-shutdown.conf"
declare DRY_RUN=false
declare LOGFILE=""   # Set via --logfile or BSS_LOGFILE config variable
declare SCRIPT_USER=""
SCRIPT_USER=$(whoami 2>/dev/null || echo "unknown")
declare -i VERBOSITY=$VERBOSITY_DEFAULT  # Effective verbosity after config/CLI merge
declare -i VERBOSITY_CLI=0               # Tracks CLI-requested verbosity before config merge
declare SCRIPT_DIR=""
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Shared helpers (logging, _do, time math, PAM render). Prefer a repo-local copy
# (when running from the repo) over the deployed one, so tests use the edited lib.
declare _lib=""
for _lib in "${SCRIPT_DIR}/bedtime-lib.sh" /opt/bin/bedtime-lib.sh; do
  # shellcheck source=/dev/null
  [[ -r "$_lib" ]] && { source "$_lib"; break; }
done
unset _lib
if ! command -v __log >/dev/null 2>&1; then
  printf "bedtime-lib.sh not found (looked in %s and /opt/bin); exiting.\n" "$SCRIPT_DIR" >&2
  exit 1
fi
# }}} = COMMONS ==============================================================

# {{{ = ARGUMENT PARSING =====================================================
# Loop through arguments
while [[ "$#" -gt 0 ]]; do
  case $1 in
    -c|--config)
      [[ -z "$2" ]] && { _log_error "No config file specified after [$1]. Exiting ..."; exit 1; }
      [[ ! -f "$2" ]] && { _log_error "Config file [$2] not found. Exiting ..."; exit 1; }
      CONFIG_FILE="$2"; shift
    ;;
    -l|--logfile)
      [[ -z "$2" ]] && { _log_error "No logfile specified after [$1]. Exiting ..."; exit 1; }
      LOGFILE="$2"; shift
    ;;
    -n|--dry-run|--no-act)
      DRY_RUN=true
    ;;
    -v|-vv|-vvv|-vvvv)
      VERBOSITY_CLI=$((VERBOSITY_CLI + ${#1} - 1))
    ;;
    -q|--quiet)
      VERBOSITY_CLI=0
    ;;
    -h|--help)
      cat <<EOL
Usage: $(basename "$0") [OPTIONS]

Options:
  -c, --config FILE        Specify an alternative configuration file (default: /etc/bedtime-shutdown.conf).
  -l, --logfile FILE       Write log output to specified file (overrides BSS_LOGFILE from config).
  -n, --no-act, --dry-run  Log shutdown command instead of executing it; all other logic executes normally.
  -v, --verbose            Increase verbosity level (can be specified multiple times, in short: -vvvv for full trace)
  -q, --quiet              Suppress debug output.
  -h, --help               Show this help message.

Verbosity Levels:
  0 (default)  Standard output
  1            Info output
  2            Debug output
  3            Debug output with set -v (shows commands before expansion)
  4            Debug output with set -x (shows command execution with expansions)
EOL
      exit 0
    ;;
    *)
      _log_error "Unknown parameter [$1]. Exiting ..."
      exit 1
    ;;
  esac
  shift
done
# }}} = ARGUMENT PARSING =====================================================

# Failsafe first: lift the PAM block even if the config below fails to load.
_failsafe_release_pam

# {{{ = LOAD CONFIGURATION ===================================================
# Ensure config file exists and is readable, then source it
if [[ -f "$CONFIG_FILE" ]]; then
  _log_debug "Loading configuration file: $CONFIG_FILE"
  # In dry-run mode, check if config file is readable
  if [[ ! -r "$CONFIG_FILE" ]]; then
    _log_error "Config file [$CONFIG_FILE] is not readable by current user. Run as root or use --config to specify a readable config file. Exiting ..."
    exit 1
  fi
  # shellcheck source=/etc/bedtime-shutdown.conf disable=SC1091
  source "$CONFIG_FILE"  # SC1091: only available when installed, only readable by root
else
  _log_error "Configuration file [$CONFIG_FILE] not found. Exiting ..."
  exit 1
fi

# Use BSS_LOGFILE from config if --logfile was not specified via CLI and config variable is set
[[ -z "$LOGFILE" && -n "${BSS_LOGFILE:-}" ]] && LOGFILE="$BSS_LOGFILE"

# Ensure logfile is writable if specified
if [[ -n "$LOGFILE" ]]; then
  # Check if we can write to the logfile or its directory
  if [[ -f "$LOGFILE" && ! -w "$LOGFILE" ]]; then
    if [[ "$DRY_RUN" == "true" ]]; then
      _log_warn "Logfile [$LOGFILE] is not writable in dry-run mode. Disabling logfile."
      LOGFILE=""
    else
      _log_error "Logfile [$LOGFILE] is not writable. Exiting ..."
      exit 1
    fi
  elif [[ ! -f "$LOGFILE" ]]; then
    LOGDIR=$(dirname "$LOGFILE")
    if [[ ! -w "$LOGDIR" ]]; then
      if [[ "$DRY_RUN" == "true" ]]; then
        _log_warn "Logfile directory [$LOGDIR] is not writable in dry-run mode. Disabling logfile."
        LOGFILE=""
      else
        _log_error "Logfile directory [$LOGDIR] is not writable. Exiting ..."
        exit 1
      fi
    fi
  fi
fi

# Log to file if configured
[[ -n "$LOGFILE" ]] && _log_info "Start logging to file: $LOGFILE"
# }}} = LOAD CONFIGURATION ===================================================

# {{{ = PRECONDITIONS ========================================================
# Ensure script is run as root
if [[ $EUID -ne 0 ]]; then
  if [[ "$DRY_RUN" != "true" ]]; then
    _log_error "This script must be run as root (except in dry-run mode). Exiting ..."
    exit 1
  fi
  _log_debug "Running in dry-run mode as non-root user."
else
  _log_debug "Running as root user."
fi

# {{{ = CONFIG VALIDATION & VERBOSITY MERGE ==================================
# Validate optional verbosity minimum from config (default 0) and merge with CLI
declare -ri CONFIG_VERBOSITY_MIN=${BSS_VERBOSITY_MIN:-$VERBOSITY_DEFAULT}

if ! [[ "$CONFIG_VERBOSITY_MIN" =~ ^[0-9]+$ ]]; then
  _log_error "Invalid BSS_VERBOSITY_MIN ['$CONFIG_VERBOSITY_MIN'] - must be an integer between 0 and 4. Exiting ..."
  exit 1
fi

if (( CONFIG_VERBOSITY_MIN < 0 || CONFIG_VERBOSITY_MIN > 4 )); then
  _log_error "Invalid BSS_VERBOSITY_MIN [$CONFIG_VERBOSITY_MIN] - must be between 0 and 4. Exiting ..."
  exit 1
fi

# Effective verbosity is the higher of config min and CLI request
VERBOSITY=$(( VERBOSITY_CLI > CONFIG_VERBOSITY_MIN ? VERBOSITY_CLI : CONFIG_VERBOSITY_MIN ))
_log_debug "Effective verbosity: $VERBOSITY (config min=$CONFIG_VERBOSITY_MIN, cli=$VERBOSITY_CLI)"

# Apply debug options based on final verbosity
if [[ "$VERBOSITY" -ge 3 ]]; then
  set -v  # Print commands before expansion
fi
if [[ "$VERBOSITY" -ge 4 ]]; then
  set -x  # Print commands with expansions (debug mode)
fi
# }}} = CONFIG VALIDATION & VERBOSITY MERGE ==================================

# {{{ = INITIALIZATION =======================================================
# Get the user ID of BSS_USER_NAME (loaded from config)
if [[ -z "$BSS_USER_NAME" ]]; then
  _log_error "BSS_USER_NAME not set in config. Exiting ..."
  exit 1
fi

# Get the user ID of BSS_USER_NAME
declare USER_ID=""
USER_ID=$(id -u "$BSS_USER_NAME")
declare -r USER_ID
_log_debug "Resolved user '$BSS_USER_NAME' to UID $USER_ID"

_log_debug "DRY_RUN: $DRY_RUN, VERBOSITY: $VERBOSITY"

if [[ "$DRY_RUN" == "true" ]]; then
  _log "DRY RUN MODE: Shutdown commands will be logged but not executed"
fi

# Sleep mode for zones at level "suspend". An invalid value falls back to
# suspend (with a warning) instead of aborting: a typo must not disable the zones.
case "${BSS_SLEEP_MODE:=suspend}" in
  suspend|hibernate|hybrid-sleep|suspend-then-hibernate) ;;
  *)
    _log_warn "Invalid BSS_SLEEP_MODE ['$BSS_SLEEP_MODE'] - must be one of: suspend, hibernate, hybrid-sleep, suspend-then-hibernate; using suspend."
    BSS_SLEEP_MODE=suspend
    ;;
esac

# Settings of the old window model; BSS_ZONES replaces them.
for _old in BSS_SHUTDOWN_START BSS_SHUTDOWN_END BSS_SLEEP_START BSS_SLEEP_END BSS_TAMPER_START BSS_TAMPER_END \
    BSS_KILL_ROOT_SHELLS_START BSS_PAM_SUDO_DEFAULT BSS_PAM_SUDO_EXTENDED BSS_ALLOWANCE_RESET_TIME; do
  if [[ -n "${!_old:-}" ]]; then _log_warn "Config: $_old is obsolete and ignored (see BSS_ZONES)."; fi
done
unset _old

# Echo config var NAME as a non-negative integer, or DEFAULT (with a warning) if
# it is set to anything else: a typo must not abort the tick (no sleep at all).
_uint_or_default() {
  local -r name=$1 def=$2
  local -r val="${!name:-$def}"
  if [[ "$val" =~ ^[0-9]+$ ]]; then
    printf '%d' "$(( 10#$val ))"
  else
    _log_warn "Invalid $name ['$val'] - must be a non-negative integer; using $def." >&2
    printf '%d' "$def"
  fi
}
BSS_SLEEP_GRACE=$(_uint_or_default BSS_SLEEP_GRACE 180)
BSS_SLEEP_REGRACE=$(_uint_or_default BSS_SLEEP_REGRACE 30)
BSS_WAKE_LIMIT=$(_uint_or_default BSS_WAKE_LIMIT 0)
BSS_WAKE_LIMIT_MINUTES=$(_uint_or_default BSS_WAKE_LIMIT_MINUTES 15)
_log_debug "Sleep: mode=${BSS_SLEEP_MODE}, grace=${BSS_SLEEP_GRACE}s, regrace=${BSS_SLEEP_REGRACE}s, wake limit=${BSS_WAKE_LIMIT}/${BSS_WAKE_LIMIT_MINUTES}m)"

# Lockscreen zones: grace before the lock, and what an unlocked (or unlockable)
# session gets. An invalid fallback means suspend, never "nothing".
BSS_LOCK_GRACE=$(_uint_or_default BSS_LOCK_GRACE 60)
case "${BSS_LOCKSCREEN_FALLBACK:=suspend}" in
  suspend|shutdown) ;;
  *)
    _log_warn "Invalid BSS_LOCKSCREEN_FALLBACK ['$BSS_LOCKSCREEN_FALLBACK'] - must be suspend or shutdown; using suspend."
    BSS_LOCKSCREEN_FALLBACK=suspend
    ;;
esac
# Seconds the lock sequence waits for the lock screen to come up (tests: 0).
declare -i LOCK_VERIFY_S=10
_bss_test_env BSS_TEST_LOCK_WAIT && LOCK_VERIFY_S=$BSS_TEST_LOCK_WAIT

# The level below which a running sequence is released after its grace period
# (_exit_if_released). Lowered by the lockscreen fallback, whose suspend or
# shutdown runs in a zone below suspend.
declare -i RELEASE_BELOW=$BSS_LVL_SUSPEND
# }}} = INITIALIZATION =======================================================

# {{{ = FUNCTIONS ============================================================
# Safe wrapper for `systemctl <verb> [args...]` - respects DRY_RUN mode.
# The verb (poweroff, suspend, hibernate, ...) and its flags are chosen by the
# caller; flag differences (poweroff --ignore-inhibitors vs sleep -i) are not
# baked in here.
_power_action() {
  local -r verb=$1; shift
  local -ra args=("$@")

  if [[ "$DRY_RUN" == "true" ]]; then
    _log "[DRY-RUN] Would execute: systemctl ${verb} ${args[*]}"
    return 0
  fi

  _log "Executing: systemctl ${verb} ${args[*]}"
  systemctl "$verb" "${args[@]}"
}

# Acquires a non-blocking flock so overlapping timer ticks (e.g. while a grace
# countdown or a suspend is in flight) become safe no-ops instead of stacking.
_acquire_lock() {
  local lockfile="/run/bedtime-shutdown.lock"
  # Fall back to a user-writable path when /run is not writable (dry-run as
  # non-root), so lock behaviour can still be tested.
  if [[ ! -w "$(dirname "$lockfile")" ]]; then
    lockfile="${TMPDIR:-/tmp}/bedtime-shutdown.${SCRIPT_USER}.lock"
  fi

  if ! exec {LOCK_FD}>"$lockfile"; then
    _log_warn "Could not open lock file '$lockfile'; proceeding without lock."
    return 0
  fi

  if ! flock -n "$LOCK_FD"; then
    _log "Another instance is already running (lock '$lockfile' held). Skipping this run."
    exit 0
  fi
  _log_debug "Acquired lock: $lockfile (fd $LOCK_FD)"
}

# Sends a BEDTIME GUI notification to BSS_USER_NAME and broadcasts a message to all terminals.
# Usage: _notify_user [--urgency=LEVEL] MESSAGE...   (default: critical)
_notify_user() {
  local urgency=critical
  if [[ "${1:-}" == --urgency=* ]]; then
    urgency="${1#--urgency=}"
    shift
  fi
  local -r msg="$*"
  _log_debug "Attempting to notify user [$BSS_USER_NAME] with message: $msg"

  # 1. GUI Notification
  # Ignore failure if user is not logged in, PAM blocked notifications, etc.
  # This is async via notify-send, so no need to wait
  _log_debug "Sending GUI notification to user '$BSS_USER_NAME': $msg"
  sudo -u "$BSS_USER_NAME" DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/"${USER_ID}"/bus \
    notify-send --urgency="$urgency" "BEDTIME" "$msg" 2>/dev/null || {
    _log_warn "GUI notification to user '$BSS_USER_NAME' failed (user may not be logged in)"
  }

  # 2. Terminal Broadcast
  _log_debug "Broadcasting wall message: BEDTIME: $msg"
  wall <<<"BEDTIME: $msg" 2>/dev/null || {
    _log_warn "wall broadcast failed (no terminal sessions available)"
  }
}
# Exits the script once nothing needs suspending, powering off or locking any
# more (RELEASE_BELOW; also re-checked after a grace period, e.g. a time jump
# across a resume).
_exit_if_released() {
  _zone_level_now
  (( ZONE_LVL >= RELEASE_BELOW )) && return 0
  if _in_failsafe; then
    _log_info "Failsafe window [$(_format_time "$BSS_FAILSAFE_START") to $(_format_time "$BSS_FAILSAFE_END")]: nothing is enforced. Skipping."
  else
    _log_info "$(_format_time "$(_tamper_now)"): level $(_level_name "$ZONE_LVL"), nothing to suspend or power off."
  fi
  exit 0
}

# Exits the script if one of the emergency overrides is enabled
_exit_if_emergency_override() {
  _log_debug "Checking emergency override conditions..."

  # 1. Check for USB Label (Hardware Key with specific LABEL is present)
  # Syntax: [[ -n "$VAR" ]] checks if variable is set and not empty
  if [[ -n "${BSS_EMERGENCY_OVERRIDE_BLOCK_DEVICE_LABEL:-}" ]]; then
    _log_debug "Checking for block device with label: $BSS_EMERGENCY_OVERRIDE_BLOCK_DEVICE_LABEL"
    # We use lsblk to check all block device labels
    if lsblk -o LABEL -n 2>/dev/null | grep -Fqx "$BSS_EMERGENCY_OVERRIDE_BLOCK_DEVICE_LABEL"; then
      _log "Emergency override triggered: Block device with label '$BSS_EMERGENCY_OVERRIDE_BLOCK_DEVICE_LABEL' detected"
      _notify_user --urgency=normal "EMERGENCY OVERRIDE: Hardware key with label '$BSS_EMERGENCY_OVERRIDE_BLOCK_DEVICE_LABEL' detected. Skipping shutdown."
      exit 0
    else
      _log_debug "No matching block device label found"
    fi
  fi

  # 2. Check for specific file on mounted media (Hardware Key with specific FILE is present)
  if [[ -n "${BSS_EMERGENCY_OVERRIDE_FILE_MEDIA_DIR:-}" ]] && [[ -n "${BSS_EMERGENCY_OVERRIDE_FILE_NAME:-}" ]]; then
    _log_debug "Checking for emergency override file '$BSS_EMERGENCY_OVERRIDE_FILE_NAME' in '$BSS_EMERGENCY_OVERRIDE_FILE_MEDIA_DIR'"
    # Only run find if the media directory actually exists (stick is mounted)
    if [[ -d "$BSS_EMERGENCY_OVERRIDE_FILE_MEDIA_DIR" ]]; then
      # Find the file on the mounted media (max depth 2 to allow for root or 1-level subdirectory)
      local -r first_override_file="$(find "$BSS_EMERGENCY_OVERRIDE_FILE_MEDIA_DIR" -maxdepth 2 -name "$BSS_EMERGENCY_OVERRIDE_FILE_NAME" -print -quit | head -n 1 2>/dev/null)"
      if [[ -n "$first_override_file" ]]; then
        _log "Emergency override triggered: File '${first_override_file}' detected"
        _notify_user --urgency=normal "EMERGENCY OVERRIDE: Hardware key with file '${first_override_file}' detected. Skipping shutdown."
        exit 0
      else
        _log_debug "No matching emergency override file found in $BSS_EMERGENCY_OVERRIDE_FILE_MEDIA_DIR"
      fi
    else
      _log_debug "Media directory '$BSS_EMERGENCY_OVERRIDE_FILE_MEDIA_DIR' not found or not mounted"
    fi
  fi

  # 3. Check for specific USB Device ID (lsusb)
  if [[ -n "${BSS_EMERGENCY_OVERRIDE_USB_ID:-}" ]]; then
    _log_debug "Checking for USB device with ID: $BSS_EMERGENCY_OVERRIDE_USB_ID"
    # Search for specific USB device ID (format: "1234:abcd")
    if lsusb -d "$BSS_EMERGENCY_OVERRIDE_USB_ID" >/dev/null 2>&1; then
      _log "Emergency override triggered: USB device '$BSS_EMERGENCY_OVERRIDE_USB_ID' detected"
      _notify_user --urgency=normal "EMERGENCY OVERRIDE: USB Device '$BSS_EMERGENCY_OVERRIDE_USB_ID' detected. Skipping shutdown."
      exit 0
    else
      _log_debug "No matching USB device found"
    fi
  fi

  _log_debug "All emergency override checks passed"
}

# Attempts to cleanly unmount specified filesystems before forced shutdown
# This is a best-effort operation to prevent dirty flags on NTFS/exFAT partitions
_cleanup_mounts() {
  # Check if cleanup is enabled
  if [[ -z "${BSS_CLEANUP_MOUNTS+x}" ]] || (( ${#BSS_CLEANUP_MOUNTS[@]} == 0 )); then
    _log_debug "Mount cleanup disabled (BSS_CLEANUP_MOUNTS is empty)"
    return 0
  fi

  _log_info "Starting mount cleanup before forced shutdown..."
  _log_debug "Cleanup settings: strategy=${BSS_CLEANUP_STRATEGY:-force-lazy}, stop_automount=${BSS_CLEANUP_STOP_AUTOMOUNT:-true}, kill_processes=${BSS_CLEANUP_KILL_PROCESSES:-true}"

  # Expand glob patterns and collect actual mount points
  local pattern
  local -a expanded mount_candidates=()
  for pattern in "${BSS_CLEANUP_MOUNTS[@]}"; do
    _log_debug "Processing pattern: $pattern"

    # Expand glob pattern while preserving literal patterns with no matches.
    mapfile -t expanded < <(compgen -G "$pattern" || true)

    if [[ "${#expanded[@]}" -eq 0 ]]; then
      _log_debug "Pattern '$pattern' matched no paths"
      # If it's not a glob pattern (no wildcards), add it directly
      if [[ ! "$pattern" =~ [*?\[] ]]; then
        mount_candidates+=("$pattern")
      fi
    else
      _log_debug "Pattern '$pattern' expanded to ${#expanded[@]} path(s)"
      mount_candidates+=("${expanded[@]}")
    fi
  done

  # Filter: Only keep paths that are actually mounted
  local -a mounted_targets=()
  local candidate
  for candidate in "${mount_candidates[@]}"; do
    if mountpoint -q "$candidate" 2>/dev/null; then
      mounted_targets+=("$candidate")
      _log_debug "Mount point confirmed: $candidate"
    else
      _log_debug "Skipping '$candidate' (not mounted or doesn't exist)"
    fi
  done

  if [[ "${#mounted_targets[@]}" -eq 0 ]]; then
    _log_info "No mounted filesystems found to clean up"
    return 0
  fi

  _log "Found ${#mounted_targets[@]} mounted filesystem(s) to unmount: ${mounted_targets[*]}"

  # =============================================================================
  # PHASE 1: Stop systemd automount units to prevent re-mounting
  # =============================================================================
  if [[ "${BSS_CLEANUP_STOP_AUTOMOUNT:-true}" == "true" ]]; then
    _log_info "PHASE 1: Stopping automount units..."
    local mount_point
    for mount_point in "${mounted_targets[@]}"; do
      local unit_name=""
      unit_name=$(systemd-escape --path --suffix=automount "$mount_point" 2>/dev/null || true)
      if [[ -n "$unit_name" ]]; then
        if systemctl is-active --quiet "$unit_name" 2>/dev/null; then
          _log_info "Stopping automount trigger: $unit_name"
          if [[ "$DRY_RUN" == "true" ]]; then
            _log "[DRY-RUN] Would execute: systemctl stop '$unit_name'"
          else
            systemctl stop "$unit_name" 2>/dev/null || _log_warn "Failed to stop automount unit: $unit_name"
          fi
        else
          _log_debug "Automount unit '$unit_name' not active"
        fi
      fi
    done
  else
    _log_debug "Skipping automount cleanup (disabled)"
  fi

  # =============================================================================
  # PHASE 2: Kill processes using the filesystems
  # =============================================================================
  if [[ "${BSS_CLEANUP_KILL_PROCESSES:-true}" == "true" ]]; then
    _log_info "PHASE 2: Terminating processes using the filesystems..."

    # Check if fuser is available
    if ! command -v fuser >/dev/null 2>&1; then
      _log_warn "fuser command not found. Skipping process termination (install 'psmisc' package)."
    else
      # SIGTERM (graceful)
      _log_info "Sending SIGTERM to processes..."
      if [[ "$DRY_RUN" == "true" ]]; then
        _log "[DRY-RUN] Would execute: fuser -k -TERM -m ${mounted_targets[*]}"
      else
        fuser -k -TERM -m "${mounted_targets[@]}" >/dev/null 2>&1 || true
        _log_debug "Waiting 1 second for graceful termination..."
        sleep 1
      fi

      # SIGKILL (forceful)
      _log_info "Sending SIGKILL to remaining processes..."
      if [[ "$DRY_RUN" == "true" ]]; then
        _log "[DRY-RUN] Would execute: fuser -k -KILL -m ${mounted_targets[*]}"
      else
        fuser -k -KILL -m "${mounted_targets[@]}" >/dev/null 2>&1 || true
        _log_debug "Waiting 1 second for kernel to release file handles..."
        sleep 1
      fi
    fi
  else
    _log_debug "Skipping process termination (disabled)"
  fi

  # =============================================================================
  # PHASE 3: Sync disk buffers BEFORE unmounting
  # =============================================================================
  _log_info "PHASE 3: Syncing buffers to disk (this may take a while)..."
  if [[ "$DRY_RUN" == "true" ]]; then
    _log "[DRY-RUN] Would execute: sync"
  else
    sync
    _log "Disk sync completed"
  fi

  # =============================================================================
  # PHASE 4: Unmount filesystems (try clean first, then force-lazy)
  # =============================================================================
  _log_info "PHASE 4: Unmounting filesystems..."
  local mount_point
  for mount_point in "${mounted_targets[@]}"; do
    _log_info "Unmounting: $mount_point"

    if [[ "$DRY_RUN" == "true" ]]; then
      _log "[DRY-RUN] Would execute: umount '$mount_point' (or umount -f -l on failure)"
      continue
    fi

    # Attempt 1: Clean unmount
    if umount "$mount_point" 2>/dev/null; then
      _log "Successfully unmounted: $mount_point"
    else
      # Attempt 2: Force + Lazy unmount
      _log_warn "Standard unmount failed for '$mount_point'. Retrying with force+lazy..."
      local -a unmount_opts
      case "${BSS_CLEANUP_STRATEGY:-force-lazy}" in
        force-lazy)
          unmount_opts=(-f -l)
          ;;
        lazy|*)
          unmount_opts=(-l)
          ;;
      esac

      if umount "${unmount_opts[@]}" "$mount_point" 2>/dev/null; then
        _log "Successfully unmounted (with ${unmount_opts[*]}): $mount_point"
      else
        _log_error "Failed to unmount '$mount_point' completely (will proceed anyway)"
      fi
    fi
  done

  # =============================================================================
  # PHASE 5: Final sync (additional safety measure)
  # =============================================================================
  if [[ ${BSS_CLEANUP_SYNC_COUNT:-2} -gt 0 ]]; then
    _log_info "PHASE 5: Final disk buffer flush (${BSS_CLEANUP_SYNC_COUNT:-2} sync calls)..."
    local -ri sync_delay="${BSS_CLEANUP_SYNC_DELAY:-1}"
    local -i i
    for ((i=1; i<=${BSS_CLEANUP_SYNC_COUNT:-2}; i++)); do
      if [[ "$DRY_RUN" == "true" ]]; then
        _log "[DRY-RUN] Would execute: sync (call $i/${BSS_CLEANUP_SYNC_COUNT:-2})"
      else
        _log_debug "Sync call $i/${BSS_CLEANUP_SYNC_COUNT:-2}"
        sync
      fi
      [[ $i -lt ${BSS_CLEANUP_SYNC_COUNT:-2} ]] && sleep "$sync_delay"
    done
  fi

  _log_info "Mount cleanup completed"
}

# Terminates interactive ROOT shells so a pre-opened `sudo -s` (or a root shell
# in tmux/TTY) cannot be used to abort the shutdown or disable the timer. Called
# via _maybe_terminate_root_shells on every tick inside its own window (see
# below), NOT only at the hard shutdown. Opt-in via BSS_KILL_ROOT_SHELLS
# (false | list | true).
# Deliberately conservative + best-effort: selects EUID-0 processes that own a
# controlling tty AND are a shell (comm in BSS_KILL_ROOT_SHELLS_COMMS) or a
# direct child of sudo/su/login, excluding this script's own tree and PID 1.
# It cannot stop a grub/rescue-shell or install-media bypass (out of scope).
_terminate_root_shells() {
  local -r mode="${BSS_KILL_ROOT_SHELLS:-false}"
  case "$mode" in
    false|"") _log_debug "Root-shell terminator disabled."; return 0 ;;
    list|true) ;;
    *) _log_warn "Invalid BSS_KILL_ROOT_SHELLS ['$mode'] (expected false|list|true); treating as false."; return 0 ;;
  esac

  local -a shell_comms
  read -r -a shell_comms <<< "${BSS_KILL_ROOT_SHELLS_COMMS:-bash zsh sh dash fish}"

  local -ri self=$$ parent=$PPID
  local -a targets=()
  local pid ppid euid tty comm
  while read -r pid ppid euid tty comm; do
    [[ "$euid" == "0" ]] || continue
    [[ -n "$tty" && "$tty" != "?" ]] || continue    # must own a controlling terminal
    (( pid == self || pid == parent || pid == 1 )) && continue

    local is_shell=false c
    for c in "${shell_comms[@]}"; do
      [[ "$comm" == "$c" ]] && { is_shell=true; break; }
    done
    if [[ "$is_shell" != true ]]; then
      local pcomm
      pcomm=$(ps -o comm= -p "$ppid" 2>/dev/null || true)
      case "$pcomm" in sudo|su|login) is_shell=true ;; esac
    fi
    [[ "$is_shell" == true ]] && targets+=("$pid")
  done < <(ps -eo pid=,ppid=,euid=,tty=,comm= 2>/dev/null || true)

  if (( ${#targets[@]} == 0 )); then
    _log_info "Root-shell terminator: no interactive root shells found."
    return 0
  fi

  if [[ "$mode" == "list" || "$DRY_RUN" == "true" ]]; then
    _log "Root-shell terminator [no-kill]: would terminate PID(s): ${targets[*]}"
    return 0
  fi

  _log "Root-shell terminator: SIGTERM to root shell PID(s): ${targets[*]}"
  kill -TERM "${targets[@]}" 2>/dev/null || true
  sleep 2

  local -a survivors=()
  for pid in "${targets[@]}"; do
    kill -0 "$pid" 2>/dev/null && survivors+=("$pid")
  done
  if (( ${#survivors[@]} > 0 )); then
    _log_warn "Root-shell terminator: SIGKILL survivors: ${survivors[*]}"
    kill -KILL "${survivors[@]}" 2>/dev/null || true
  fi

  # Drop cached sudo credentials so a fresh sudo must re-auth (which PAM blocks).
  rm -f /run/sudo/ts/* 2>/dev/null || true
}

# Runs the root-shell terminator; the caller only calls it while a zone at level
# nosudo or higher is active (so it follows sudo grants and usage limits too).
_maybe_terminate_root_shells() {
  case "${BSS_KILL_ROOT_SHELLS:-false}" in
    list|true) _terminate_root_shells ;;
    *) return 0 ;;   # false/unset/invalid: _terminate_root_shells also re-checks
  esac
}

# Sleep sequence for zone IDX: notify, wait out the sleep grace, then put the
# machine into BSS_SLEEP_MODE. There is intentionally NO force fallback - a
# failed sleep just retries on the next tick (and a later shutdown zone, or the
# wake limit, powers the machine off).
# Optional NOTE: appended to the notification; with it, the first sleep in the
# window gets only BSS_SLEEP_REGRACE (the lockscreen fallback: already warned).
_run_sleep_sequence() {
  local -ri idx=$1
  local -r note="${2:-}"
  _log "Entering SLEEP phase (mode: $BSS_SLEEP_MODE, zone $(_format_time "$(_min_to_hhmm "${ZONE_START[idx]}")")-$(_format_time "$(_min_to_hhmm "${ZONE_END[idx]}")") ${ZONE_SRC[idx]})."
  _exit_if_emergency_override
  _sleep_state_update "$(_zone_window_id "$idx")"

  # Wake limit: woken too often in this window -> power off, no user grace.
  local -ri wake_limit=${BSS_WAKE_LIMIT:-0} wakes=${#SLEEP_WAKES[@]}
  if (( wake_limit > 0 && wakes >= wake_limit )); then
    _log_warn "Wake limit reached (${wakes} wakes within ${BSS_WAKE_LIMIT_MINUTES:-15} min): powering off."
    BSS_GRACE_PERIOD_USER=0
    _run_shutdown_sequence "wake limit"
    return 0
  fi

  # Full grace only the first time; after a wake just long enough for the
  # devices to come back up before suspending again.
  local -i grace=$BSS_SLEEP_GRACE
  if [[ "$SLEEP_REENTRY" == true || -n "$note" ]]; then
    grace=${BSS_SLEEP_REGRACE:-30}
  fi

  local warning="" reason
  reason="zone $(_format_time "$(_min_to_hhmm "${ZONE_START[idx]}")")-$(_format_time "$(_min_to_hhmm "${ZONE_END[idx]}")")"
  case "${ZONE_SRC[idx]}" in
    break) warning=" Session limit: break until $(_usage_until_text)." reason="session limit, break until $(_usage_until_text)" ;;
    daily) warning=" Daily limit reached: blocked until $(_format_time "${BSS_DAY_RESET:-05:00}")." reason="daily limit" ;;
  esac
  [[ -n "$note" ]] && warning+=" ${note}" reason+=", ${note}"
  (( wake_limit > 0 && wakes > 0 )) && warning+=" Wake ${wakes}/${wake_limit}: at ${wake_limit} the machine powers off."
  _publish_action suspend "$grace" "$reason"
  _log "Notifying user. Sleep grace period: ${grace} seconds (wakes: ${wakes})"
  _notify_user "Going to sleep in ${grace} seconds (${BSS_SLEEP_MODE}). Save your work.${warning}"

  if (( grace > 0 )); then
    _log_info "Waiting ${grace} seconds before sleeping..."
    sleep "$grace"
    # Re-check: abort only if we have reached the safe zone; otherwise honour
    # the promised sleep (a mid-grace time jump is handled by the next tick).
    _exit_if_released
    _exit_if_emergency_override
  fi

  _log "Sleep grace period complete. Initiating ${BSS_SLEEP_MODE}."
  _notify_user "Going to sleep now (${BSS_SLEEP_MODE})!"

  # -i | --check-inhibitors=no: sleep despite inhibitors (e.g. Caffeine).
  _power_action "$BSS_SLEEP_MODE" -i || \
    _log_warn "systemctl ${BSS_SLEEP_MODE} returned non-zero; will retry next tick."
}

# Lockscreen sequence for zone IDX: lock the session once per occurrence of the
# zone, keep it locked, and end every other session of the user. Unlocked
# after that (or not lockable at all: no compositor, a TTY in front, the lock
# hook missing) -> BSS_LOCKSCREEN_FALLBACK. Nobody logged in at the machine is
# as good as locked (_hold_unattended).
_run_lockscreen_sequence() {
  local -ri idx=$1
  local id state session
  id=$(_zone_window_id "$idx")
  local -r id
  local -r zone="zone $(_format_time "$(_min_to_hhmm "${ZONE_START[idx]}")")-$(_format_time "$(_min_to_hhmm "${ZONE_END[idx]}")")"
  RELEASE_BELOW=$BSS_LVL_LOCKSCREEN
  _exit_if_emergency_override

  if session=$(_locked_session); then
    [[ "$(_lockscreen_state_get "$id")" == established ]] || {
      _log "Lockscreen ${zone}: session ${session} is locked."
      [[ "$(_screen_gate_state)" == on ]] \
        || _log_warn "Screen gate is not in ${BSS_SCREEN_GATE_PAM:-$BSS_SCREEN_GATE_PAM_DEFAULT}: an unlock in this zone means $(_zone_fallback "$idx")."
      _lockscreen_state_set "$id" established
    }
    _terminate_other_sessions "$session"
    return 0
  fi

  if _desk_unattended; then _hold_unattended "$id" "$zone"; return 0; fi

  state=$(_lockscreen_state_get "$id")
  if [[ -n "$state" ]]; then
    _log_warn "Lockscreen ${zone}: session not locked (state: ${state})."
    _lockscreen_fallback "$idx" "screen unlocked in the lockscreen zone."
    return 0
  fi

  # First tick of this occurrence: warn, wait, lock.
  _lockscreen_state_set "$id" requested
  _publish_action lockscreen "$BSS_LOCK_GRACE" "$zone"
  _log "Entering LOCKSCREEN phase (${zone}). Lock grace period: ${BSS_LOCK_GRACE} seconds."
  _notify_user "Locking the screen in ${BSS_LOCK_GRACE} seconds (${zone}). Other sessions will be closed."
  if (( BSS_LOCK_GRACE > 0 )); then
    sleep "$BSS_LOCK_GRACE"
    _exit_if_released
    _exit_if_emergency_override
  fi

  if ! session=$(_locked_session); then
    # Logged out during the grace period.
    if _desk_unattended; then _hold_unattended "$id" "$zone"; return 0; fi
    if ! session=$(_active_user_graphical_session); then
      _log_warn "Lockscreen ${zone}: no graphical session of ${BSS_USER_NAME} in front, nothing to lock."
      _lockscreen_fallback "$idx" "no lockable session."
      return 0
    fi
    _log "Locking session ${session}."
    _do loginctl lock-session "$session" || _log_warn "loginctl lock-session ${session} failed."
    local -i waited=0
    until _screen_locked; do
      if (( waited >= LOCK_VERIFY_S )); then
        _log_warn "Lockscreen ${zone}: the screen did not lock within ${LOCK_VERIFY_S} s (lock hook missing?)."
        _lockscreen_fallback "$idx" "the screen could not be locked."
        return 0
      fi
      sleep 1; waited+=1
    done
    session=$(_locked_session) || session=""
  fi
  _log "Lockscreen ${zone}: session ${session} is locked."
  _lockscreen_state_set "$id" established
  [[ -n "$session" ]] && _terminate_other_sessions "$session"
  return 0
}

# Lockscreen zone (window ID, text ZONE) with nobody logged in at the machine:
# nothing to lock, so it stays on for its services. Remote sessions end as they
# do behind the lock screen. The zone counts as established: a local session that
# shows up later in the same zone must be locked, or it gets the fallback.
_hold_unattended() {
  local -r id=$1 zone=$2
  [[ "$(_lockscreen_state_get "$id")" == established ]] || {
    _log "Lockscreen ${zone}: nobody is logged in at this machine, nothing to lock."
    _lockscreen_state_set "$id" established
  }
  _terminate_other_sessions ""
}

# Run the fallback of lockscreen zone IDX (its fallback=, else
# BSS_LOCKSCREEN_FALLBACK; NOTE: why).
_lockscreen_fallback() {
  local -ri idx=$1
  local -r note=$2
  if [[ "$(_zone_fallback "$idx")" == shutdown ]]; then
    _run_shutdown_sequence "lockscreen zone: ${note}"
  else
    _run_sleep_sequence "$idx" "$note"
  fi
}

# End every interactive session of BSS_USER_NAME (TTY, ssh) except KEEP. Only
# class user*: the systemd --user manager and background sessions stay. So do
# pure ssh tunnels (nobody works in them, and services may depend on them);
# checked every tick, so one that starts a shell later is ended then.
_terminate_other_sessions() {
  local -r keep=$1
  local id type class remote
  while read -r id type class remote; do
    [[ "$id" == "$keep" ]] && continue
    [[ "$class" == user* ]] || continue
    if [[ "$remote" == yes ]] && _session_is_tunnel "$id"; then
      _log_debug "Lockscreen zone: keeping session ${id} (ssh tunnel only)."
      continue
    fi
    _log "Lockscreen zone: ending session ${id} (type ${type}, remote ${remote})."
    _do loginctl terminate-session "$id" || _log_warn "loginctl terminate-session ${id} failed."
  done < <(_user_sessions)
}

# Shutdown sequence: the original hard-shutdown ladder (graceful -> optional
# mount cleanup -> forced poweroff). REASON is shown by bedtime-overlay.
_run_shutdown_sequence() {
  local -r reason="${1:-}"
  _exit_if_emergency_override

  _log "All safety checks passed. Proceeding with shutdown sequence."

  # 1. Notifications & User Grace Period
  _publish_action shutdown "$BSS_GRACE_PERIOD_USER" "$reason"
  _log "Notifying user. Grace period: ${BSS_GRACE_PERIOD_USER} seconds"
  _notify_user "Shutting down in ${BSS_GRACE_PERIOD_USER} seconds. Save your work."

  if [[ "$BSS_GRACE_PERIOD_USER" -gt 0 ]]; then
    _log_info "Waiting ${BSS_GRACE_PERIOD_USER} seconds before proceeding to shutdown..."
    sleep "$BSS_GRACE_PERIOD_USER"
    # Run all checks again in case conditions have changed (e.g., system suspended -> "time jump")
    _exit_if_released
    _exit_if_emergency_override
  fi

  # 2. Shutdown Sequence
  _log "User grace period complete. Proceeding to shutdown."
  _notify_user "Shutting down now!"

  # Stage 1: Polite but firm (Ignore Inhibitors, Non-blocking)
  # -i | --ignore-inhibitors: Ignore inhibitors (e.g. "stay awake" apps like Caffeine)
  # --no-block: Send the command and returns IMMEDIATELY (asynchronous), don't wait for response.
  _log_info "Stage 1 (Polite): Initiating graceful shutdown..."
  _power_action poweroff --ignore-inhibitors --no-block

  # Stage 2: System Grace Period (Wait for graceful shutdown)
  # Skip if BSS_GRACE_PERIOD_SYSTEM is set to 0 or less.
  if [[ $BSS_GRACE_PERIOD_SYSTEM -gt 0 ]]; then
    _log_info "Waiting ${BSS_GRACE_PERIOD_SYSTEM} seconds for graceful shutdown..."
    sleep "$BSS_GRACE_PERIOD_SYSTEM"
    # Run all checks again in case conditions have changed (e.g., system suspended -> "time jump")
    _exit_if_released
    _exit_if_emergency_override

    # Stage 3: Pre-shutdown Cleanup (Best-effort unmount)
    # Attempt to cleanly unmount specified filesystems to prevent dirty flags
    _cleanup_mounts

    # Stage 4: Nuclear Option (Force Force)
    # If we are still running, instantly "pull the power plug" (software equivalent).
    # -ff | --force --force (doubled): Tell the kernel to "power off" immediately
    # This bypasses all systemd shutdown scripts, unmounting, etc.
    _log "Stage 4 (Force): Forcing immediate shutdown..."
    _power_action poweroff --force --force
  else
    _log_info "System grace period is <= 0. Force fallback disabled."
  fi
}

# Grant a pending sudo-extension request if within the daily (1) + weekly limit.
# The request is a marker the user writes WITHOUT sudo (bedtime-sudo-extra); the
# limits are enforced here against the root-owned ledger, so they can't be faked.
# The marker is consumed either way (grant or deny). State globals come from
# _allowance_load; _reassert_pam (called after) renders the resulting sudo rule.
_process_sudo_request() {
  [[ "${BSS_PAM_SUDO_ENABLE:-false}" == "true" ]] || return 0
  local -r req=$(_allowance_request_file sudo)
  [[ -e "$req" ]] || return 0
  _log "Sudo-extension request found ($req)."

  if [[ "${SUDO_LAST_DAY:-}" == "${ALLOWANCE_TODAY:-}" ]]; then
    _log_info "Sudo extension already active today; ignoring duplicate request."
    _do rm -f "$req"
    return 0
  fi

  local -ri max=${BSS_PAM_SUDO_WEEKLY_MAX:-3}
  if (( SUDO_WEEK_COUNT >= max )); then
    _log_warn "Sudo extension DENIED: weekly limit reached (${SUDO_WEEK_COUNT}/${max})."
    _notify_user "Sudo extension denied: weekly limit reached (${SUDO_WEEK_COUNT}/${max})."
    _do rm -f "$req"
    return 0
  fi

  SUDO_LAST_DAY="${ALLOWANCE_TODAY}"
  SUDO_WEEK_COUNT=$(( SUDO_WEEK_COUNT + 1 ))
  _allowance_save
  _log "Sudo extension GRANTED (${SUDO_WEEK_COUNT}/${max} this week)."
  _notify_user "Sudo extension granted (${SUDO_WEEK_COUNT}/${max} this week): zones tagged '${BSS_PAM_SUDO_TAG:-sudo}' start ${BSS_PAM_SUDO_DELTA:-0} later today."
  _do rm -f "$req"
}

# Grant a pending bedtime-extension request: a FIXED postponement of the start
# of every zone tagged BSS_EXTEND_TAG. Only before such a zone has begun (a
# static postponement, not a reprieve). Daily (1) + weekly limits enforced
# against the root-owned ledger.
_process_bedtime_request() {
  [[ "${BSS_EXTEND_ENABLE:-false}" == "true" ]] || return 0
  local -r req=$(_allowance_request_file bedtime)
  [[ -e "$req" ]] || return 0
  _log "Bedtime-extension request found ($req)."

  if [[ "${BEDTIME_LAST_DAY:-}" == "${ALLOWANCE_TODAY:-}" ]]; then
    _log_info "Bedtime extension already active today; ignoring duplicate request."
    _do rm -f "$req"; return 0
  fi
  if _zone_tag_active_now "${BSS_EXTEND_TAG:-night}"; then
    _log_warn "Bedtime extension DENIED: too late (a zone tagged '${BSS_EXTEND_TAG:-night}' is already active)."
    _notify_user "Bedtime extension denied: too late - already in the bedtime window."
    _do rm -f "$req"; return 0
  fi
  local -ri max=${BSS_EXTEND_WEEKLY_MAX:-3}
  if (( BEDTIME_WEEK_COUNT >= max )); then
    _log_warn "Bedtime extension DENIED: weekly limit reached (${BEDTIME_WEEK_COUNT}/${max})."
    _notify_user "Bedtime extension denied: weekly limit reached (${BEDTIME_WEEK_COUNT}/${max})."
    _do rm -f "$req"; return 0
  fi

  BEDTIME_LAST_DAY="${ALLOWANCE_TODAY}"
  BEDTIME_WEEK_COUNT=$(( BEDTIME_WEEK_COUNT + 1 ))
  _allowance_save
  _log "Bedtime extension GRANTED (+${BSS_EXTEND_DELTA}, ${BEDTIME_WEEK_COUNT}/${max} this week)."
  _notify_user "Bedtime extension granted (+${BSS_EXTEND_DELTA} tonight; ${BEDTIME_WEEK_COUNT}/${max} this week)."
  _do rm -f "$req"
}

# Notify about usage limits: once when a limit is reached and nothing locks or
# suspends right away (the sequences explain themselves otherwise), and
# BSS_WARN_BEFORE minutes before anything locks, suspends or powers off. One tick per minute, so each
# warning fires once without any state.
_usage_warn() {
  local -ri level=$1
  (( level < BSS_LVL_LOCKSCREEN )) || return 0
  case "$USAGE_EVENT" in
    break) _notify_user "Session limit reached: break until $(_usage_until_text) ($(_level_name "$USAGE_SESSION_LVL"))." ;;
    daily) _notify_user "Daily limit reached: blocked until $(_format_time "${BSS_DAY_RESET:-05:00}") ($(_level_name "$USAGE_DAILY_LVL"))." ;;
  esac
  local next mins what reason w
  next=$(_usage_next_rise)
  [[ -n "$next" ]] || return 0
  read -r _ mins what reason <<<"$next"
  for w in "${USAGE_WARN[@]}"; do
    if (( w == mins )); then
      _log "Warning: ${what} in ${mins} min (${reason})."
      _notify_user --urgency=normal "${what^} in ${mins} min (${reason})."
      return 0
    fi
  done
}

# Publish a running grace period (WHAT, SECONDS, REASON) in the status file, so
# bedtime-overlay counts down to the second while this process sleeps.
_publish_action() {
  STATUS_ACTION=$1 STATUS_ACTION_AT=$(( $(_now_epoch) + $2 )) STATUS_ACTION_REASON=$3
  _write_status
}

# HH:MM the forced break ends.
_usage_until_text() {
  _format_time "$(_min_to_hhmm "$(_epoch_min "$USAGE_BREAK_UNTIL")")"
}

# Main function: acquire the lock, load the zones, apply grants, re-render PAM,
# then enforce the strictest zone active right now.
main() {
  # Server guard: never power off / sleep a listed server (installed by mistake).
  if _is_server_host; then
    _log_error "Host '$(_bss_hostname)' is a known server (BSS_SERVER_HOSTS); refusing to act. Uninstall bedtime-shutdown here."
    exit 0
  fi
  _acquire_lock
  _log_debug "Configuration: User=$BSS_USER_NAME, Grace periods: user=${BSS_GRACE_PERIOD_USER}s, system=${BSS_GRACE_PERIOD_SYSTEM}s, sleep=${BSS_SLEEP_GRACE}s"

  # Allowance + usage + zones + PAM, every tick: load the ledger and zones, apply
  # pending requests, count usage, then reload the zones (so a grant or a reached
  # limit applies at once), re-render time.conf and publish the status snapshot.
  _allowance_load
  _zones_load
  _process_sudo_request
  _process_bedtime_request
  _usage_tick
  _zones_load
  _zones_report_problems
  _reassert_pam
  _write_status

  _zone_level_now
  local -ri level=$ZONE_LVL idx=$ZONE_IDX
  _log_debug "Now $(_format_time "$(_tamper_now)"): level $(_level_name "$level") (zone index $idx, ${#ZONE_LEVEL[@]} zones, failsafe $(_format_time "$BSS_FAILSAFE_START")-$(_format_time "$BSS_FAILSAFE_END"))"

  # Clear lingering root shells on every tick while sudo is denied.
  if (( level >= BSS_LVL_NOSUDO )); then _maybe_terminate_root_shells; fi
  _usage_warn "$level"

  if (( level >= BSS_LVL_SHUTDOWN )); then
    _run_shutdown_sequence "zone $(_format_time "$(_min_to_hhmm "${ZONE_START[idx]}")")-$(_format_time "$(_min_to_hhmm "${ZONE_END[idx]}")")"
  elif (( level == BSS_LVL_SUSPEND )); then
    _run_sleep_sequence "$idx"
  elif (( level == BSS_LVL_LOCKSCREEN )); then
    _run_lockscreen_sequence "$idx"
  else
    _exit_if_released   # logs and exits 0
  fi
}
# }}} = FUNCTIONS ============================================================

# Invoke the main function
main
