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

# Minimum required width of the sleep window (BSS_SLEEP_END - BSS_SLEEP_START),
# in minutes. This is a FIXED, self-contained sanity floor — deliberately NOT
# derived from the systemd timer interval. The script cannot see the .timer's
# OnCalendar cadence (it lives in the unit, not this config), so coupling the
# two would be a footgun. Keep it a plain constant.
declare -ri MIN_SLEEP_WINDOW_MIN=15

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

# Sleep phase is opt-in: enabled only when start, end, and mode are all set.
# With any of them unset the sleep path stays inert (behaviour as before).
declare SLEEP_ENABLED=false
if [[ -n "${BSS_SLEEP_START:-}" && -n "${BSS_SLEEP_END:-}" && -n "${BSS_SLEEP_MODE:-}" ]]; then
  SLEEP_ENABLED=true
fi
declare -r SLEEP_ENABLED
declare -i BSS_SLEEP_GRACE=${BSS_SLEEP_GRACE:-900}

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
BSS_SLEEP_REGRACE=$(_uint_or_default BSS_SLEEP_REGRACE 30)
BSS_WAKE_LIMIT=$(_uint_or_default BSS_WAKE_LIMIT 0)
BSS_WAKE_LIMIT_MINUTES=$(_uint_or_default BSS_WAKE_LIMIT_MINUTES 15)
_log_debug "SLEEP_ENABLED: $SLEEP_ENABLED (mode=${BSS_SLEEP_MODE:-<unset>}, grace=${BSS_SLEEP_GRACE}s, regrace=${BSS_SLEEP_REGRACE}s, wake limit=${BSS_WAKE_LIMIT}/${BSS_WAKE_LIMIT_MINUTES}m)"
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

# Resolves the current phase, echoing one of: shutdown | sleep | safe.
# Bedtime-first precedence: the shutdown window wins wherever it is active,
# so it can never be shadowed by a mis-set sleep window.
_current_phase() {
  local -r now=$(_tamper_now)
  if _in_failsafe; then
    echo "safe"
  elif _in_window "$now" "$BSS_SHUTDOWN_START" "$BSS_SHUTDOWN_END"; then
    echo "shutdown"
  elif [[ "$SLEEP_ENABLED" == "true" ]] && _in_window "$now" "$BSS_SLEEP_START" "$BSS_SLEEP_END"; then
    echo "sleep"
  else
    echo "safe"
  fi
}

# Validates the sleep-phase configuration; hard-fails on an unusable setup so
# problems surface immediately during --dry-run testing. No-op when sleep is
# disabled. Arithmetic is done in minutes-since-midnight, normalised so that
# sleep_start = 0, which collapses the midnight-wrap handling into one place.
_validate_sleep_config() {
  [[ "$SLEEP_ENABLED" == "true" ]] || return 0
  _log_debug "Validating sleep-phase configuration..."

  case "$BSS_SLEEP_MODE" in
    suspend|hibernate|hybrid-sleep|suspend-then-hibernate) ;;
    *)
      _log_error "Invalid BSS_SLEEP_MODE ['$BSS_SLEEP_MODE'] - must be one of: suspend, hibernate, hybrid-sleep, suspend-then-hibernate. Exiting ..."
      exit 1
      ;;
  esac

  local -i s_start s_end d_start d_end
  s_start=$(_hhmm_to_min "$BSS_SLEEP_START")
  s_end=$(_hhmm_to_min "$BSS_SLEEP_END")
  d_start=$(_hhmm_to_min "$BSS_SHUTDOWN_START")
  d_end=$(_hhmm_to_min "$BSS_SHUTDOWN_END")

  # Normalise every boundary onto a linear axis anchored at sleep_start (= 0).
  local -ri se=$(( ( s_end   - s_start + 1440 ) % 1440 ))
  local -ri ds=$(( ( d_start - s_start + 1440 ) % 1440 ))
  local -ri de=$(( ( d_end   - s_start + 1440 ) % 1440 ))
  # Sleep grace expressed in whole minutes (rounded up).
  local -ri grace_min=$(( ( BSS_SLEEP_GRACE + 59 ) / 60 ))

  _log_debug "Normalised (min, sleep_start=0): sleep_end=$se, shutdown_start=$ds, shutdown_end=$de, grace_min=$grace_min"

  # Ordering + non-overlap: 0 = sleep_start < sleep_end <= shutdown_start < shutdown_end
  if (( se <= 0 || se > ds || ds >= de )); then
    _log_error "Invalid sleep window: require sleep_start < sleep_end <= shutdown_start < shutdown_end (no overlap, all within one <24h arc). Got sleep=[$BSS_SLEEP_START,$BSS_SLEEP_END) shutdown=[$BSS_SHUTDOWN_START,$BSS_SHUTDOWN_END). Exiting ..."
    exit 1
  fi

  # Sleep phase, grace included, must complete before the sleep window closes.
  if (( grace_min > se )); then
    _log_error "Invalid sleep window: BSS_SLEEP_GRACE (${BSS_SLEEP_GRACE}s ≈ ${grace_min}m) does not fit inside the sleep window (${se}m). Exiting ..."
    exit 1
  fi

  # Reject a pointlessly narrow sleep window.
  if (( se < MIN_SLEEP_WINDOW_MIN )); then
    _log_error "Invalid sleep window: width ${se}m is below the minimum of ${MIN_SLEEP_WINDOW_MIN}m. Exiting ..."
    exit 1
  fi

  _log_info "Sleep-phase configuration valid: sleep=[$BSS_SLEEP_START,$BSS_SLEEP_END) mode=$BSS_SLEEP_MODE grace=${BSS_SLEEP_GRACE}s"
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
# Exits the script if we are in the "Safe Zone" (neither shutdown nor sleep).
# Used both for the initial gate and to re-check after a grace period (e.g. a
# time jump across a resume) - we abort only once fully in the safe zone.
_exit_if_safe_zone() {
  if [[ "$(_current_phase)" == "safe" ]]; then
    local -r current_time=$(_tamper_now)
    if _in_failsafe; then
      _log_info "Failsafe window [$(_format_time "$BSS_FAILSAFE_START") to $(_format_time "$BSS_FAILSAFE_END")]: nothing is enforced. Skipping."
    else
      _log_info "Current time ($(_format_time "$current_time")) is within the safe window [$(_format_time "${BSS_SHUTDOWN_END//:/}") to $(_format_time "${BSS_SHUTDOWN_START//:/}")]. Skipping."
    fi
    exit 0
  fi
  _log_debug "Current time is within an active (shutdown/sleep) window. Proceeding with checks."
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

# Echo the start (HHMM) of the currently active sudo rule - EXTENDED while
# today's sudo grant is active, else DEFAULT - so the terminator follows the
# real sudo cutoff. Deliberately narrow: only a `!AlHHMM-HHMM` times field is
# understood; anything else returns 1 (the caller warns and falls back).
_sudo_rule_start() {
  [[ "${BSS_PAM_SUDO_ENABLE:-false}" == "true" ]] || return 1
  local rule="${BSS_PAM_SUDO_DEFAULT:-}"
  _sudo_extended_active && rule="${BSS_PAM_SUDO_EXTENDED:-}"
  local times="${rule##*;}"
  times="${times//[[:space:]]/}"
  [[ "$times" =~ ^!Al(([01][0-9]|2[0-3])[0-5][0-9])-[0-9]{4}$ ]] || return 1
  printf '%s' "${BASH_REMATCH[1]}"
}

# Runs the root-shell terminator on EVERY tick within its own window
# [BSS_KILL_ROOT_SHELLS_START, BSS_SHUTDOWN_END) - independent of the sleep and
# shutdown phases. This clears lingering root shells EARLY (ideally from the sudo
# cutoff, e.g. 19:00) and repeatedly, long before any bedtime notification -
# which is when the "just stop the timer" impulse strikes and an open root shell
# is the easy way out. START=sudo derives it from the active sudo rule (so a
# sudo-extension grant moves it too); unset, or an underivable rule, falls back
# to BSS_SHUTDOWN_START.
_maybe_terminate_root_shells() {
  local -r mode="${BSS_KILL_ROOT_SHELLS:-false}"
  case "$mode" in
    list|true) ;;
    *) return 0 ;;   # false/unset/invalid: _terminate_root_shells also re-checks
  esac
  _in_failsafe && return 0

  local kstart="${BSS_KILL_ROOT_SHELLS_START:-$BSS_SHUTDOWN_START}"
  if [[ "$kstart" == "sudo" ]]; then
    if ! kstart=$(_sudo_rule_start); then
      kstart="$BSS_SHUTDOWN_START"
      _log_warn "Root-shell terminator: cannot derive start from the active sudo rule (needs BSS_PAM_SUDO_ENABLE=true and a '!AlHHMM-HHMM' times field); falling back to BSS_SHUTDOWN_START ($(_format_time "$kstart"))."
    fi
  fi
  local -r now=$(_tamper_now)
  if ! _in_window "$now" "$kstart" "$BSS_SHUTDOWN_END"; then
    _log_debug "Root-shell terminator: $(_format_time "$now") outside kill window [$(_format_time "${kstart//:/}"), $(_format_time "${BSS_SHUTDOWN_END//:/}")); skipping."
    return 0
  fi
  _terminate_root_shells
}

# Sleep sequence: notify, wait out the sleep grace, then put the machine into
# BSS_SLEEP_MODE. There is intentionally NO force fallback - a failed sleep just
# retries on the next timer tick, and self-escalates to the shutdown phase by
# time once the shutdown window opens.
_run_sleep_sequence() {
  _log "Entering SLEEP phase (mode: $BSS_SLEEP_MODE)."
  _exit_if_emergency_override
  _sleep_state_update

  # Wake limit: woken too often in this window -> power off, no user grace.
  local -ri wake_limit=${BSS_WAKE_LIMIT:-0} wakes=${#SLEEP_WAKES[@]}
  if (( wake_limit > 0 && wakes >= wake_limit )); then
    _log_warn "Wake limit reached (${wakes} wakes within ${BSS_WAKE_LIMIT_MINUTES:-15} min): powering off."
    BSS_GRACE_PERIOD_USER=0
    _run_shutdown_sequence
    return 0
  fi

  # Full grace only the first time; after a wake just long enough for the
  # devices to come back up before suspending again.
  local -i grace=$BSS_SLEEP_GRACE
  if [[ "$SLEEP_REENTRY" == true ]]; then
    grace=${BSS_SLEEP_REGRACE:-30}
  fi

  local warning=""
  (( wake_limit > 0 && wakes > 0 )) && warning=" Wake ${wakes}/${wake_limit}: at ${wake_limit} the machine powers off."
  _log "Notifying user. Sleep grace period: ${grace} seconds (wakes: ${wakes})"
  _notify_user "Going to sleep in ${grace} seconds (${BSS_SLEEP_MODE}). Save your work.${warning}"

  if (( grace > 0 )); then
    _log_info "Waiting ${grace} seconds before sleeping..."
    sleep "$grace"
    # Re-check: abort only if we have reached the safe zone; otherwise honour
    # the promised sleep (a mid-grace time jump is handled by the next tick).
    _exit_if_safe_zone
    _exit_if_emergency_override
  fi

  _log "Sleep grace period complete. Initiating ${BSS_SLEEP_MODE}."
  _notify_user "Going to sleep now (${BSS_SLEEP_MODE})!"

  # -i | --check-inhibitors=no: sleep despite inhibitors (e.g. Caffeine).
  _power_action "$BSS_SLEEP_MODE" -i || \
    _log_warn "systemctl ${BSS_SLEEP_MODE} returned non-zero; will retry next tick, or the shutdown phase takes over by time."
}

# Shutdown sequence: the original hard-shutdown ladder (graceful -> optional
# mount cleanup -> forced poweroff). Unchanged behaviour.
_run_shutdown_sequence() {
  _exit_if_emergency_override

  _log "All safety checks passed. Proceeding with shutdown sequence."

  # 1. Notifications & User Grace Period
  _log "Notifying user. Grace period: ${BSS_GRACE_PERIOD_USER} seconds"
  _notify_user "Shutting down in ${BSS_GRACE_PERIOD_USER} seconds. Save your work."

  if [[ "$BSS_GRACE_PERIOD_USER" -gt 0 ]]; then
    _log_info "Waiting ${BSS_GRACE_PERIOD_USER} seconds before proceeding to shutdown..."
    sleep "$BSS_GRACE_PERIOD_USER"
    # Run all checks again in case conditions have changed (e.g., system suspended -> "time jump")
    _exit_if_safe_zone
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
    _exit_if_safe_zone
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
  _notify_user "Sudo extension granted (${SUDO_WEEK_COUNT}/${max} this week): ${BSS_PAM_SUDO_EXTENDED}"
  _do rm -f "$req"
}

# Grant a pending bedtime-extension request: a FIXED postponement of tonight's
# sleep + shutdown. Only while still in the SAFE zone (a static postponement, not
# a mid-shutdown reprieve - checked against the BASE windows, before _apply shifts
# them). Daily (1) + weekly limits enforced against the root-owned ledger.
_process_bedtime_request() {
  [[ "${BSS_EXTEND_ENABLE:-false}" == "true" ]] || return 0
  local -r req=$(_allowance_request_file bedtime)
  [[ -e "$req" ]] || return 0
  _log "Bedtime-extension request found ($req)."

  if [[ "${BEDTIME_LAST_DAY:-}" == "${ALLOWANCE_TODAY:-}" ]]; then
    _log_info "Bedtime extension already active today; ignoring duplicate request."
    _do rm -f "$req"; return 0
  fi
  if [[ "$(_current_phase)" != "safe" ]]; then
    _log_warn "Bedtime extension DENIED: too late (already in the sleep/shutdown window)."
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

# When today's bedtime grant is active, postpone sleep + shutdown by the fixed
# delta (keep BSS_SHUTDOWN_END). Applied every tick while active. The shift is
# validated non-fatally first (subshell _validate_sleep_config); if the delta
# would collapse a window it is NOT applied and the base windows stand.
_apply_bedtime_extension() {
  _bedtime_extended_active || return 0
  local -ri delta=$(_duration_to_min "${BSS_EXTEND_DELTA:-0}")
  (( delta > 0 )) || return 0

  local new_sd new_ss new_se
  new_sd=$(_shift_hhmm "$BSS_SHUTDOWN_START" "$delta")
  if [[ "$SLEEP_ENABLED" == "true" ]]; then
    new_ss=$(_shift_hhmm "$BSS_SLEEP_START" "$delta")
    new_se=$(_shift_hhmm "$BSS_SLEEP_END" "$delta")
  fi

  if ( BSS_SHUTDOWN_START="$new_sd"
       if [[ "$SLEEP_ENABLED" == "true" ]]; then BSS_SLEEP_START="$new_ss"; BSS_SLEEP_END="$new_se"; fi
       _validate_sleep_config >/dev/null 2>&1 ); then
    BSS_SHUTDOWN_START="$new_sd"
    if [[ "$SLEEP_ENABLED" == "true" ]]; then BSS_SLEEP_START="$new_ss"; BSS_SLEEP_END="$new_se"; fi
    _log_info "Bedtime extension active (+${BSS_EXTEND_DELTA}): shutdown_start now $(_format_time "$BSS_SHUTDOWN_START"), sleep_start $(_format_time "${BSS_SLEEP_START:-0000}")."
  else
    _log_warn "Bedtime extension (+${BSS_EXTEND_DELTA}) would make an invalid window; NOT shifting tonight."
  fi
}

# Main function: acquire the lock, validate, resolve the current phase, dispatch.
main() {
  # Server guard: never power off / sleep a listed server (installed by mistake).
  if _is_server_host; then
    _log_error "Host '$(_bss_hostname)' is a known server (BSS_SERVER_HOSTS); refusing to act. Uninstall bedtime-shutdown here."
    exit 0
  fi
  _acquire_lock
  _log_info "Starting bedtime sequence..."
  _log_debug "Configuration: User=$BSS_USER_NAME, Grace periods: user=${BSS_GRACE_PERIOD_USER}s, system=${BSS_GRACE_PERIOD_SYSTEM}s, sleep=${BSS_SLEEP_GRACE}s"

  # Allowance + PAM re-assert, every tick (each piece self-gates on its *_ENABLE):
  # load the ledger, apply pending requests, re-render time.conf, publish the
  # status snapshot the bedtime-*-extra commands read.
  _allowance_load
  # Capture the BASE (config) windows before any shift, so the status snapshot
  # can show base-vs-projected and _write_status computes the projection.
  BASE_SLEEP_START="${BSS_SLEEP_START:-}"
  BASE_SLEEP_END="${BSS_SLEEP_END:-}"
  BASE_SHUTDOWN_START="${BSS_SHUTDOWN_START}"
  _process_sudo_request
  _process_bedtime_request      # safe-zone check uses the base windows (pre-shift)
  _apply_bedtime_extension      # shift sleep/shutdown if a grant is active + valid
  _reassert_pam
  _write_status

  _validate_sleep_config

  # Clear lingering root shells on every tick within the kill window - runs
  # regardless of the phase below (including the "safe" evening before sleep).
  _maybe_terminate_root_shells

  local -r phase="$(_current_phase)"
  _log_debug "Windows: now=$(_tamper_now) sleep=[${BSS_SLEEP_START:-off},${BSS_SLEEP_END:-off}) shutdown=[$BSS_SHUTDOWN_START,$BSS_SHUTDOWN_END) failsafe=[$BSS_FAILSAFE_START,$BSS_FAILSAFE_END)"
  _log_debug "Resolved phase: $phase"
  case "$phase" in
    safe)
      _exit_if_safe_zone  # logs and exits 0
      ;;
    sleep)
      _run_sleep_sequence
      ;;
    shutdown)
      _run_shutdown_sequence
      ;;
  esac
}
# }}} = FUNCTIONS ============================================================

# Invoke the main function
main
