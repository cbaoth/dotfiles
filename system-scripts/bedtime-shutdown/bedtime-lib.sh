# -*- mode: sh; sh-shell: bash; indent-tabs-mode: nil; tab-width: 2 -*-
# vim: ft=bash:et:ts=2:sts=2:sw=2
# code: language=bash insertSpaces=true tabSize=2
# shellcheck shell=bash disable=SC2148
#
# /opt/bin/bedtime-lib.sh - shared helpers for the bedtime-shutdown system.
# Sourced by bedtime-shutdown.sh (the every-minute tick) and bedtime-rearm.sh.
# It relies on these globals being declared by the sourcing script BEFORE it is
# sourced: DRY_RUN, LOGFILE, SCRIPT_USER, VERBOSITY (and, for the PAM render,
# CONFIG_FILE + the BSS_* config vars). No shebang: this file is sourced, not run.

# {{{ = LOGGING ==============================================================
# Timestamped, colour-coded logging. Honours VERBOSITY (0 errors/warn/plain,
# 1 info, 2+ debug) and appends to LOGFILE when set. Level accepts short or long
# aliases (E/ERR/ERROR, W/WAR/WARN, I/INF/INFO, D/DEB/DEBUG); anything else is a
# plain, always-shown line.
__log() {
  declare -r __LOG_UNKNOWN_TIMESTAMP="????-??-?? ??:??:??"
  [[ $# -lt 2 ]] && { echo "Usage: __log LEVEL MESSAGE" >&2; return 1; }
  local -r level=$1; shift
  local -r msg="$*"
  local -r timestamp=$( date +"%Y-%m-%d %H:%M:%S" 2>/dev/null || echo "$__LOG_UNKNOWN_TIMESTAMP" )
  local -r timestamp_log=$( [[ -n "${LOGFILE:-}" ]] && date -Ins 2>/dev/null || echo "$__LOG_UNKNOWN_TIMESTAMP" )

  case "$level" in
    E|ERR|ERROR)
      echo -e "$timestamp [\033[31mERROR\033[0m] $msg" >&2
      [[ -n "${LOGFILE:-}" ]] && echo "$timestamp_log ERROR ${SCRIPT_USER}: $msg" >> "$LOGFILE" 2>/dev/null || true
      ;;
    W|WAR|WARN)
      echo -e "$timestamp [\033[33mWARN\033[0m]  $msg"
      [[ -n "${LOGFILE:-}" ]] && echo "$timestamp_log WARN  ${SCRIPT_USER}: $msg" >> "$LOGFILE" 2>/dev/null || true
      ;;
    I|INF|INFO)
      [[ "${VERBOSITY:-0}" -lt 1 ]] && return 0
      echo -e "$timestamp [\033[32mINFO\033[0m]  $msg"
      [[ -n "${LOGFILE:-}" ]] && echo "$timestamp_log INFO  ${SCRIPT_USER}: $msg" >> "$LOGFILE" 2>/dev/null || true
      ;;
    D|DEB|DEBUG)
      [[ "${VERBOSITY:-0}" -lt 2 ]] && return 0
      echo -e "$timestamp [\033[34mDEBUG\033[0m] $msg"
      [[ -n "${LOGFILE:-}" ]] && echo "$timestamp_log DEBUG ${SCRIPT_USER}: $msg" >> "$LOGFILE" 2>/dev/null || true
      ;;
    *)
      echo -e "$timestamp [*]     $msg"
      [[ -n "${LOGFILE:-}" ]] && echo "$timestamp_log *     ${SCRIPT_USER}: $msg" >> "$LOGFILE" 2>/dev/null || true
      ;;
  esac
}
_log()       { __log "" "$*"; }      # Always shown (no level)
_log_error() { __log "ERROR" "$*"; } # Always shown
_log_warn()  { __log "WARN"  "$*"; } # Always shown
_log_info()  { __log "INFO"  "$*"; } # Shown if VERBOSITY >= 1
_log_debug() { __log "DEBUG" "$*"; } # Shown if VERBOSITY >= 2

# Run a mutating command, or just log it in dry-run mode.
_do() {
  if [[ "${DRY_RUN:-false}" == "true" ]]; then _log "[DRY-RUN] would: $*"; return 0; fi
  "$@"
}
# }}} = LOGGING ==============================================================

# {{{ = TIME MATH ============================================================
# Convert HHMM / HH:MM to minutes since midnight (0-1439).
_hhmm_to_min() {
  local -r t="${1//:/}"
  printf "%d" "$(( 10#${t:0:2} * 60 + 10#${t:2:2} ))"
}

# Format an HHMM (or HH:MM) string as HH:MM.
_format_time() {
  local -r t="${1//:/}"
  printf "%s:%s" "${t:0:2}" "${t:2:2}"
}

# True (0) if `now` is within the half-open window [start, end), midnight-wrap
# aware. All args in HHMM / HH:MM form.
_in_window() {
  local -r now=$((10#${1//:/}))
  local -r start=$((10#${2//:/}))
  local -r end=$((10#${3//:/}))

  if (( start <= end )); then
    (( now >= start && now < end ))
  else
    (( now >= start || now < end ))
  fi
}

# Shift an HHMM / HH:MM time by +N minutes (wraps at midnight), echo as HHMM.
# Used to postpone the sleep/shutdown start times by a bedtime allowance delta.
_shift_hhmm() {
  local -ri base=$(_hhmm_to_min "$1")
  local -ri delta=${2:-0}
  local -ri m=$(( ( base + delta + 1440 ) % 1440 ))
  printf "%02d%02d" "$(( m / 60 ))" "$(( m % 60 ))"
}

# Minutes since midnight -> HHMM (wraps at 24h).
_min_to_hhmm() {
  local -ri m=$(( ( $1 % 1440 + 1440 ) % 1440 ))
  printf "%02d%02d" "$(( m / 60 ))" "$(( m % 60 ))"
}

# Parse a duration ("H:MM", "HH:MM", or plain minutes) to minutes. 0 on garbage.
_duration_to_min() {
  local -r d="${1:-0}"
  if [[ "$d" =~ ^[0-9]+:[0-9]{1,2}$ ]]; then
    printf '%d' "$(( 10#${d%%:*} * 60 + 10#${d##*:} ))"
  elif [[ "$d" =~ ^[0-9]+$ ]]; then
    printf '%d' "$(( 10#$d ))"
  else
    printf '0'
    _log_warn "Invalid duration ['$d']; treating as 0." >&2   # >&2 so it never pollutes $() capture
  fi
}
# }}} = TIME MATH ============================================================

# {{{ = FAILSAFE WINDOW ======================================================
# A daily window in which NOTHING is enforced: no sleep, no shutdown, no
# root-shell kill, no PAM rules, no tamper protection. It guarantees a way back
# in if a config (hand-edited, or deployed by a buggy install.sh) blocks all day.
# Constants here on purpose, so no config value can move or remove it.
declare -r BSS_FAILSAFE_START="0900"
declare -r BSS_FAILSAFE_END="1000"

_in_failsafe() { _in_window "$(_tamper_now)" "$BSS_FAILSAFE_START" "$BSS_FAILSAFE_END"; }

# Call BEFORE loading the config: inside the failsafe window, empty the managed
# PAM block even if the config later fails to load or validate (syntax error,
# empty BSS_USER_NAME, ...), which would otherwise exit before _reassert_pam and
# leave the last block in force. Needs no config values; the regular call after
# loading the config renders the same block and is a no-op.
_failsafe_release_pam() {
  _in_failsafe || return 0
  _is_server_host && return 0
  [[ $EUID -eq 0 || "${DRY_RUN:-false}" == "true" ]] || return 0
  _reassert_pam || _log_warn "Failsafe: could not release the managed PAM block."
}
# }}} = FAILSAFE WINDOW ======================================================

# {{{ = ZONES ================================================================
# Every enforced time window is one line of BSS_ZONES: "START END LEVEL [tag=X]".
# Levels are cumulative (each includes the ones below it); where zones overlap,
# the strictest wins. The tick adds dynamic zones (usage limits) to the same
# arrays, so PAM, root-shell kill, tamper protection and sleep/shutdown all
# derive from one place.
declare -ra BSS_LEVEL_NAMES=(none locked nosudo nologin lockscreen suspend shutdown)
# shellcheck disable=SC2034  # some are only used by the sourcing scripts
declare -ri BSS_LVL_LOCKED=1 BSS_LVL_NOSUDO=2 BSS_LVL_NOLOGIN=3 BSS_LVL_LOCKSCREEN=4 BSS_LVL_SUSPEND=5 \
  BSS_LVL_SHUTDOWN=6

# Parallel arrays, one entry per zone. Times are minutes since midnight; START
# is the effective start (an extension may postpone it), BASE the configured one.
declare -a ZONE_BASE=() ZONE_START=() ZONE_END=() ZONE_LEVEL=() ZONE_TAG=() ZONE_SRC=()
# Per-zone lockscreen fallback (fallback=NAME); "" = BSS_LOCKSCREEN_FALLBACK.
declare -a ZONE_FALLBACK=()
declare -a ZONE_PROBLEMS=()
declare ZONES_LOADED=false
# Result of _zone_level_at / _zone_level_now: the level and the governing zone.
# shellcheck disable=SC2034  # ZONE_IDX is read by bedtime-shutdown.sh
declare -i ZONE_LVL=0 ZONE_IDX=-1

# Level name -> number (1..5); returns 1 for an unknown name.
_level_num() {
  local -i i
  for i in "${!BSS_LEVEL_NAMES[@]}"; do
    if [[ "${BSS_LEVEL_NAMES[i]}" == "$1" ]]; then printf '%d' "$i"; return 0; fi
  done
  return 1
}

_level_name() { printf '%s' "${BSS_LEVEL_NAMES[$1]:-none}"; }

_now_min() { _hhmm_to_min "$(_tamper_now)"; }

# _zone_add START_MIN END_MIN LEVEL TAG SRC [BASE_MIN [FALLBACK]]
_zone_add() {
  ZONE_START+=("$1") ZONE_END+=("$2") ZONE_LEVEL+=("$3") ZONE_TAG+=("$4") ZONE_SRC+=("$5")
  ZONE_BASE+=("${6:-$1}") ZONE_FALLBACK+=("${7:-}")
}

# Lockscreen fallback of zone I: its fallback= option, else the global setting.
_zone_fallback() {
  local -r f="${ZONE_FALLBACK[$1]:-}"
  printf '%s' "${f:-${BSS_LOCKSCREEN_FALLBACK:-suspend}}"
}

# Parse BSS_ZONES into the zone arrays, applying today's extension grants. A bad
# line is recorded in ZONE_PROBLEMS and skipped, never fatal: a typo must not
# block the machine (fail open; the failsafe window stays regardless).
_zones_load() {
  ZONE_BASE=() ZONE_START=() ZONE_END=() ZONE_LEVEL=() ZONE_TAG=() ZONE_SRC=() ZONE_FALLBACK=()
  ZONE_PROBLEMS=()
  ZONES_LOADED=true
  if [[ -z "${BSS_ZONES+x}" ]] || (( ${#BSS_ZONES[@]} == 0 )); then
    ZONE_PROBLEMS+=("BSS_ZONES is empty or not set: only usage limits are enforced")
    _usage_zones
    return 0
  fi
  local -r re='^([01][0-9]|2[0-3]):?[0-5][0-9]$'
  local -ri ext_delta=$(_duration_to_min "${BSS_EXTEND_DELTA:-0}")
  local -ri sudo_delta=$(_duration_to_min "${BSS_PAM_SUDO_DELTA:-0}")
  local line s e lvl opts_str tok tag fallback
  local -a opts
  local -i lnum sm em len shift_min
  for line in "${BSS_ZONES[@]}"; do
    [[ -z "${line//[[:space:]]/}" ]] && continue
    read -r s e lvl opts_str <<<"$line" || true
    read -r -a opts <<<"${opts_str:-}" || true
    if [[ ! "$s" =~ $re || ! "$e" =~ $re ]]; then
      ZONE_PROBLEMS+=("zone skipped (times must be HH:MM or HHMM): $line"); continue
    fi
    if ! lnum=$(_level_num "${lvl:-}") || (( lnum == 0 )); then
      ZONE_PROBLEMS+=("zone skipped (level must be one of: ${BSS_LEVEL_NAMES[*]:1}): $line"); continue
    fi
    tag="" fallback=""
    for tok in "${opts[@]}"; do
      case "$tok" in
        tag=?*) tag=${tok#tag=} ;;
        fallback=suspend|fallback=shutdown)
          if (( lnum == BSS_LVL_LOCKSCREEN )); then
            fallback=${tok#fallback=}
          else
            ZONE_PROBLEMS+=("zone '$line': '$tok' ignored (only for level lockscreen)")
          fi
          ;;
        fallback=*) ZONE_PROBLEMS+=("zone '$line': '$tok' ignored (suspend or shutdown); using the global fallback") ;;
        *) ZONE_PROBLEMS+=("zone '$line': unknown option '$tok' ignored") ;;
      esac
    done
    sm=$(_hhmm_to_min "$s"); em=$(_hhmm_to_min "$e")
    if (( sm == em )); then
      ZONE_PROBLEMS+=("zone skipped (start equals end): $line"); continue
    fi
    # Extension grants postpone the START of every zone carrying their tag.
    shift_min=0
    if [[ -n "$tag" && "$tag" == "${BSS_EXTEND_TAG:-night}" ]] && _bedtime_extended_active; then
      shift_min=$(( shift_min + ext_delta ))
    fi
    if [[ -n "$tag" && "$tag" == "${BSS_PAM_SUDO_TAG:-sudo}" ]] && _sudo_extended_active; then
      shift_min=$(( shift_min + sudo_delta ))
    fi
    len=$(( ( em - sm + 1440 ) % 1440 ))
    (( shift_min >= len )) && lnum=0   # postponed past its end: inactive today
    _zone_add "$(( ( sm + shift_min ) % 1440 ))" "$em" "$lnum" "$tag" static "$sm" "$fallback"
  done
  _usage_zones
  return 0
}

_zones_ensure() { [[ "$ZONES_LOADED" == true ]] || _zones_load; }

# Log what _zones_load skipped or ignored.
_zones_report_problems() {
  local p
  for p in "${ZONE_PROBLEMS[@]}"; do _log_warn "Config: $p"; done
  return 0
}

# True if zone I covers minute M (half-open, midnight-wrap aware).
_zone_covers() {
  local -ri i=$1 m=$2
  local -ri s=${ZONE_START[i]} e=${ZONE_END[i]}
  if (( s < e )); then (( m >= s && m < e )); else (( m >= s || m < e )); fi
}

# Set ZONE_LVL / ZONE_IDX to the strictest zone covering minute M (0 / -1: none).
_zone_level_at() {
  local -ri m=$1
  local -i i
  ZONE_LVL=0 ZONE_IDX=-1
  for i in "${!ZONE_LEVEL[@]}"; do
    (( ZONE_LEVEL[i] > ZONE_LVL )) || continue
    if _zone_covers "$i" "$m"; then ZONE_LVL=${ZONE_LEVEL[i]} ZONE_IDX=$i; fi
  done
  return 0
}

# Level right now; always 0 inside the failsafe window.
_zone_level_now() {
  _zones_ensure
  # shellcheck disable=SC2034
  if _in_failsafe; then ZONE_LVL=0 ZONE_IDX=-1; return 0; fi
  _zone_level_at "$(_now_min)"
}

# Echo (HHMM) the first minute from now at which the level drops below LEVEL,
# or the failsafe window opens, whichever comes first.
_zone_level_until() {
  _zones_ensure
  local -ri want=$1 now=$(_now_min) fs=$(_hhmm_to_min "$BSS_FAILSAFE_START")
  local -i k m=now
  for (( k = 1; k <= 1440; k++ )); do
    m=$(( ( now + k ) % 1440 ))
    (( m == fs )) && break
    _zone_level_at "$m"
    (( ZONE_LVL < want )) && break
  done
  _min_to_hhmm "$m"
}

# True if a zone with TAG covers now (configured start, i.e. without extension).
_zone_tag_active_now() {
  local -r tag=$1
  local -ri now=$(_now_min)
  local -i i s e
  for i in "${!ZONE_TAG[@]}"; do
    [[ "${ZONE_TAG[i]}" == "$tag" ]] || continue
    s=${ZONE_BASE[i]} e=${ZONE_END[i]}
    if (( s < e ? (now >= s && now < e) : (now >= s || now < e) )); then return 0; fi
  done
  return 1
}

# Identifies one occurrence of zone I: the date + time it started, and its source.
_zone_window_id() {
  local -ri i=$1 now=$(_now_min) epoch=$(_now_epoch)
  local -ri s=${ZONE_START[i]}
  local -ri elapsed=$(( ( now - s + 1440 ) % 1440 ))
  printf '%sT%s-%s' "$(date -d "@$(( epoch - elapsed * 60 ))" +%F)" "$(_min_to_hhmm "$s")" "${ZONE_SRC[i]}"
}
# }}} = ZONES ================================================================

# {{{ = SLEEP STATE (re-sleep + wake limit) ==================================
# Each tick is a fresh process, so "have we already put the machine to sleep in
# this window, and how often was it woken since" lives in a one-line state file:
#   <window-id> <marker> [wake-epoch ...]
# The marker is "boot id:suspend count:slept seconds" (see _suspend_marker), so
# a wake (or a reboot) is seen by _marker_slept, while a failed suspend is not.
# It is in /var/lib on purpose: a reboot within the window does not reset
# anything.
declare BSS_SLEEP_STATE_DEFAULT="/var/lib/bedtime-shutdown/sleep.state"
# shellcheck disable=SC2034  # read by bedtime-shutdown.sh
declare SLEEP_REENTRY=false
declare -a SLEEP_WAKES=()

# BOOT:COUNT:SLEPT - boot id, the kernel's successful-suspend counter, and the
# seconds spent asleep since boot (CLOCK_BOOTTIME - CLOCK_MONOTONIC; empty
# without python3). SLEPT is set early in resume; COUNT only after the tasks
# are thawed, so the tick that systemd fires right on resume (Persistent=true)
# can still read the old COUNT (seen on motoko 2026-12-15: 20 h of sleep counted
# as use, and a phantom wake one tick later).
_suspend_marker() {
  if _bss_test_env BSS_TEST_MARKER; then printf '%s' "$BSS_TEST_MARKER"; return 0; fi
  local boot="" count="" slept=""
  read -r boot < /proc/sys/kernel/random/boot_id 2>/dev/null || true
  read -r count < /sys/power/suspend_stats/success 2>/dev/null || true
  slept=$(python3 -I -S -c 'import time; c = time.clock_gettime
print(int(c(time.CLOCK_BOOTTIME) - c(time.CLOCK_MONOTONIC)))' 2>/dev/null) || slept=""
  [[ "$slept" =~ ^[0-9]+$ ]] || slept=""
  printf '%s:%s:%s' "${boot:-?}" "${count:-?}" "$slept"
}

# _marker_slept OLD NEW: true if the machine slept or rebooted between two
# markers. With SLEPT in both, only SLEPT decides (2 s margin for the jitter of
# reading two clocks), so the late COUNT bump is not a second wake.
_marker_slept() {
  local -r old=$1 new=$2
  [[ "$old" == "$new" ]] && return 1
  local ob oc os nb nc ns
  IFS=: read -r ob oc os <<<"$old"
  IFS=: read -r nb nc ns <<<"$new"
  [[ "$ob" != "$nb" ]] && return 0
  if [[ "$os" =~ ^[0-9]+$ && "$ns" =~ ^[0-9]+$ ]]; then
    (( ns - os >= 2 ))
    return
  fi
  [[ "$oc" != "$nc" ]]
}

# Called on every sleep-phase tick with the window id (_zone_window_id). Sets
# SLEEP_REENTRY and SLEEP_WAKES (wakes within the last BSS_WAKE_LIMIT_MINUTES in
# this window), then saves the state.
_sleep_state_update() {
  local -r file="${BSS_SLEEP_STATE_FILE:-$BSS_SLEEP_STATE_DEFAULT}"
  local -r id=$1 marker=$(_suspend_marker)
  local -r now=$(_now_epoch)
  local -ri keep_s=$(( ${BSS_WAKE_LIMIT_MINUTES:-15} * 60 ))
  local old_id="" old_marker="" old_wakes="" t
  SLEEP_REENTRY=false
  SLEEP_WAKES=()
  if [[ -r "$file" ]]; then
    read -r old_id old_marker old_wakes < "$file" || true
  fi

  if [[ "$old_id" == "$id" ]]; then
    # shellcheck disable=SC2034
    SLEEP_REENTRY=true
    for t in $old_wakes; do
      [[ "$t" =~ ^[0-9]+$ ]] && (( now - t < keep_s )) && SLEEP_WAKES+=("$t")
    done
    _marker_slept "$old_marker" "$marker" && SLEEP_WAKES+=("$now")
  fi

  if [[ "${DRY_RUN:-false}" == "true" ]]; then _log_debug "[DRY-RUN] would update sleep state: $file"; return 0; fi
  mkdir -p "$(dirname "$file")" 2>/dev/null || true
  # Atomic (temp file in the same dir + mv), like the ledger and status file.
  local tmp
  if tmp=$(mktemp "${file}.XXXXXX" 2>/dev/null) \
      && printf '%s %s %s\n' "$id" "$marker" "${SLEEP_WAKES[*]}" > "$tmp" \
      && mv -f "$tmp" "$file"; then
    return 0
  fi
  [[ -n "${tmp:-}" ]] && rm -f "$tmp" 2>/dev/null
  _log_warn "Could not write sleep state: $file"
}
# }}} = SLEEP STATE (re-sleep + wake limit) ==================================

# {{{ = LOCKSCREEN STATE + SCREEN GATE =======================================
# A zone at level lockscreen locks the session once per occurrence; after that
# (or after a failed lock), every tick that finds it unlocked runs the fallback.
# One-line state file "<window-id> requested|established", in /var/lib on
# purpose: a reboot within the window must not grant a second first lock.
declare BSS_LOCKSCREEN_STATE_DEFAULT="/var/lib/bedtime-shutdown/lockscreen.state"

# Echo the recorded state for window ID (empty if none).
_lockscreen_state_get() {
  local -r file="${BSS_LOCKSCREEN_STATE_FILE:-$BSS_LOCKSCREEN_STATE_DEFAULT}"
  local id="" state=""
  [[ -r "$file" ]] && { read -r id state < "$file" || true; }
  [[ "$id" == "$1" ]] && printf '%s' "$state"
  return 0
}

# _lockscreen_state_set ID STATE (atomic; no-op in dry-run).
_lockscreen_state_set() {
  local -r file="${BSS_LOCKSCREEN_STATE_FILE:-$BSS_LOCKSCREEN_STATE_DEFAULT}"
  if [[ "${DRY_RUN:-false}" == "true" ]]; then _log_debug "[DRY-RUN] would set lockscreen state: $1 $2"; return 0; fi
  mkdir -p "$(dirname "$file")" 2>/dev/null || true
  local tmp
  if tmp=$(mktemp "${file}.XXXXXX" 2>/dev/null) && printf '%s %s\n' "$1" "$2" > "$tmp" && mv -f "$tmp" "$file"; then
    return 0
  fi
  [[ -n "${tmp:-}" ]] && rm -f "$tmp" 2>/dev/null
  _log_warn "Could not write lockscreen state: $file"
}

# The optional PAM gate (bedtime-screen-gate) refuses the lock screen password
# while NOW_LEVEL in the status is lockscreen or higher. Adding it to the lock
# screen's PAM file is a manual step (README); this only reports whether it is
# there: "on" or "off" (read-only check).
declare BSS_SCREEN_GATE_PAM_DEFAULT="/etc/pam.d/swaylock"
_screen_gate_state() {
  local -r file="${BSS_SCREEN_GATE_PAM:-$BSS_SCREEN_GATE_PAM_DEFAULT}"
  if grep -Eq '^[[:space:]]*auth[[:space:]].*pam_exec\.so.*bedtime-screen-gate' "$file" 2>/dev/null; then
    printf 'on'
  else
    printf 'off'
  fi
}
# }}} = LOCKSCREEN STATE + SCREEN GATE =======================================

# {{{ = USAGE LIMITS (session break + daily cap) =============================
# A usage counter driven by the 1-minute tick. The time between two ticks counts
# as use unless the machine slept or rebooted in between (_marker_slept), or the
# user was away at both ticks: screen locked, or nobody logged in at the machine
# (_desk_unattended). Other idle time counts, and a stopped timer cannot fake a
# break. Asleep and away add up to one away period (LOCK_SINCE); BSS_SESSION_BREAK minutes of it start a new session. The
# counters become dynamic zones (src break / daily / limit) that _zones_load
# appends, so PAM, root-shell kill, tamper protection and suspend follow them
# like any configured zone. One state line, times in epoch seconds:
#   DAY DAY_USED_S SESSION_USED_S LAST_EPOCH MARKER BREAK_START BREAK_UNTIL DAILY_HIT LOCK_SINCE
declare BSS_USAGE_STATE_DEFAULT="/var/lib/bedtime-shutdown/usage.state"
declare USAGE_LOADED=false USAGE_DAY="" USAGE_MARKER="" USAGE_EVENT=""
declare -i USAGE_DAY_USED=0 USAGE_SESSION_USED=0 USAGE_LAST=0
declare -i USAGE_BREAK_START=0 USAGE_BREAK_UNTIL=0 USAGE_DAILY_HIT=0 USAGE_LOCK_SINCE=0
# Resolved config (minutes, levels as numbers), set by _usage_cfg.
declare -i USAGE_SESSION_MAX=0 USAGE_SESSION_BREAK=30 USAGE_SESSION_LVL=$BSS_LVL_SUSPEND
declare -i USAGE_DAILY_MAX=0 USAGE_DAILY_LVL=$BSS_LVL_SUSPEND USAGE_NOSUDO_BEFORE=0
declare -a USAGE_WARN=() USAGE_PROBLEMS=()

# Echo one line "ID TYPE CLASS REMOTE" per logind session of BSS_USER_NAME.
# Test stub: BSS_TEST_SESSIONS="ID:TYPE:CLASS:REMOTE ...".
_user_sessions() {
  local id type class remote s
  if _bss_test_env BSS_TEST_SESSIONS; then
    for s in $BSS_TEST_SESSIONS; do
      IFS=: read -r id type class remote <<<"$s"
      printf '%s %s %s %s\n' "$id" "$type" "$class" "$remote"
    done
    return 0
  fi
  [[ -n "${BSS_USER_NAME:-}" ]] || return 0
  local key val name
  while read -r id _; do
    [[ -n "$id" ]] || continue
    name="" type="" class="" remote=""
    while IFS='=' read -r key val; do
      case "$key" in
        Name) name=$val ;; Type) type=$val ;; Class) class=$val ;; Remote) remote=$val ;;
      esac
    done < <(loginctl show-session "$id" -p Name -p Type -p Class -p Remote 2>/dev/null)
    [[ "$name" == "$BSS_USER_NAME" ]] || continue
    printf '%s %s %s %s\n' "$id" "${type:-?}" "${class:-?}" "${remote:-?}"
  done < <(loginctl list-sessions --no-legend 2>/dev/null)
}

# Echo the id of seat0's active session (the one on screen), or fail.
# Test stub: BSS_TEST_ACTIVE_SESSION (empty = none).
_active_seat_session() {
  local id=""
  if [[ $EUID -ne 0 && -n "${BSS_TEST_ACTIVE_SESSION+x}" ]]; then
    id=$BSS_TEST_ACTIVE_SESSION
  else
    id=$(loginctl show-seat seat0 -p ActiveSession --value 2>/dev/null) || id=""
  fi
  [[ -n "$id" ]] || return 1
  printf '%s' "$id"
}

# Echo the id of seat0's active session if it is a wayland session of
# BSS_USER_NAME (the compositor, not a TTY login), or fail.
_active_user_graphical_session() {
  local active id type class remote
  active=$(_active_seat_session) || return 1
  while read -r id type class remote; do
    if [[ "$id" == "$active" && "$type" == wayland ]]; then printf '%s' "$id"; return 0; fi
  done < <(_user_sessions)
  return 1
}

# Echo the id of the locked session, or fail. Locked means: seat0's active
# session is a wayland session of BSS_USER_NAME, and a process of that user
# runs the BSS_LOCK_SCREEN_EXE binary inside that session (by /proc exe, so a
# renamed process does not count; by cgroup, so a lock screen elsewhere does
# not count). Empty setting = never (locked time counts as use).
_locked_session() {
  local -r want="${BSS_LOCK_SCREEN_EXE-/usr/bin/swaylock}"
  [[ -n "$want" && -n "${BSS_USER_NAME:-}" ]] || return 1
  local session
  session=$(_active_user_graphical_session) || return 1
  if _bss_test_env BSS_TEST_LOCKED; then
    [[ "$BSS_TEST_LOCKED" == 1 ]] || return 1
    printf '%s' "$session"; return 0
  fi
  local pid exe
  for pid in $(pgrep -x -u "$BSS_USER_NAME" "${want##*/}" 2>/dev/null); do
    exe=$(readlink "/proc/$pid/exe" 2>/dev/null) || continue
    [[ "${exe% (deleted)}" == "$want" ]] || continue  # " (deleted)": binary upgraded
    if grep -q -- "/session-${session}\.scope\$" "/proc/$pid/cgroup" 2>/dev/null; then
      printf '%s' "$session"; return 0
    fi
  done
  return 1
}

# True if the user's screen is locked right now (see _locked_session).
_screen_locked() { _locked_session >/dev/null; }

# True if nobody is logged in at the machine itself, e.g. after a remote cold
# boot: seat0 has no session at all (of any user), and every session of
# BSS_USER_NAME is a remote, non-graphical one (ssh). Any local login counts as
# attended, whatever it runs (TTY, any compositor, locked or not), and so does a
# failed seat query: in doubt somebody is there.
# Test stub: BSS_TEST_SEAT_SESSIONS (default: the active session; "fail" = query
# failed).
_desk_unattended() {
  [[ -n "${BSS_USER_NAME:-}" ]] || return 1
  local seat id type class remote
  if _bss_test_env BSS_TEST_SESSIONS; then
    seat="${BSS_TEST_SEAT_SESSIONS-${BSS_TEST_ACTIVE_SESSION:-}}"
    [[ "$seat" != fail ]] || return 1
  else
    seat=$(loginctl show-seat seat0 -p Sessions --value 2>/dev/null) || return 1
  fi
  [[ -z "${seat//[[:space:]]/}" ]] || return 1
  while read -r id type class remote; do
    [[ "$class" == user* ]] || continue   # systemd --user manager, cron
    [[ "$remote" == yes && "$type" != wayland && "$type" != x11 ]] || return 1
  done < <(_user_sessions)
  return 0
}

# Per-connection sshd binaries: the split one (OpenSSH 9.8+) and the old single one.
declare -ra BSS_SSHD_EXES=(/usr/lib/openssh/sshd-session /usr/sbin/sshd)

# True if session ID only carries an ssh connection without a shell or command
# (`ssh -N`: port forwarding): every process in its scope is sshd itself, by
# /proc exe. Anything else in there (shell, tmux, a remote editor), an empty
# scope or a failed query means no.
# Test stubs: BSS_TEST_TUNNELS="ID ...", or BSS_TEST_CGROUP_ROOT +
# BSS_TEST_SSHD_EXE for the real check.
_session_is_tunnel() {
  local -r id=$1
  if _bss_test_env BSS_TEST_TUNNELS; then
    [[ " ${BSS_TEST_TUNNELS} " == *" $id "* ]]
    return
  fi
  local root=/sys/fs/cgroup scope cgroup pid exe known
  local -a sshd=("${BSS_SSHD_EXES[@]}")
  if _bss_test_env BSS_TEST_CGROUP_ROOT; then root=$BSS_TEST_CGROUP_ROOT; fi
  if _bss_test_env BSS_TEST_SSHD_EXE; then sshd=("$BSS_TEST_SSHD_EXE"); fi
  scope=$(loginctl show-session "$id" -p Scope --value 2>/dev/null) || return 1
  [[ "$scope" == session-*.scope ]] || return 1
  cgroup=$(systemctl show "$scope" -p ControlGroup --value 2>/dev/null) || return 1
  [[ -n "$cgroup" && -d "${root}${cgroup}" ]] || return 1
  local -i found=0
  while read -r pid; do
    [[ -d "/proc/$pid" ]] || continue   # gone since the listing
    exe=$(readlink "/proc/$pid/exe" 2>/dev/null) || return 1
    exe="${exe% (deleted)}"             # binary upgraded
    for known in "${sshd[@]}"; do
      if [[ "$exe" == "$known" ]]; then found+=1; continue 2; fi
    done
    return 1
  done < <(find "${root}${cgroup}" -name cgroup.procs -exec cat {} + 2>/dev/null)
  (( found > 0 ))
}

# Minute of the day (local time) of an epoch.
_epoch_min() { local hm; printf -v hm '%(%H%M)T' "$1"; _hhmm_to_min "$hm"; }

# _usage_uint OUT NAME DEFAULT: config var NAME as a non-negative integer into
# OUT, or DEFAULT (recorded in USAGE_PROBLEMS) if it is set to anything else.
_usage_uint() {
  local -r out=$1 name=$2 def=$3
  local -r val="${!name:-$def}"
  if [[ "$val" =~ ^[0-9]{1,6}$ ]]; then printf -v "$out" '%d' "$(( 10#$val ))"; return 0; fi
  USAGE_PROBLEMS+=("$name ['$val'] must be a non-negative integer; using $def")
  printf -v "$out" '%d' "$def"
}

# _usage_level OUT NAME DEFAULT: config var NAME as a level number into OUT.
_usage_level() {
  local -r out=$1 name=$2 def=$3
  local -r val="${!name:-$def}"
  local n
  if n=$(_level_num "$val") && (( n > 0 )); then printf -v "$out" '%d' "$n"; return 0; fi
  USAGE_PROBLEMS+=("$name ['$val'] must be one of: ${BSS_LEVEL_NAMES[*]:1}; using $def")
  printf -v "$out" '%d' "$(_level_num "$def")"
}

# Resolve the BSS_SESSION_* / BSS_DAILY_* / BSS_WARN_BEFORE settings. A bad value
# falls back to its default and is reported, never fatal.
_usage_cfg() {
  USAGE_PROBLEMS=()
  _usage_uint USAGE_SESSION_MAX BSS_SESSION_MAX 0
  _usage_uint USAGE_SESSION_BREAK BSS_SESSION_BREAK 30
  _usage_level USAGE_SESSION_LVL BSS_SESSION_LEVEL suspend
  _usage_uint USAGE_DAILY_MAX BSS_DAILY_MAX 0
  _usage_level USAGE_DAILY_LVL BSS_DAILY_LEVEL suspend
  _usage_uint USAGE_NOSUDO_BEFORE BSS_LIMIT_NOSUDO_BEFORE 0
  if (( USAGE_SESSION_MAX > 0 && ( USAGE_SESSION_BREAK < 1 || USAGE_SESSION_BREAK >= 1440 ) )); then
    USAGE_PROBLEMS+=("BSS_SESSION_BREAK must be 1..1439 minutes; using 30")
    USAGE_SESSION_BREAK=30
  fi
  USAGE_WARN=()
  local -a words=()
  local w
  read -r -a words <<<"${BSS_WARN_BEFORE-10 3 1}" || true
  for w in "${words[@]}"; do
    if [[ "$w" =~ ^[0-9]{1,4}$ ]] && (( 10#$w > 0 )); then
      USAGE_WARN+=("$(( 10#$w ))")
    else
      USAGE_PROBLEMS+=("BSS_WARN_BEFORE: '$w' ignored (must be minutes > 0)")
    fi
  done
  return 0
}

# Read the state file into the USAGE_* globals (no update). A missing, unreadable
# or corrupt field starts that counter at 0.
_usage_load() {
  local -r file="${BSS_USAGE_STATE_FILE:-$BSS_USAGE_STATE_DEFAULT}"
  _usage_cfg
  USAGE_LOADED=true USAGE_EVENT="" USAGE_DAY="" USAGE_MARKER=""
  USAGE_DAY_USED=0 USAGE_SESSION_USED=0 USAGE_LAST=0
  USAGE_BREAK_START=0 USAGE_BREAK_UNTIL=0 USAGE_DAILY_HIT=0 USAGE_LOCK_SINCE=0
  local day="" du="" su="" last="" marker="" bs="" bu="" dh="" ls=""
  if [[ -r "$file" ]]; then
    read -r day du su last marker bs bu dh ls < "$file" || true
  fi
  local -r num='^[0-9]{1,12}$'
  [[ "$day" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] && USAGE_DAY=$day
  [[ "$du" =~ $num ]] && USAGE_DAY_USED=$(( 10#$du ))
  [[ "$su" =~ $num ]] && USAGE_SESSION_USED=$(( 10#$su ))
  [[ "$last" =~ $num ]] && USAGE_LAST=$(( 10#$last ))
  [[ "$bs" =~ $num ]] && USAGE_BREAK_START=$(( 10#$bs ))
  [[ "$bu" =~ $num ]] && USAGE_BREAK_UNTIL=$(( 10#$bu ))
  [[ "$dh" =~ $num ]] && USAGE_DAILY_HIT=$(( 10#$dh ))
  [[ "$ls" =~ $num ]] && USAGE_LOCK_SINCE=$(( 10#$ls ))
  USAGE_MARKER=$marker
  return 0
}

_usage_save() {
  local -r file="${BSS_USAGE_STATE_FILE:-$BSS_USAGE_STATE_DEFAULT}"
  if [[ "${DRY_RUN:-false}" == "true" ]]; then _log_debug "[DRY-RUN] would update usage state: $file"; return 0; fi
  mkdir -p "$(dirname "$file")" 2>/dev/null || true
  local tmp
  if tmp=$(mktemp "${file}.XXXXXX" 2>/dev/null) \
      && printf '%s %d %d %d %s %d %d %d %d\n' "$USAGE_DAY" "$USAGE_DAY_USED" "$USAGE_SESSION_USED" \
          "$USAGE_LAST" "${USAGE_MARKER:-?}" "$USAGE_BREAK_START" "$USAGE_BREAK_UNTIL" "$USAGE_DAILY_HIT" \
          "$USAGE_LOCK_SINCE" > "$tmp" \
      && mv -f "$tmp" "$file"; then
    return 0
  fi
  [[ -n "${tmp:-}" ]] && rm -f "$tmp" 2>/dev/null
  _log_warn "Could not write usage state: $file"
}

# One counter step (every tick, also in the failsafe window: only enforcement is
# lifted there). Sets USAGE_EVENT to break / daily when a limit is reached now.
_usage_tick() {
  _usage_load
  (( USAGE_SESSION_MAX > 0 || USAGE_DAILY_MAX > 0 )) || return 0
  local -ri now=$(_now_epoch)
  local marker today away=false slept=false
  marker=$(_suspend_marker); today=$(_allowance_today)
  if _screen_locked || _desk_unattended; then away=true; fi
  _marker_slept "$USAGE_MARKER" "$marker" && slept=true
  local -r marker today away slept

  if [[ "$USAGE_DAY" != "$today" ]]; then
    USAGE_DAY=$today USAGE_DAY_USED=0 USAGE_DAILY_HIT=0
  fi
  if (( USAGE_LAST > 0 )); then
    local -i gap=$(( now - USAGE_LAST ))
    (( gap < 0 )) && gap=0
    if [[ "$slept" == false && "$away" == true ]] && (( USAGE_LOCK_SINCE > 0 )); then
      : # Away (locked or unattended) at both ticks: not counted.
    elif [[ "$slept" == false ]]; then
      # Awake since the last tick: all of it counts (the session is frozen
      # during a forced break and restarts when the break is over).
      USAGE_DAY_USED=$(( USAGE_DAY_USED + gap ))
      (( USAGE_BREAK_UNTIL > 0 )) || USAGE_SESSION_USED=$(( USAGE_SESSION_USED + gap ))
    elif (( USAGE_BREAK_UNTIL == 0 && gap >= USAGE_SESSION_BREAK * 60 )); then
      _log_info "Slept/off for $(( gap / 60 )) min: session counter reset."
      USAGE_SESSION_USED=0
    fi
  fi
  # Away period: starts at the first tick that sees the lock (or the empty desk),
  # or at the last tick before a sleep or power-off that ended in one of them.
  if [[ "$away" == true ]]; then
    if (( USAGE_LOCK_SINCE == 0 )); then
      USAGE_LOCK_SINCE=$now
      [[ "$slept" == true ]] && (( USAGE_LAST > 0 )) && USAGE_LOCK_SINCE=$USAGE_LAST
    fi
    if (( USAGE_BREAK_UNTIL == 0 && USAGE_SESSION_USED > 0 && now - USAGE_LOCK_SINCE >= USAGE_SESSION_BREAK * 60 )); then
      _log_info "Away (locked/asleep/not logged in) for $(( ( now - USAGE_LOCK_SINCE ) / 60 )) min: session counter reset."
      USAGE_SESSION_USED=0
    fi
  else
    USAGE_LOCK_SINCE=0
  fi
  if (( USAGE_BREAK_UNTIL > 0 && now >= USAGE_BREAK_UNTIL )); then
    _log "Forced break over: session counter reset."
    USAGE_SESSION_USED=0 USAGE_BREAK_START=0 USAGE_BREAK_UNTIL=0
  fi

  if (( USAGE_SESSION_MAX > 0 && USAGE_BREAK_UNTIL == 0 && USAGE_SESSION_USED >= USAGE_SESSION_MAX * 60 )); then
    USAGE_BREAK_START=$now
    USAGE_BREAK_UNTIL=$(( now + USAGE_SESSION_BREAK * 60 ))
    USAGE_EVENT="break"
    _log "Session limit reached ($(( USAGE_SESSION_USED / 60 )) min of use): forced break until $(_format_time "$(_min_to_hhmm "$(_epoch_min "$USAGE_BREAK_UNTIL")")")."
  fi
  if (( USAGE_DAILY_MAX > 0 && USAGE_DAILY_HIT == 0 && USAGE_DAY_USED >= USAGE_DAILY_MAX * 60 )); then
    USAGE_DAILY_HIT=$now
    # shellcheck disable=SC2034  # read by bedtime-shutdown.sh
    USAGE_EVENT="daily"
    _log "Daily limit reached ($(( USAGE_DAY_USED / 60 )) min of use): blocked until $(_format_time "${BSS_DAY_RESET:-05:00}")."
  fi
  USAGE_LAST=$now USAGE_MARKER=$marker
  _usage_save
}

# Append the dynamic zones (called at the end of _zones_load):
#   break  - the forced break, at BSS_SESSION_LEVEL
#   daily  - from the daily cap until BSS_DAY_RESET, at BSS_DAILY_LEVEL
#   limit  - nosudo for the last BSS_LIMIT_NOSUDO_BEFORE minutes before either
_usage_zones() {
  [[ "$USAGE_LOADED" == true ]] || _usage_load
  ZONE_PROBLEMS+=("${USAGE_PROBLEMS[@]}")
  local -ri now=$(_now_epoch) reset=$(_hhmm_to_min "${BSS_DAY_RESET:-05:00}")
  local -ri nosudo_s=$(( USAGE_NOSUDO_BEFORE * 60 ))
  local -i left hit s
  if (( USAGE_SESSION_MAX > 0 )); then
    if (( USAGE_BREAK_UNTIL > now )); then
      _zone_add "$(_epoch_min "$USAGE_BREAK_START")" "$(_epoch_min "$USAGE_BREAK_UNTIL")" "$USAGE_SESSION_LVL" "" break
    elif (( nosudo_s > 0 )); then
      left=$(( USAGE_SESSION_MAX * 60 - USAGE_SESSION_USED ))
      if (( left > 0 && left <= nosudo_s )); then
        # Projected limit time, rounded to the minute so the zone (and the PAM
        # line) stays put from tick to tick; sudo stays off through the break.
        hit=$(( ( now + left + 30 ) / 60 * 60 ))
        _zone_add "$(_epoch_min $(( hit - nosudo_s )))" "$(_epoch_min $(( hit + USAGE_SESSION_BREAK * 60 )))" \
          "$BSS_LVL_NOSUDO" "" limit
      fi
    fi
  fi
  if (( USAGE_DAILY_MAX > 0 )) && [[ "$USAGE_DAY" == "$(_allowance_today)" ]]; then
    left=$(( USAGE_DAILY_MAX * 60 - USAGE_DAY_USED ))
    if (( left <= 0 )); then
      if (( USAGE_DAILY_HIT > 0 )); then s=$(_epoch_min "$USAGE_DAILY_HIT"); else s=$(_epoch_min "$now"); fi
      (( s != reset )) && _zone_add "$s" "$reset" "$USAGE_DAILY_LVL" "" daily
    elif (( nosudo_s > 0 && left <= nosudo_s )); then
      hit=$(( ( now + left + 30 ) / 60 * 60 ))
      s=$(_epoch_min $(( hit - nosudo_s )))
      (( s != reset )) && _zone_add "$s" "$reset" "$BSS_LVL_NOSUDO" "" limit
    fi
  fi
  return 0
}

# Echo "EPOCH MINUTES LEVEL REASON..." for the soonest rise to lockscreen or higher
# (configured zones, session end, daily cap) within HORIZON minutes (default:
# the largest BSS_WARN_BEFORE value), or nothing. MINUTES is rounded up.
# Minutes inside the failsafe window are skipped (not enforced).
_usage_next_rise() {
  [[ "$USAGE_LOADED" == true ]] || _usage_load
  _zones_ensure
  local -i horizon=${1:-0} w k m best=0 lvl=0 left at=0
  if (( horizon == 0 )); then
    for w in "${USAGE_WARN[@]}"; do (( w > horizon )) && horizon=w; done
  fi
  (( horizon > 0 )) || return 0
  local -ri now_m=$(_now_min) now=$(_now_epoch)
  local reason=""
  for (( k = 1; k <= horizon; k++ )); do
    m=$(( ( now_m + k ) % 1440 ))
    _in_window "$(_min_to_hhmm "$m")" "$BSS_FAILSAFE_START" "$BSS_FAILSAFE_END" && continue
    _zone_level_at "$m"
    if (( ZONE_LVL >= BSS_LVL_LOCKSCREEN )); then
      best=$k lvl=$ZONE_LVL at=$(( now - now % 60 + k * 60 ))
      reason="zone $(_format_time "$(_min_to_hhmm "${ZONE_START[ZONE_IDX]}")")-$(_format_time "$(_min_to_hhmm "${ZONE_END[ZONE_IDX]}")")"
      [[ "${ZONE_SRC[ZONE_IDX]}" != static ]] && reason="${ZONE_SRC[ZONE_IDX]} limit"
      break
    fi
  done
  if (( USAGE_SESSION_MAX > 0 && USAGE_BREAK_UNTIL <= now && USAGE_SESSION_LVL >= BSS_LVL_LOCKSCREEN )); then
    left=$(( ( USAGE_SESSION_MAX * 60 - USAGE_SESSION_USED + 59 ) / 60 ))
    if (( left > 0 && left <= horizon && ( best == 0 || left < best ) )); then
      best=$left lvl=$USAGE_SESSION_LVL reason="session limit, then a ${USAGE_SESSION_BREAK} min break"
      at=$(( now + USAGE_SESSION_MAX * 60 - USAGE_SESSION_USED ))
    fi
  fi
  if (( USAGE_DAILY_MAX > 0 && USAGE_DAILY_LVL >= BSS_LVL_LOCKSCREEN )) && [[ "$USAGE_DAY" == "$(_allowance_today)" ]]; then
    left=$(( ( USAGE_DAILY_MAX * 60 - USAGE_DAY_USED + 59 ) / 60 ))
    if (( left > 0 && left <= horizon && ( best == 0 || left < best ) )); then
      best=$left lvl=$USAGE_DAILY_LVL reason="daily limit, until $(_format_time "${BSS_DAY_RESET:-05:00}")"
      at=$(( now + USAGE_DAILY_MAX * 60 - USAGE_DAY_USED ))
    fi
  fi
  (( best > 0 )) && printf '%d %d %s %s\n' "$at" "$best" "$(_level_name "$lvl")" "$reason"
  return 0
}

# A running grace period, set by the sleep/shutdown sequence before it waits
# (ACTION_* in the status), so the overlay can count down to the second.
declare STATUS_ACTION="" STATUS_ACTION_REASON=""
declare -i STATUS_ACTION_AT=0

# Status keys for bedtime-overlay and bedtime-status: NEXT_* = the next rise to
# lockscreen or higher within the hour (none while already there), ACTION_* = a
# running grace period.
_status_next_lines() {
  local next="" at what reason
  _zone_level_now
  if (( ZONE_LVL < BSS_LVL_LOCKSCREEN )); then next=$(_usage_next_rise 60); fi
  if [[ -n "$next" ]]; then
    read -r at _ what reason <<<"$next"
    printf 'NEXT_AT=%s\nNEXT_LEVEL=%s\nNEXT_REASON=%s\n' "$at" "$what" "$reason"
  else
    printf 'NEXT_AT=\nNEXT_LEVEL=\nNEXT_REASON=\n'
  fi
  if [[ -n "$STATUS_ACTION" ]]; then
    printf 'ACTION=%s\nACTION_AT=%d\nACTION_REASON=%s\n' "$STATUS_ACTION" "$STATUS_ACTION_AT" "$STATUS_ACTION_REASON"
  else
    printf 'ACTION=\nACTION_AT=\nACTION_REASON=\n'
  fi
}

# Status keys for bedtime-status (minutes).
_usage_status_lines() {
  [[ "$USAGE_LOADED" == true ]] || _usage_load
  local -i day_used=0
  [[ "$USAGE_DAY" == "$(_allowance_today)" ]] && day_used=$(( USAGE_DAY_USED / 60 ))
  echo "SESSION_MAX=${USAGE_SESSION_MAX}"
  echo "SESSION_BREAK=${USAGE_SESSION_BREAK}"
  echo "SESSION_LEVEL=$(_level_name "$USAGE_SESSION_LVL")"
  echo "SESSION_USED=$(( USAGE_SESSION_USED / 60 ))"
  if (( USAGE_LOCK_SINCE > 0 )); then
    echo "LOCKED_SINCE=$(_format_time "$(_min_to_hhmm "$(_epoch_min "$USAGE_LOCK_SINCE")")")"
    if _desk_unattended; then echo "AWAY_REASON=unattended"; else echo "AWAY_REASON=locked"; fi
  else
    echo "LOCKED_SINCE="
    echo "AWAY_REASON="
  fi
  if (( USAGE_BREAK_UNTIL > $(_now_epoch) )); then
    echo "BREAK_UNTIL=$(_format_time "$(_min_to_hhmm "$(_epoch_min "$USAGE_BREAK_UNTIL")")")"
  else
    echo "BREAK_UNTIL="
  fi
  echo "DAILY_MAX=${USAGE_DAILY_MAX}"
  echo "DAILY_LEVEL=$(_level_name "$USAGE_DAILY_LVL")"
  echo "DAILY_USED=${day_used}"
}
# }}} = USAGE LIMITS (session break + daily cap) =============================

# {{{ = ALLOWANCE (ledger + accounting) ======================================
# Count-based allowances (bedtime + sudo): one grant/day, N grants/week. The
# root-owned ledger holds the counts (so the limits cannot be faked from the
# user-writable request file); a world-readable status file lets the no-sudo
# bedtime-*-extra commands preview remaining budget. These primitives live here
# because both the tick (which grants + renders) and re-arm (which renders) need
# the current state; the tick owns request processing (it also notifies the user).
declare BSS_ALLOWANCE_LEDGER_DEFAULT="/var/lib/bedtime-shutdown/allowance.ledger"
declare BSS_STATUS_FILE_DEFAULT="/run/bedtime-shutdown/status"

# Map a day-of-week (name or ISO 1-7, case-insensitive) to ISO number 1..7, or
# empty on an unrecognised value.
_dow_to_iso() {
  case "${1,,}" in
    1|mo|mon|monday)     echo 1 ;;
    2|tu|tue|tuesday)    echo 2 ;;
    3|we|wed|wednesday)  echo 3 ;;
    4|th|thu|thursday)   echo 4 ;;
    5|fr|fri|friday)     echo 5 ;;
    6|sa|sat|saturday)   echo 6 ;;
    7|su|sun|sunday)     echo 7 ;;
    *)                   echo "" ;;
  esac
}

# The current day (YYYY-MM-DD), rolling at BSS_DAY_RESET: shifting "now" back by
# the reset time puts the hours before it on the previous day, so a 23:00 grant
# and its post-midnight life share one day. Used by the allowances and usage.
_allowance_today() {
  local -ri reset_min=$(_hhmm_to_min "${BSS_DAY_RESET:-05:00}")
  date -d "@$(( $(_now_epoch) - reset_min * 60 ))" +%F
}

# The week-anchor date = the most recent RESET_DOW on/before the allowance-day.
# The week "rolls" (counts reset) when this value changes.
_allowance_anchor() {
  local -r today=$1
  local -i target
  target=$(_dow_to_iso "${BSS_ALLOWANCE_RESET_DOW:-monday}")
  if [[ -z "$target" ]]; then
    _log_warn "Invalid BSS_ALLOWANCE_RESET_DOW ['${BSS_ALLOWANCE_RESET_DOW:-}']; defaulting to monday."
    target=1
  fi
  local -ri today_dow=$(date -d "$today" +%u)
  local -ri back=$(( ( today_dow - target + 7 ) % 7 ))
  date -d "$today -${back} days" +%F
}

# Load the ledger into globals (ALLOWANCE_TODAY/ANCHOR + per-feature counts),
# rolling each feature's week in-memory when the anchor has changed. Safe to call
# from both the tick and re-arm.
_allowance_load() {
  local -r ledger="${BSS_ALLOWANCE_LEDGER:-$BSS_ALLOWANCE_LEDGER_DEFAULT}"
  SUDO_WEEK_ANCHOR="" SUDO_WEEK_COUNT=0 SUDO_LAST_DAY=""
  BEDTIME_WEEK_ANCHOR="" BEDTIME_WEEK_COUNT=0 BEDTIME_LAST_DAY=""
  if [[ -r "$ledger" ]]; then
    # shellcheck source=/dev/null
    source "$ledger"
  fi
  ALLOWANCE_TODAY=$(_allowance_today)
  ALLOWANCE_ANCHOR=$(_allowance_anchor "$ALLOWANCE_TODAY")
  [[ "${SUDO_WEEK_ANCHOR:-}" != "$ALLOWANCE_ANCHOR" ]] && { SUDO_WEEK_ANCHOR="$ALLOWANCE_ANCHOR"; SUDO_WEEK_COUNT=0; }
  [[ "${BEDTIME_WEEK_ANCHOR:-}" != "$ALLOWANCE_ANCHOR" ]] && { BEDTIME_WEEK_ANCHOR="$ALLOWANCE_ANCHOR"; BEDTIME_WEEK_COUNT=0; }
  return 0   # the && tests above must not become this function's (set -e) exit status
}

# Persist the ledger globals (atomic, 0600 root). No-op in dry-run.
_allowance_save() {
  local -r ledger="${BSS_ALLOWANCE_LEDGER:-$BSS_ALLOWANCE_LEDGER_DEFAULT}"
  if [[ "${DRY_RUN:-false}" == "true" ]]; then _log_debug "[DRY-RUN] would update ledger: $ledger"; return 0; fi
  mkdir -p "$(dirname "$ledger")" 2>/dev/null || true
  local tmp; tmp=$(mktemp) || { _log_error "mktemp failed."; return 1; }
  {
    echo "# bedtime-shutdown allowance ledger (managed; do not edit by hand)"
    echo "SUDO_WEEK_ANCHOR=${SUDO_WEEK_ANCHOR}"
    echo "SUDO_WEEK_COUNT=${SUDO_WEEK_COUNT}"
    echo "SUDO_LAST_DAY=${SUDO_LAST_DAY}"
    echo "BEDTIME_WEEK_ANCHOR=${BEDTIME_WEEK_ANCHOR}"
    echo "BEDTIME_WEEK_COUNT=${BEDTIME_WEEK_COUNT}"
    echo "BEDTIME_LAST_DAY=${BEDTIME_LAST_DAY}"
  } > "$tmp"
  install -m 0600 -o root -g root "$tmp" "$ledger" 2>/dev/null || mv "$tmp" "$ledger"
  rm -f "$tmp" 2>/dev/null || true
}

# BSS_USER_NAME's home (for the user-writable request files).
_user_home() { getent passwd "$BSS_USER_NAME" 2>/dev/null | cut -d: -f6; }

# Path of a feature's request marker ($1 = sudo|bedtime).
_allowance_request_file() {
  local dir="${BSS_ALLOWANCE_REQUEST_DIR:-}"
  [[ -z "$dir" ]] && dir="$(_user_home)/.local/state/bedtime"
  printf '%s/request.%s' "$dir" "$1"
}

# True when today's sudo grant is active (zones tagged BSS_PAM_SUDO_TAG start later).
_sudo_extended_active() {
  [[ "${BSS_PAM_SUDO_ENABLE:-false}" == "true" ]] || return 1
  [[ -n "${SUDO_LAST_DAY:-}" && "${SUDO_LAST_DAY:-}" == "${ALLOWANCE_TODAY:-}" ]]
}

# True when today's bedtime grant is active (zones tagged BSS_EXTEND_TAG start later).
_bedtime_extended_active() {
  [[ "${BSS_EXTEND_ENABLE:-false}" == "true" ]] || return 1
  [[ -n "${BEDTIME_LAST_DAY:-}" && "${BEDTIME_LAST_DAY:-}" == "${ALLOWANCE_TODAY:-}" ]]
}

# Publish a world-readable status snapshot for bedtime-status and the
# bedtime-*-extra commands. Written key=value; the commands PARSE it, never
# source it. ZONE_<n>="BASE_START START END LEVEL TAG SRC" (HH:MM, TAG "-" if
# none). No-op in dry-run.
_write_status() {
  local -r f="${BSS_STATUS_FILE:-$BSS_STATUS_FILE_DEFAULT}"
  if [[ "${DRY_RUN:-false}" == "true" ]]; then _log_debug "[DRY-RUN] would update status: $f"; return 0; fi
  _zones_ensure
  mkdir -p "$(dirname "$f")" 2>/dev/null || true
  local tmp; tmp=$(mktemp) || return 1
  local -i i n=0
  {
    echo "# bedtime-shutdown status ($(date -Is 2>/dev/null)); read by bedtime-status, bedtime-*-extra"
    echo "UPDATED=$(_now_epoch)"
    echo "REQUEST_DIR=$(dirname "$(_allowance_request_file sudo)")"
    echo "DAY=${ALLOWANCE_TODAY:-}"
    echo "DAY_RESET=$(_format_time "${BSS_DAY_RESET:-05:00}")"
    echo "FAILSAFE=$(_format_time "$BSS_FAILSAFE_START") $(_format_time "$BSS_FAILSAFE_END")"
    # NOW_LEVEL is read by the PAM gate (bedtime-screen-gate); keep the name.
    _zone_level_now
    echo "NOW_LEVEL=$(_level_name "$ZONE_LVL")"
    # NOW_UNTIL: when the screen may be unlocked again (level below lockscreen).
    if (( ZONE_LVL >= BSS_LVL_LOCKSCREEN )); then
      echo "NOW_UNTIL=$(_format_time "$(_zone_level_until "$BSS_LVL_LOCKSCREEN")")"
    else
      echo "NOW_UNTIL="
    fi
    echo "SCREEN_GATE=$(_screen_gate_state)"
    # The active lockscreen zone's fallback, else the global one.
    _zone_level_now
    if (( ZONE_LVL == BSS_LVL_LOCKSCREEN )); then
      echo "LOCKSCREEN_FALLBACK=$(_zone_fallback "$ZONE_IDX")"
    else
      echo "LOCKSCREEN_FALLBACK=${BSS_LOCKSCREEN_FALLBACK:-suspend}"
    fi
    for i in "${!ZONE_LEVEL[@]}"; do
      n+=1
      echo "ZONE_${n}=$(_format_time "$(_min_to_hhmm "${ZONE_BASE[i]}")") $(_format_time "$(_min_to_hhmm "${ZONE_START[i]}")") $(_format_time "$(_min_to_hhmm "${ZONE_END[i]}")") $(_level_name "${ZONE_LEVEL[i]}") ${ZONE_TAG[i]:--} ${ZONE_SRC[i]}"
      # Separate key: the ZONE_<n> field list is read positionally by its users.
      if (( ZONE_LEVEL[i] == BSS_LVL_LOCKSCREEN )); then
        echo "ZONE_${n}_FALLBACK=$(_zone_fallback "$i")"
      fi
    done
    echo "ZONE_COUNT=${n}"
    echo "ALLOWANCE_TODAY=${ALLOWANCE_TODAY:-}"
    echo "ALLOWANCE_RESET_DOW=${BSS_ALLOWANCE_RESET_DOW:-monday}"
    echo "ALLOWANCE_RESET_TIME=$(_format_time "${BSS_DAY_RESET:-05:00}")"
    echo "SUDO_ENABLE=${BSS_PAM_SUDO_ENABLE:-false}"
    echo "SUDO_TAG=${BSS_PAM_SUDO_TAG:-sudo}"
    echo "SUDO_DELTA=${BSS_PAM_SUDO_DELTA:-}"
    echo "SUDO_WEEKLY_MAX=${BSS_PAM_SUDO_WEEKLY_MAX:-3}"
    echo "SUDO_WEEK_COUNT=${SUDO_WEEK_COUNT:-0}"
    echo "SUDO_ACTIVE_TODAY=$([[ -n "${SUDO_LAST_DAY:-}" && "${SUDO_LAST_DAY:-}" == "${ALLOWANCE_TODAY:-}" ]] && echo true || echo false)"
    echo "BEDTIME_ENABLE=${BSS_EXTEND_ENABLE:-false}"
    echo "BEDTIME_TAG=${BSS_EXTEND_TAG:-night}"
    echo "BEDTIME_DELTA=${BSS_EXTEND_DELTA:-}"
    echo "BEDTIME_WEEKLY_MAX=${BSS_EXTEND_WEEKLY_MAX:-3}"
    echo "BEDTIME_WEEK_COUNT=${BEDTIME_WEEK_COUNT:-0}"
    echo "BEDTIME_ACTIVE_TODAY=$([[ -n "${BEDTIME_LAST_DAY:-}" && "${BEDTIME_LAST_DAY:-}" == "${ALLOWANCE_TODAY:-}" ]] && echo true || echo false)"
    _usage_status_lines
    _status_next_lines
  } > "$tmp"
  install -m 0644 "$tmp" "$f" 2>/dev/null || mv "$tmp" "$f"
  rm -f "$tmp" 2>/dev/null || true
}
# }}} = ALLOWANCE (ledger + accounting) ======================================

# {{{ = PAM RE-ASSERT ========================================================
# Returns 0 if a time.conf rule line looks well-formed; warns + returns 1 if not.
# Keeps a malformed rule (wrong field count, or an HH:MM colon pam_time would
# misparse) OUT of the file, so a typo can never lock the user out.
_pam_rule_valid() {
  local -r line=$1
  local -r semis="${line//[^;]/}"
  if (( ${#semis} != 3 )); then
    _log_warn "PAM rule skipped (need 4 ';'-separated fields): $line"
    return 1
  fi
  if [[ "$line" =~ [0-9]:[0-9] ]]; then
    _log_warn "PAM rule skipped (colon in time; pam_time uses HHMM, e.g. 2100-0500): $line"
    return 1
  fi
  return 0
}

# Re-assert the PAM time.conf rules inside a managed marker block (tail of file).
# Verify-only for common-account (editing it risks breaking pam-auth-update).
# One rule per zone (static + dynamic) at level nosudo or higher: nosudo denies
# the sudo service, nologin and above deny every service. pam_time ANDs all
# matching lines, so overlapping zones need no merging. BSS_PAM_BLOCK lines are
# appended verbatim. Called by re-arm and by every tick (grants, usage limits).
_reassert_pam() {
  local failsafe=false
  _in_failsafe && failsafe=true
  # In the failsafe window an existing block is emptied even if enforcement is off.
  if [[ "$failsafe" != true && "${BSS_REARM_ENFORCE_PAM:-false}" != "true" ]]; then
    _log_debug "PAM re-assert disabled."
    return 0
  fi
  local -r conf="${BSS_PAM_TIME_CONF:-/etc/security/time.conf}"
  local -r common_account="${BSS_PAM_COMMON_ACCOUNT:-/etc/pam.d/common-account}"
  local -r begin="# >>> bedtime-rearm managed >>> DO NOT EDIT BELOW THIS LINE"
  local -r end="# <<< bedtime-rearm managed <<<"
  local -r failsafe_note="# Failsafe window $(_format_time "$BSS_FAILSAFE_START")-$(_format_time "$BSS_FAILSAFE_END"): no rules active."

  if [[ ! -f "$conf" ]]; then
    _log_warn "$conf not found; skipping PAM re-assert."
    return 0
  fi
  # Nothing to lift if we never wrote a block.
  if [[ "$failsafe" == true ]] && ! grep -qF "$begin" "$conf"; then
    return 0
  fi

  # Enforcement point: without pam_time active in common-account the rules do
  # nothing. Refuse to write a rule that would give a false sense of security.
  if [[ "$failsafe" != true ]] && ! grep -Eq '^[[:space:]]*account[[:space:]]+(required|requisite)[[:space:]]+pam_time\.so' \
        "$common_account" 2>/dev/null; then
    _log_warn "pam_time.so is NOT active in /etc/pam.d/common-account; time.conf rules will not be enforced."
    _log_warn "Add 'account required pam_time.so' there (see README), then re-run. Skipping time.conf edit."
    return 0
  fi

  local -a valid=()
  local line
  if [[ "$failsafe" != true ]]; then
    _zones_ensure
    local -i i
    local times
    for i in "${!ZONE_LEVEL[@]}"; do
      (( ZONE_LEVEL[i] >= BSS_LVL_NOSUDO )) || continue
      times="!Al$(_min_to_hhmm "${ZONE_START[i]}")-$(_min_to_hhmm "${ZONE_END[i]}")"
      if (( ZONE_LEVEL[i] >= BSS_LVL_NOLOGIN )); then
        line="*; *; ${BSS_USER_NAME}; ${times}"
      else
        line="sudo; *; ${BSS_USER_NAME}; ${times}"
      fi
      _pam_rule_valid "$line" && valid+=("$line")
    done
    if [[ -n "${BSS_PAM_BLOCK+x}" ]]; then
      for line in "${BSS_PAM_BLOCK[@]}"; do
        [[ -z "${line//[[:space:]]/}" ]] && continue      # skip blank lines
        _pam_rule_valid "$line" && valid+=("$line")
      done
    fi
  fi

  # Build the managed block from the validated rules (written verbatim).
  local block
  block="${begin}"$'\n'
  block+="# Regenerated from ${CONFIG_FILE:-/etc/bedtime-shutdown.conf} (BSS_ZONES + BSS_PAM_BLOCK) by the bedtime tick / re-arm."$'\n'
  block+="# Manual edits from the begin-marker to EOF are overwritten on re-arm."$'\n'
  block+="# pam_time ANDs all matching rules; format: <services>; <ttys>; <users>; <times>"$'\n'
  if [[ "$failsafe" == true ]]; then
    block+="${failsafe_note}"$'\n'
  elif (( ${#valid[@]} == 0 )); then
    block+="# No zone at level nosudo or higher is active: no rules."$'\n'
  else
    for line in "${valid[@]}"; do
      block+="${line}"$'\n'
    done
  fi
  block+="${end}"

  # Compose the desired file: everything above the begin-marker + the fresh block.
  # Trailing blank lines above the marker are trimmed so the single separator we
  # add is idempotent - otherwise each run would append one more blank line,
  # rewrite the file, and log "Updated" forever.
  local tmp
  tmp=$(mktemp) || { _log_error "mktemp failed."; return 1; }
  local -a above
  mapfile -t above < <(awk -v b="$begin" 'index($0,b){exit} {print}' "$conf")
  while (( ${#above[@]} > 0 )) && [[ -z "${above[-1]}" ]]; do
    unset 'above[-1]'
  done
  { (( ${#above[@]} > 0 )) && printf '%s\n' "${above[@]}"; printf '\n%s\n' "$block"; } > "$tmp"

  if cmp -s "$tmp" "$conf"; then
    _log_debug "time.conf managed block already current."
    rm -f "$tmp"
    return 0
  fi

  if [[ "${DRY_RUN:-false}" == "true" ]]; then
    _log "[DRY-RUN] would update managed block in $conf:"
    diff -u "$conf" "$tmp" 2>/dev/null || true
    rm -f "$tmp"
    return 0
  fi

  # Back up only a real rule set: the failsafe writes at 09:00 and 10:00 would
  # otherwise leave the emptied block in the .bak every day.
  if [[ "$failsafe" != true ]] && ! grep -qF "$failsafe_note" "$conf"; then
    cp -a "$conf" "${conf}.bedtime.bak" 2>/dev/null && _log_debug "backed up -> ${conf}.bedtime.bak"
  fi
  # Real deploys run as root (-o root); the plain-install / mv fallbacks only
  # matter for non-root tests against a temp BSS_PAM_TIME_CONF.
  install -m 0644 -o root -g root "$tmp" "$conf" 2>/dev/null \
    || install -m 0644 "$tmp" "$conf" 2>/dev/null \
    || mv "$tmp" "$conf"
  rm -f "$tmp" 2>/dev/null || true
  _log "Updated PAM managed block in $conf."
}
# }}} = PAM RE-ASSERT ========================================================

# {{{ = SERVER GUARD =========================================================
# Hosts bedtime-shutdown must never act on (no poweroff, no sleep, no PAM edit).
# A constant here, not a config var, so it applies before any config exists.
# Matched against the full and the short hostname.
[[ -v BSS_SERVER_HOSTS ]] || declare -ra BSS_SERVER_HOSTS=(saito 11001001.org 11001001)

# Test overrides (BSS_TEST_*) are honoured for non-root runs only: as root they
# would be a one-word bypass (sudo lets an ALL-user set env vars on the command line).
_bss_test_env() { [[ $EUID -ne 0 && -n "${!1:-}" ]]; }

_bss_hostname() {
  if _bss_test_env BSS_TEST_HOSTNAME; then printf '%s' "$BSS_TEST_HOSTNAME"; return 0; fi
  uname -n
}

# True if this host is on the server list (deterministic; used at runtime).
_is_server_host() {
  local full short h
  full=$(_bss_hostname)
  short=${full%%.*}
  for h in "${BSS_SERVER_HOSTS[@]}"; do
    [[ "$full" == "$h" || "$short" == "$h" ]] && return 0
  done
  return 1
}

# True if sshd (or OpenSSH 9.8+ sshd-session) is an ancestor of this process.
# Walks the process tree because sudo strips the SSH_* variables.
_is_remote_session() {
  local pid=$$ comm
  while (( pid > 1 )); do
    comm=$(< "/proc/${pid}/comm") 2>/dev/null || return 1
    [[ "$comm" == sshd* ]] && return 0
    pid=$(awk '/^PPid:/ { print $2 }' "/proc/${pid}/status" 2>/dev/null) || return 1
    [[ -n "$pid" ]] || return 1
  done
  return 1
}

# True if anything suggests a graphical desktop: graphical default target, an
# enabled display manager, or a live x11/wayland login session (sway from a TTY).
_has_graphical_hint() {
  [[ "$(systemctl get-default 2>/dev/null)" == graphical.target ]] && return 0
  systemctl is-enabled --quiet display-manager.service 2>/dev/null && return 0
  local sid
  while read -r sid _; do
    [[ -n "$sid" ]] || continue
    [[ "$(loginctl show-session "$sid" -p Type --value 2>/dev/null)" =~ ^(x11|wayland)$ ]] && return 0
  done < <(loginctl list-sessions --no-legend 2>/dev/null)
  return 1
}

# Best-effort reasons this may be a server (one per line, none = looks fine).
# For install-time warnings only; never used to skip protection.
_server_signals() {
  _is_server_host && echo "hostname '$(_bss_hostname)' is on the server list (BSS_SERVER_HOSTS in bedtime-lib.sh)"
  _has_graphical_hint || echo "no graphical desktop: default target is '$(systemctl get-default 2>/dev/null)', no display manager, no x11/wayland session"
  _is_remote_session && echo "this is a remote (SSH) session - the target is the REMOTE machine"
  return 0
}

# Prominent red warning box on stderr: _warn_banner TITLE [LINE..]
_warn_banner() {
  local -r title=$1; shift
  local -r bar="!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"
  local line
  {
    printf '\n\033[1;41;97m%s\033[0m\n' "$bar"
    printf '\033[1;31m  %s\033[0m\n\n' "$title"
    for line in "$@"; do printf '\033[31m  %s\033[0m\n' "$line"; done
    printf '\033[1;41;97m%s\033[0m\n\n' "$bar"
  } >&2
}

# Ask the user to type this machine's hostname (full or short); 0 on a match.
# The "type the name to confirm" pattern: it makes you check WHICH host this is.
_confirm_hostname() {
  local -r want=$(_bss_hostname)
  local ans=""
  if ! { true <>/dev/tty; } 2>/dev/null; then
    _log_error "No terminal to confirm on; refusing."
    return 1
  fi
  printf "Type this machine's hostname to continue (anything else aborts): " >/dev/tty
  IFS= read -r ans </dev/tty || return 1
  [[ -n "$ans" && ( "$ans" == "$want" || "$ans" == "${want%%.*}" ) ]]
}
# }}} = SERVER GUARD =========================================================

# {{{ = TAMPER PROTECTION ====================================================
# Friction against impulsive bypasses (uninstall, unlock, redeploy) while any
# zone (level locked or higher) is active. Never inside the failsafe window.
declare -ri BSS_TAMPER_LEN_MIN=20 BSS_TAMPER_LEN_MAX=1000

# True if any zone is configured (every level includes "locked").
_tamper_enabled() {
  _zones_ensure
  local -i i
  for i in "${!ZONE_LEVEL[@]}"; do
    (( ZONE_LEVEL[i] >= BSS_LVL_LOCKED )) && return 0
  done
  return 1
}

_now_epoch() {
  if _bss_test_env BSS_TEST_EPOCH; then printf '%s' "$BSS_TEST_EPOCH"; return 0; fi
  date +%s
}

_tamper_now() {
  if _bss_test_env BSS_TEST_NOW; then printf '%s' "${BSS_TEST_NOW//:/}"; return 0; fi
  if _bss_test_env BSS_TEST_EPOCH; then date -d "@${BSS_TEST_EPOCH}" +%H%M; return 0; fi
  date +%H%M
}

# Print every problem with the tamper settings (none = valid); 1 if invalid.
_tamper_validate() {
  local -i bad=0 delay expiry
  delay=${BSS_TAMPER_UNINSTALL_DELAY_H:-24}
  expiry=${BSS_TAMPER_REQUEST_EXPIRY_H:-72}
  if (( expiry < delay + 24 )); then
    echo "BSS_TAMPER_REQUEST_EXPIRY_H (${expiry}) must be >= BSS_TAMPER_UNINSTALL_DELAY_H + 24 ($(( delay + 24 ))), or a request may expire before an unprotected slot"
    bad=1
  fi
  if [[ ! "${BSS_TAMPER_CHALLENGE_MODE:-words}" =~ ^(words|chars)$ ]]; then
    echo "BSS_TAMPER_CHALLENGE_MODE must be 'words' or 'chars' (got '${BSS_TAMPER_CHALLENGE_MODE}')"
    bad=1
  fi
  return "$bad"
}

# True if tamper protection is configured, valid and a zone is active now.
# An invalid config counts as OFF (with a warning): it must never lock you out.
_tamper_active() {
  _tamper_enabled || return 1
  _in_failsafe && return 1
  local problems
  if ! problems=$(_tamper_validate); then
    _log_warn "Tamper protection config invalid, treated as OFF: ${problems//$'\n'/; }"
    return 1
  fi
  _zone_level_now
  (( ZONE_LVL >= BSS_LVL_LOCKED ))
}

# True if tamper protection applies at all (configured + valid, not a server).
_tamper_applies() {
  _tamper_enabled || return 1
  _is_server_host && return 1
  _tamper_validate >/dev/null
}

_tamper_in_rescue() {
  systemctl is-active --quiet rescue.target 2>/dev/null \
    || systemctl is-active --quiet emergency.target 2>/dev/null \
    || [[ "$(systemctl is-system-running 2>/dev/null)" == maintenance ]]
}

# Log why ACTION is refused right now (inside the protected window).
_tamper_refuse() {
  local -r action=$1
  local until; until=$(_zone_level_until "$BSS_LVL_LOCKED")
  _log_error "Tamper protection: '$action' is blocked while a zone is active (until $(_format_time "$until"))."
  _tamper_in_rescue && _log_error "Rescue/emergency mode does not lift this."
  _log_error "Sleep on it. Try again after $(_format_time "$until")."
}

# Gate for a weakening ACTION: 0 = may proceed (challenge passed, or protection
# not applicable), 1 = refused/aborted. Dry runs stop before the challenge.
_tamper_gate() {
  local -r action=$1
  if _is_server_host; then
    _log_warn "Server host ($(_bss_hostname)): tamper protection skipped for '$action'."
    return 0
  fi
  if ! _tamper_enabled; then
    _log_debug "Tamper protection not configured; '$action' allowed."
    return 0
  fi
  if _tamper_active; then _tamper_refuse "$action"; return 1; fi
  _tamper_validate >/dev/null || return 0   # invalid = off (warned above)
  if [[ "${DRY_RUN:-false}" == "true" ]]; then
    _log "[DRY-RUN] '$action' would now require the typing challenge."
    return 0
  fi
  _tamper_challenge "$action"
}
# }}} = TAMPER PROTECTION ====================================================

# {{{ = TYPING CHALLENGE =====================================================
# Random text: lowercase words (dictionary, else pronounceable pseudo-words) or
# 5-char [a-z0-9] groups; single spaces, no line breaks. _challenge_text LEN MODE
_challenge_text() {
  local -ri len=$1
  local -r mode=$2
  local -r cons="bcdfghjklmnprstvz" vows="aeiou" alnum="abcdefghijklmnopqrstuvwxyz0123456789"
  local -a dict=()
  local text="" word
  local -i i n
  if [[ "$mode" == words && -r /usr/share/dict/words ]]; then
    mapfile -t dict < <(grep -E '^[a-z]{3,8}$' /usr/share/dict/words 2>/dev/null || true)
  fi
  while (( ${#text} < len )); do
    word=""
    if [[ "$mode" == chars ]]; then
      for (( i = 0; i < 5; i++ )); do word+=${alnum:$(( ${SRANDOM:-$RANDOM} % 36 )):1}; done
    elif (( ${#dict[@]} >= 1000 )); then
      word=${dict[$(( ${SRANDOM:-$RANDOM} % ${#dict[@]} ))]}
    else
      n=$(( 2 + ${SRANDOM:-$RANDOM} % 2 ))   # 2-3 consonant-vowel syllables
      for (( i = 0; i < n; i++ )); do
        word+=${cons:$(( ${SRANDOM:-$RANDOM} % ${#cons} )):1}${vows:$(( ${SRANDOM:-$RANDOM} % ${#vows} )):1}
      done
      (( ${SRANDOM:-$RANDOM} % 3 == 0 )) && word+=${cons:$(( ${SRANDOM:-$RANDOM} % ${#cons} )):1}
    fi
    text+=${text:+ }$word
  done
  printf '%s' "$text"
}

# Typing-tutor overlay: the reference text is shown dim; each keystroke
# overwrites its cell in place (green = right, red = wrong), so input and
# reference always wrap identically. Backspace corrects, Enter is accepted only
# when everything is right, Ctrl-C aborts. Pasted input (bracketed paste, or a
# burst of >2 queued keys) is dropped. Talks to /dev/tty directly, so it works
# with stdout piped to a log. _tamper_challenge ACTION; 0 = passed.
_tamper_challenge() {
  local -r action=$1
  local -i len=${BSS_TAMPER_CHALLENGE_LENGTH:-200}
  (( len < BSS_TAMPER_LEN_MIN )) && len=BSS_TAMPER_LEN_MIN
  (( len > BSS_TAMPER_LEN_MAX )) && len=BSS_TAMPER_LEN_MAX
  local -r mode=${BSS_TAMPER_CHALLENGE_MODE:-words}
  local -ri max_err_pct=${BSS_TAMPER_CHALLENGE_MAX_ERRORS_PCT:-0}

  local -i tty
  if ! { : <>/dev/tty; } 2>/dev/null; then
    _log_error "Tamper protection: '$action' needs an interactive terminal for the typing challenge."
    return 1
  fi
  exec {tty}<>/dev/tty
  local saved_stty
  saved_stty=$(stty -g <&"$tty")
  # Restore the terminal however we leave (incl. Ctrl-C, which aborts the caller).
  # shellcheck disable=SC2064  # expand now: tty/saved_stty are locals
  trap "printf '\033[?2004l\033[0m\n' >&$tty; stty '$saved_stty' <&$tty; exit 130" INT TERM
  stty -echo -icanon min 1 time 0 <&"$tty"
  printf '\033[?2004h' >&"$tty"   # bracketed paste: pastes arrive wrapped in ESC[200~ .. ESC[201~

  local -i width rc=1
  width=$(stty size <&"$tty" 2>/dev/null | awk '{ print $2 }') || width=80
  (( width > 81 )) && width=81
  (( width < 30 )) && width=30
  width=$(( width - 1 ))   # never fill the last column (autowrap quirks)

  local text line word key seq burst status esc queued_key c_
  local -a words lines row col
  local -i i r c pos wrong errors nrows done_ok=0 queued
  while (( ! done_ok )); do
    text=$(_challenge_text "$len" "$mode")
    len=${#text}
    # Word-wrap; the space at a break stays at the end of its line.
    read -ra words <<<"$text"
    lines=() line=""
    for word in "${words[@]}"; do
      if [[ -z "$line" ]]; then line=$word
      elif (( ${#line} + 1 + ${#word} <= width )); then line+=" $word"
      else lines+=("$line "); line=$word
      fi
    done
    lines+=("$line")
    nrows=${#lines[@]}
    row=() col=() i=0
    for (( r = 0; r < nrows; r++ )); do
      for (( c = 0; c < ${#lines[r]}; c++ )); do row[i]=$r; col[i]=$c; i+=1; done
    done

    {
      printf '\n\033[1mTamper protection: type the text below to confirm "%s".\033[0m\n' "$action"
      printf 'Typos show red - fix them with Backspace. Enter confirms. Ctrl-C aborts. Pasting is ignored.\n\n'
      # Reserve the rows first (forces any scrolling now), then remember the origin.
      for (( i = 0; i < nrows + 2; i++ )); do printf '\n'; done
      printf '\033[%dA\0337' $(( nrows + 2 ))
      for line in "${lines[@]}"; do printf '\033[2m%s\033[0m\n' "$line"; done
    } >&"$tty"

    # Move the cursor to cell I (I == len: just after the last character).
    _ch_goto() {
      local -i gr gc
      if (( $1 < len )); then gr=${row[$1]} gc=${col[$1]}; else gr=${row[len-1]} gc=$(( ${col[len-1]} + 1 )); fi
      printf '\0338' >&"$tty"
      (( gr > 0 )) && printf '\033[%dB' "$gr" >&"$tty"
      (( gc > 0 )) && printf '\033[%dC' "$gc" >&"$tty"
      return 0
    }
    _ch_status() {
      printf '\0338\033[%dB\r\033[K%s' $(( nrows + 1 )) "$1" >&"$tty"
      _ch_goto "$pos"
    }

    pos=0 wrong=0 errors=0
    local -a typed=()
    status="0/${len} - Enter confirms, Ctrl-C aborts"
    _ch_status "$status"
    while :; do
      IFS= read -rsn1 -d '' -u "$tty" key || break
      # Burst = paste (or a scripted feed): more than 2 keys already queued.
      burst=""
      while read -t 0 -u "$tty" && IFS= read -rsn1 -d '' -t 0.005 -u "$tty" queued_key 2>/dev/null; do
        burst+=$queued_key
      done
      if (( ${#burst} > 2 )); then
        _ch_status $'\033[33mPaste ignored - type it.\033[0m'
        continue
      fi
      seq="$key$burst"
      for (( queued = 0; queued < ${#seq}; queued++ )); do
        key=${seq:queued:1}
        case "$key" in
          $'\e')
            # Bracketed paste start: swallow everything up to ESC[201~.
            esc=${seq:queued+1}
            while IFS= read -rsn1 -d '' -t 0.05 -u "$tty" c_; do esc+=$c_; [[ "$esc" =~ ^\[[0-9\;]*[~A-Za-z] ]] && break; done
            if [[ "$esc" == "[200~"* ]]; then
              while [[ "$esc" != *$'\e[201~' ]] && IFS= read -rsn1 -d '' -t 0.5 -u "$tty" c_; do esc+=$c_; done
              _ch_status $'\033[33mPaste ignored - type it.\033[0m'
            fi
            break   # rest of seq was part of the escape sequence
            ;;
          $'\n'|$'\r')
            if (( pos == len && wrong == 0 )); then done_ok=1; break 2; fi
            if (( wrong > 0 )); then
              _ch_status $'\033[31m'"${wrong} wrong character(s) left - fix them first."$'\033[0m'
            else
              _ch_status "Not finished: ${pos}/${len}."
            fi
            ;;
          $'\x7f'|$'\b')
            (( pos > 0 )) || continue
            pos=$(( pos - 1 ))
            [[ "${typed[pos]}" != "${text:pos:1}" ]] && wrong=$(( wrong - 1 ))
            _ch_goto "$pos"
            printf '\033[2m%s\033[0m' "${text:pos:1}" >&"$tty"
            _ch_status "${pos}/${len} - ${wrong} wrong"
            ;;
          [[:print:]])
            (( pos < len )) || continue
            typed[pos]=$key
            _ch_goto "$pos"
            if [[ "$key" == "${text:pos:1}" ]]; then
              printf '\033[32m%s\033[0m' "$key" >&"$tty"
            else
              # Show the EXPECTED character on red, so a wrong space is visible too.
              printf '\033[41;97m%s\033[0m' "${text:pos:1}" >&"$tty"
              wrong=$(( wrong + 1 )) errors=$(( errors + 1 ))
            fi
            pos=$(( pos + 1 ))
            if (( max_err_pct > 0 && errors * 100 > max_err_pct * len )); then
              _ch_status $'\033[31mToo many typos - new text.\033[0m'
              printf '\0338\033[%dB\n' $(( nrows + 2 )) >&"$tty"
              sleep 1
              continue 3
            fi
            _ch_status "${pos}/${len} - ${wrong} wrong"
            ;;
        esac
      done
    done
    break   # read failed (EOF)
  done

  printf '\0338\033[%dB\n\033[?2004l' $(( nrows + 2 )) >&"$tty"
  stty "$saved_stty" <&"$tty"
  trap - INT TERM
  exec {tty}>&-
  unset -f _ch_goto _ch_status
  if (( done_ok )); then
    _log "Typing challenge passed for '$action'."
    rc=0
  else
    _log_error "Typing challenge not completed; '$action' aborted."
  fi
  return "$rc"
}
# }}} = TYPING CHALLENGE =====================================================
