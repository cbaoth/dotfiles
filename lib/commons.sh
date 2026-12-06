# -*- mode: sh; sh-shell: bash; indent-tabs-mode: nil; tab-width: 2 -*-
# vim: ft=bash:et:ts=2:sts=2:sw=2
# code: language=bash insertSpaces=true tabSize=2
# shellcheck shell=bash disable=SC2148
#
# ~/lib/commons.sh: Common shell function library.
#
# All functions are written in a way that they work on both, zsh and bash

# declare +r makes the variable mutable, this is to allow script reload in zsh
# e.g. when making changes to this script without needing to restart the shell
# note that this does not work in bash (warnings, variable values persist)
declare +r CL_SCRIPT_PATH CL_SCRIPT_FILE CL_TIMESTAMP_FORMAT
# constants
# bash: $0 is the shell name when sourcing (e.g. -bash for login shells), use BASH_SOURCE[0] instead
# zsh: $0 is correctly set to the sourced file path
if [[ -n "${BASH_VERSION:-}" ]]; then
  _cl_self="${BASH_SOURCE[0]}"
else
  _cl_self="$0"
fi
CL_SCRIPT_PATH="$(cd "$(dirname "${_cl_self}")" 2>/dev/null && pwd -P || exit 1)"
CL_SCRIPT_FILE="$(basename "${_cl_self}")"
unset _cl_self
# used given date format for print/log messages
CL_TIMESTAMP_FORMAT="%Y-%m-%dT%H:%M:%S.%3N%z"  # full timestamp with milliseconds (GNU date)
declare -r CL_SCRIPT_PATH CL_SCRIPT_FILE CL_TIMESTAMP_FORMAT
export CL_SCRIPT_PATH CL_SCRIPT_FILE CL_TIMESTAMP_FORMAT

# {{{ = LIBRARIES ============================================================
# include shell script library SCRIPT_FILE searching in:
# SCRIPT_PATH, SCRIPT_PATH/lib/, SCRIPT_PATH/../lib/, ~/lib/, /lib/, /usr/lib/
# if not fount, print error message (optionaly custom ERROR_MSG) and return 1
# shellcheck disable=SC1090
cl::include_lib() {
  if [[ -z "${2:-}" ]]; then
    printf "Usage: %s\n" "$(cl::func_name) SCRIPT_PATH SCRIPT_FILE [ERROR_MSG..]"
    return 1
  fi

  local -r script_path="$1"
  local -r script_file="$2"
  shift 2
  local -r error_message="${*:-}"

  if (( ${DEBUG_LVL:-0} >= 2 )) && [[ ! -d "${script_path}" ]]; then
    printf "DBG(2): SCRIPT_PATH [%s] not found" "${script_path}"
  fi

  if [[ -f "${script_path}/${script_file}" ]]; then
    source "${script_path}/${script_file}" || return 1
  elif [[ -f "${script_path}/lib/${script_file}" ]]; then
    source "${script_path}/lib/${script_file}" || return 1
  elif [[ -f "${script_path}/../lib/${script_file}" ]]; then
    source "${script_path}/../lib/${script_file}" || return 1
  elif [[ -f "$HOME/lib/${script_file}" ]]; then
    source "$HOME/lib/${script_file}" || return 1
  elif [[ -f "/lib/${script_file}" ]]; then
    source "/lib/${script_file}" || return 1
  elif [[ -f "/usr/lib/${script_file}" ]]; then
    source "/usr/${script_file}" || return 1
  else
    if [[ -n "${error_message}" ]]; then
      printf "%s\n" "${error_message}" >&2
    else
      printf "ERROR: Script [%s] not found in any known lib path\n" \
        "${script_file}" >&2
    fi
    return 1
  fi
  return 0
}

# include termfx.sh lib
#set -o allexport
#if ! cl::include_lib "${CL_SCRIPT_PATH}" termfx.sh \
#       "WARNING: Script [termfx.sh] not found, text effects disabled"; then
#  cl::fx() { :; } # implement dummy method so everygint still works
#fi
#set +o allexport
# }}} = LIBRARIES ============================================================

# {{{ = TEXT FX ==============================================================
declare -A +r FX_MAP  # +r just in case this cript is re-loaded, see -r below
# initialize fx map, skip if term unsuported
if [[ -n "${TERM:-}" && "${TERM}" != *dumb* ]]; then
  # foreground colors
  FX_MAP[black]="$(tput setaf 0)"
  FX_MAP[red]="$(tput setaf 1)"
  FX_MAP[green]="$(tput setaf 2)"
  FX_MAP[yellow]="$(tput setaf 3)"
  FX_MAP[blue]="$(tput setaf 4)"
  FX_MAP[magnta]="$(tput setaf 5)"
  FX_MAP[cyan]="$(tput setaf 6)"
  FX_MAP[white]="$(tput setaf 7)"
  FX_MAP[black+]="$(tput setaf 8)"
  FX_MAP[red+]="$(tput setaf 9)"
  FX_MAP[green+]="$(tput setaf 10)"
  FX_MAP[yellow+]="$(tput setaf 11)"
  FX_MAP[blue+]="$(tput setaf 12)"
  FX_MAP[magnta+]="$(tput setaf 13)"
  FX_MAP[cyan+]="$(tput setaf 14)"
  FX_MAP[white+]="$(tput setaf 15)"
  # backgrud colors
  FX_MAP[b_black]="$(tput setab 0)"
  FX_MAP[b_red]="$(tput setab 1)"
  FX_MAP[b_green]="$(tput setab 2)"
  FX_MAP[b_yellow]="$(tput setab 3)"
  FX_MAP[b_blue]="$(tput setab 4)"
  FX_MAP[b_magnta]="$(tput setab 5)"
  FX_MAP[b_cyan]="$(tput setab 6)"
  FX_MAP[b_white]="$(tput setab 7)"
  FX_MAP[b_black+]="$(tput setab 8)"
  FX_MAP[b_red+]="$(tput setab 9)"
  FX_MAP[b_green+]="$(tput setab 10)"
  FX_MAP[b_yellow+]="$(tput setab 11)"
  FX_MAP[b_blue+]="$(tput setab 12)"
  FX_MAP[b_magnta+]="$(tput setab 13)"
  FX_MAP[b_cyan+]="$(tput setab 14)"
  FX_MAP[b_white+]="$(tput setab 15)"
  # text effects
  FX_MAP[b]="$(tput bold)" # bold
  FX_MAP[d]="$(tput dim)" # dim
  FX_MAP[u]="$(tput smul)" # underline
  FX_MAP[u-]="$(tput rmul)" # underline off
  FX_MAP[i]="$(tput rev)" # reversed
  FX_MAP[s]="$(tput smso)" # standout
  FX_MAP[s-]="$(tput rmso)" # standout off
  FX_MAP[r]="$(tput sgr0)" # reset
  # bad practice (thus oftentimes not supported)
  FX_MAP[blink]="$(tput blink)"
  FX_MAP[invisible]="$(tput invis)"
fi
declare -r FX_MAP

# convenient way to set one or more terimnal text effects at once
cl::fx() {
  # unsupported terminal, return
  [[ -z "${TERM:-}" || "${TERM}" == *dumb* ]] && return 1
  # help & usage
  local -r usage="cl::fx STYLE.."
  local help
  ! IFS='' read -r -d '' help <<EOF
Usage: $usage

Styles:
  Text Colors (0-7):
    black, red, green, yellow, blue, magenta, cyan, white

  Text Colors Light (8-15):
    black+, red+, green+, yellow+, blue+, magenta+, cyan+, white+

  Background Colors (0-7):
    b_black, b_red, b_green, b_yellow, b_blue, b_magenta, b_cyan,
    b_white

  Background Colors Light (8-15):
    b_black+, b_red+, b_green+, b_yellow+, b_blue+, b_magenta+,
    b_cyan+, b_white+

  Text Effects:
    b    bold
    d    dim
    u    underline start
    u-   underline stop
    i    reversed (invert back and foreground color)
    s    standout start
    s-   standout stop
    r    reset styles (set default style)

  Others (considered bad practice, oftentimes not supported):
    blink, invisible

Example:
  printf "%%sERROR:%%s %%sunderlined%%s back to normal\\\\n" \\
    "\$(cl::fx b red+ b_white+)" \\
    "\$(cl::fx r)" \\
    "\$(cl::fx b u red)" \\
    "\$(cl::fx r)"
EOF
  local -r _help

  # parse arguments
  if [[ -z "${1:-}" ]]; then
    printf "Usage: %s\n" "${usage}"
    return 1
  fi
  if [[ "$1" =~ ^(-h|--help)$ ]]; then
    printf '%s' "${help}"
    return 0
  fi

  # process arguments
  for s in "$@"; do
    printf "%s" "${FX_MAP[$s]}"
  done
}

# execute multiple tput commands at once, ignore and return gracefully if tput
# not available
cl::tputs() {
  if [[ -z "${1:-}" ]]; then
    printf "Usage: cl::tputs STYLE.."
    return 1
  fi
  if ! command -v tput >& /dev/null; then
    return 0  # tput command not found
  fi

  # send individual commands to tput
  #paste -sd "\n" - <<<"$@"
  IFS=$'\n' printf "%s\n" "$@"  | tput -S
}

# print 256-color table
cl::color_table() {
  for i in {0..255}; do
    printf '\e[1m\e[37m\e[48;5;%dm%03d\e[0m ' "$i" "$i"
    if (( i >= 16 )) && (( $(( i % 6 )) == 3 )) || (( i == 15 )); then
      printf '\n'
    fi
  done
}
# }}} = TEXT FX ==============================================================

# {{{ = FUNC FUNCTIONS =======================================================
# get function name (for bash and zsh)
cl::func_name() {
  printf "%s" "${FUNCNAME[1]-${funcstack[2]}}"
}

# get function caller name (for bash and zsh)
cl::func_caller() {
  printf "%s" "${FUNCNAME[2]-${funcstack[3]}}"
}
# }}} = FUNC FUNCTIONS =======================================================

# {{{ = PRINT FUNCTONS =======================================================
# print command array adding quotes as needed
# usage: cl::p_cmd [-t|--timestamp] [--] CMD_ARRAY..
# Note: CMD_ARRAY must not start with -t, --timestamp, or -- without using [--]
# example:
#   # instead of the basic scenario in which quotes are lost:
#   _grep=(grep -i -E "^[0-9]+ foo")
#   echo "> ${_grep[@]}"
#   > grep -i -E ^[0-9]+ foo
#   # this function will restore quotes where needed:
#   echo "> $(cl::p_cmd "${_grep[@]})"
#   > grep -i -E "^[0-9]+ foo"
cl::p_cmd() {
  local timestamp=""
  case "${1:-}" in
    -t|--timestamp)
      timestamp="${CL_TIMESTAMP_FORMAT:+$(date +"${CL_TIMESTAMP_FORMAT}")}"
      shift
      ;;
  esac
  [[ "${1:-}" == "--" ]] && shift

  local cmd=("$@")
  local output=""

  for arg in "${cmd[@]}"; do
    # shellcheck disable=SC1003
    if [[ $arg =~ '[ |&;()<>*?"\`$\\'"'"']' ]]; then
      output+="\"$arg\" "
    else
      output+="$arg "
    fi
  done

  echo "${timestamp:+${timestamp} }${output% }"
}

# print and exec command array adding quotes to command line output as needed
# usage: cl::p_exec [-t|--timestamp] [--] CMD_ARRAY..
# Note: CMD_ARRAY must not start with -t, --timestamp, or -- without using [--]
cl::p_exec() {
  local timestamp=""
  case "${1:-}" in
    -t|--timestamp)
      timestamp="${CL_TIMESTAMP_FORMAT:+$(date +"${CL_TIMESTAMP_FORMAT}")}"
      shift
      ;;
  esac
  [[ "${1:-}" == "--" ]] && shift

  local cmd=("$@")
  echo "${timestamp:+${timestamp} }> $(cl::p_cmd -- "${cmd[@]}")"
  "${cmd[@]}"
}

# join stdin lines into a single line, escaping \r and NUL bytes
# usage: cl::join_lines [-s SEP] [-m MAX] [-e SUFFIX] [-n]
#   -s, --sep SEP         separator inserted between lines (default: literal \n)
#   -m, --max MAX         max output bytes; 0 = no limit (default: 0)
#   -e, --ellipsis SUFFIX appended only when truncated; counts toward MAX (default: ...)
#   -n, --no-newline      suppress the trailing newline
# \r and NUL bytes in input are escaped as \r and \x00 in output.
# truncation is byte-exact (not character-based); requires perl.
# example:
#   some_cmd |& cl::join_lines -m 256
#   printf "line1\nline2\nline3\n" | cl::join_lines -s " | "
cl::join_lines() {
  local sep='\n'
  local -i max=0
  local suffix='...'
  local -i no_newline=0
  local usg="cl::join_lines [-s SEP] [-m MAX] [-e SUFFIX] [-n]"

  while [[ "${1:-}" == -* ]]; do
    case "$1" in
      -s|--sep)
        [[ $# -lt 2 ]] && { cl::p_usg "$usg"; return 1; }
        sep="$2"; shift 2 ;;
      -m|--max)
        if [[ $# -lt 2 ]] || [[ ! "$2" =~ ^[0-9]+$ ]]; then
          cl::p_usg "$usg"; return 1
        fi
        max="$2"; shift 2 ;;
      -e|--ellipsis)
        [[ $# -lt 2 ]] && { cl::p_usg "$usg"; return 1; }
        suffix="$2"; shift 2 ;;
      -n|--no-newline)
        no_newline=1; shift ;;
      --)
        shift; break ;;
      *)
        cl::p_usg "$usg"; return 1 ;;
    esac
  done

  if [[ $# -gt 0 ]]; then
    cl::p_usg "$usg"; return 1
  fi

  perl -e '
    use bytes;
    binmode STDIN;
    binmode STDOUT;
    my ($sep, $max, $suffix, $no_nl) = @ARGV;
    $max += 0;
    my $limit = $max > 0 ? $max - length($suffix) : -1;
    $limit = 0 if $max > 0 && $limit < 0;
    my ($buf, $first, $truncated) = ("", 1, 0);
    while (!$truncated && defined(my $line = <STDIN>)) {
      chomp $line;
      $line =~ s/\r/\\r/g;
      $line =~ s/\x00/\\x00/g;
      my $chunk = $first ? $line : ($sep . $line);
      $first = 0;
      if ($max > 0 && length($buf) + length($chunk) > $limit) {
        my $room = $limit - length($buf);
        $buf .= substr($chunk, 0, $room) if $room > 0;
        $truncated = 1;
      } else {
        $buf .= $chunk;
      }
    }
    1 while <STDIN>;
    print $buf;
    print $suffix if $truncated;
    print "\n" unless $no_nl;
  ' -- "$sep" "$max" "$suffix" "$no_newline"
}

# print usage in format: "Usage: USAGE.."
# alternative: ${1?"Usage: $0 [msg]"} (but less nice)
cl::p_usg() {
  if [[ -z "${1:-}" ]]; then
    printf "Usage: %s\n" "$(cl::func_name) USAGE.."
    return 1
  fi

  printf "Usage: %s\n" "$@"
}

# internal: shared implementation of cl::p_msg, cl::p_err and cl::p_war
# usage: cl::_p_log msg|err|war [-t|--timestamp] [--] MSG..
# Each MSG argument is printed on its own line, each line with the prefix.
# Error and warning go to stderr, info to stdout.
cl::_p_log() {
  local -r kind="$1"
  shift
  local timestamp=""
  # exact match, so a message that merely contains "-t" is not an option
  case "${1:-}" in
    -t|--timestamp)
      timestamp="${CL_TIMESTAMP_FORMAT:+$(date +"${CL_TIMESTAMP_FORMAT}")}"
      shift
      ;;
  esac
  [[ "${1:-}" == "--" ]] && shift
  if [[ -z "${1:-}" ]]; then
    cl::p_usg "cl::p_${kind} [-t|--timestamp] [--] MSG.."
    return 1
  fi

  # cl::fx fails on a dumb terminal; "|| true" keeps that from tripping set -e
  local prefix="" suffix="" fx_label="" fx_reset="" fx_msg=""
  local -i fd=1
  fx_reset="$(cl::fx r)" || true
  case "$kind" in
    msg)
      prefix="> "
      ;;
    err)
      fx_label="$(cl::fx white b_red b)" || true
      fx_msg="$(cl::fx u)" || true
      prefix="${fx_label}ERROR:${fx_reset} ${fx_msg}"
      suffix="${fx_reset}"
      fd=2
      ;;
    war)
      fx_label="$(cl::fx black b_yellow)" || true
      prefix="${fx_label}WARNING:${fx_reset} "
      fd=2
      ;;
    *)
      printf "cl::_p_log: unknown kind: %s\n" "$kind" >&2
      return 1
      ;;
  esac

  local line
  for line in "$@"; do
    printf "%s%s%s%s\n" "${timestamp:+${timestamp} }" "$prefix" "$line" "$suffix"
  done >&"$fd"
}

# print an info message in format: "[TIMESTAMP ]> MSG.."
cl::p_msg() {
  cl::_p_log msg "$@"
}

# print an error message to stderr in format: "[TIMESTAMP ]ERROR: MSG.."
cl::p_err() {
  cl::_p_log err "$@"
}

# print a warning message to stderr in format: "[TIMESTAMP ]WARNING: MSG.."
cl::p_war() {
  cl::_p_log war "$@"
}

# log level lookup tables
declare -a +r CL_LOG_LEVEL_NAMES
CL_LOG_LEVEL_NAMES=(INFO DEBUG TRACE)
declare -r CL_LOG_LEVEL_NAMES

# convert debug level names to their numeric representation (0-3)
# Fork-free (case globs instead of printf|tr): cl::p_dbg runs ~100x per shell
# start, and every fork is expensive under PRoot (Android) or on slow hosts.
# The name patterns must match CL_LOG_LEVEL_NAMES (1-based: INFO=1).
cl::_convert_debug_level() {
  if [[ -z "${1:-}" ]]; then
    return 1
  fi

  # normalize input: strip spaces (case is handled by the patterns below)
  local lvl="${1//[[:space:]]/}"

  # numeric input that matches our known range
  if [[ "$lvl" =~ ^[0-9]+$ ]] && (( 10#$lvl <= ${#CL_LOG_LEVEL_NAMES[@]} )); then
    printf "%s" "$(( 10#$lvl ))"
    return 0
  fi

  # name input (case-insensitive)
  case "$lvl" in
    [Ii][Nn][Ff][Oo])     printf "1" ;;
    [Dd][Ee][Bb][Uu][Gg]) printf "2" ;;
    [Tt][Rr][Aa][Cc][Ee]) printf "3" ;;
    *) return 1 ;;
  esac
}

# convert numeric debug level to its uppercase name
cl::_debug_level_name() {
  if [[ -z "${1:-}" ]]; then
    return 1
  fi
  # explicit cases: array indices are 0-based in bash but 1-based in zsh
  case "$1" in
    1) printf "INFO" ;;
    2) printf "DEBUG" ;;
    3) printf "TRACE" ;;
    *) return 1 ;;
  esac
}

# convert numeric debug level to its uppercase NAME(lvl) formatted for terminal output
cl::_debug_level_name_for_term() {
  if [[ -z "${1:-}" ]]; then
    return 1
  fi
  local -r lvl="$1"
  local lvl_name
  lvl_name="$(cl::_debug_level_name "${lvl}")"
  declare -r lvl_name
  case "$lvl_name" in
    INFO)
      printf "%s%s(%s)%s" "$(cl::fx black b_green)" "${lvl_name}" "${lvl}" "$(cl::fx r)"
      ;;
    DEBUG)
      printf "%s%s(%s)%s" "$(cl::fx black b_yellow)" "${lvl_name}" "${lvl}" "$(cl::fx r)"
      ;;
    TRACE)
      printf "%s%s(%s)%s" "$(cl::fx black b_cyan)" "${lvl_name}" "${lvl}" "$(cl::fx r)"
      ;;
    *)
      return 1
      ;;
  esac
}

# get all supported log level arguments (names and numbers)
cl::_get_all_log_level_args() {
  # Iterate values, not indices: bash arrays are 0-based, zsh 1-based.
  local name out=""
  local -i i=0
  for name in "${CL_LOG_LEVEL_NAMES[@]}"; do
    (( ++i ))
    out+="${out:+, }${i}, ${name}"
  done
  printf "%s" "${out}"
}

# TODO consider option (vs. mandatory arg) to set local debug level (e.g. -l|--local-lvl or -0, -1, -2, -3)
# TODO consider renaming to cl::log and cl::p_dbg becoming a wrapper for backward compatibility (if needed)
# Not merged with cl::p_err/cl::p_war on purpose: those are never filtered,
# while cl::p_dbg is gated by DBG_LVL/DEBUG_LVL and takes two level args.
# print debug message in format "> DEBUG({lvl}): [msg].."
# env DEBUG_LVL supercedes [dbg_lvl] (first arg.) if DEBUG_LVL > dbg_lvl
# set dbg_lvl custom debug level or to 0 if DEBUG_LVL should be used exclusively
cl::p_dbg() {
  local with_timestamp=false
  # timestamp option set? (date is forked only once we know we print)
  if [[ "${1:-}" == -t || "${1:-}" == --timestamp ]]; then
    with_timestamp=true
    shift
  fi
  # sufficient arguments?
  if [[ -z "$3" ]]; then
    cat <<EOF
Usage: cl::p_dbg [-t|--timestamp] <0|DBG_LVL> SHOW_AT_LVL MSG..

Mandatory Arguments:
  DBG_LVL          The local log level up to which debug messages should be shown. Use 0 if no such
                   setting exists. Generally, if \$DEBUG_LVL is set, it supersedes the DBG_LVL argument.
        Supported Levels (both numbers and names are supported):
          - 0        -> No level, only allowed as argument (fallback to \$DEBUG_LVL) and as value for \$DEBUG_LVL itself (no output)
          - 1, INFO  -> Info level
          - 2, DEBUG -> Debug level
          - 3, TRACE -> Trace level

  SHOW_AT_LVL      The log level from which the debug message should be shown.

Examples:
  export DEBUG_LVL=2                                    # global debug level, used if higher than local
  local dbg_lvl=1                                       # local debug level, optionally used below
  cl::p_dbg -t \$dbg_lvl 1 "This is an info message"     # will be shown (\$DEBUG_LVL > \$dbg_lvl >= 1)
  cl::p_dbg -t \$dbg_lvl 2 "This is a debug message"     # will NOT be shown (\$DEBUG_LVL >= 2 > \$dbg_lvl)
  cl::p_dbg -t 0        2 "This is a debug message"     # will be shown (\$DEBUG_LVL >= 2)
  cl::p_dbg -t \$dbg_lvl 3 "This is a verbose message"   # will NOT be shown (3 > \$DEBUG_LVL > \$dbg_lvl)
EOF
    return 1
  fi
  # parse arguments - convert debug level names to numbers
  # plain digits (the common case) skip the converter's subshell
  local dbg_lvl="$1"
  if [[ "$dbg_lvl" == [0-3] ]]; then
    :
  elif ! dbg_lvl=$(cl::_convert_debug_level "$dbg_lvl"); then
    cl::p_err "Invalid DBG_LVL: $1 (valid values: 0, $(cl::_get_all_log_level_args))"
    return 1
  fi
  shift

  local show_at_lvl="$1"
  if [[ "$show_at_lvl" == [1-3] ]]; then
    :
  elif ! show_at_lvl=$(cl::_convert_debug_level "$show_at_lvl") \
      || [[ $show_at_lvl -eq 0 ]]; then
    cl::p_err "Invalid SHOW_AT_LVL: $1 (valid values: $(cl::_get_all_log_level_args))"
    return 1
  fi
  shift

  # compare against DEBUG_LVL if set
  dbg_lvl=$(( ${DEBUG_LVL:-$dbg_lvl} > dbg_lvl ? ${DEBUG_LVL:-$dbg_lvl} : dbg_lvl ))
  (( dbg_lvl < show_at_lvl )) \
    && return 0

  local timestamp=""
  if $with_timestamp && [[ -n "${CL_TIMESTAMP_FORMAT:-}" ]]; then
    timestamp="$(date +"${CL_TIMESTAMP_FORMAT}")"
  fi

  local show_at_lvl_name
  show_at_lvl_name=$(cl::_debug_level_name_for_term "$show_at_lvl") || show_at_lvl_name="$show_at_lvl"

  # print debug message
  printf "%s%s: %s\n" \
    "${timestamp:+${timestamp} }" "${show_at_lvl_name}" "$@"
}

# print 'yes' in green color
cl::p_yes() {
  # zsh: print -P "%F{green}yes%f"
  printf "%syes%s" "$(cl::fx green)" "$(cl::fx r)"
}

# print 'no' in red color
cl::p_no() {
  # zsh: print -P "%F{red}no%f"
  printf "%sno%s" "$(cl::fx red)" "$(cl::fx r)"
}

# print file name of given file with an added suffix (considering file ext.)
cl::p_file_with_suffix() {
  if [[ $# -ne 2 ]]; then
    cl::p_usg "$(cl::func_name) SUFFIX FILE"
    return 1
  fi
  local suffix="$1"
  shift
  if [[ "$1" = *"."* ]]; then
    printf "%s" "${1%.*}${suffix}.${1##*.}"
  else
    printf "%s" "$1${suffix}"
  fi
}

# internal: get print function based on optional argument
_cl::p_get_func() {
  case $1 in
    -WAR)
      printf "cl::p_war"
      return 0
      ;;
    -ERR)
      printf "cl::p_err"
      return 0
      ;;
    *)
      printf ":"
      return 1
      ;;
  esac
}
# }}} = PRINT FUNCTONS =======================================================

# {{{ = ARRAY ================================================================
# join array by delimiter (on zsh ${(j:/:)1} can be used instead)
# example: join_by / 1 '2 a' 3 4 -> 1/2 a/3/4
cl::join_by() {
  if [[ -z "${2:-}" ]]; then
    cl::p_usg "$(cl::func_name) DELIMITER ARRAY.."
    return 1
  fi

  local delimiter="$1"
  local first="$2"
  shift 2
  printf "%s%s" "$first" "${@/#/$delimiter}"
}

# join array by newlines
# example: join_by_n / 1 '2 a' 3 4 -> 1\n2 a\n3\n4\n
cl::join_by_n() {
  if [[ -z "${2:-}" ]]; then
    cl::p_usg "$(cl::func_name) ARRAY.."
    return 1
  fi

  IFS=$'\n' printf "%s\n" "$@"
}
# }}} = ARRAY ================================================================

# {{{ = PREDICATES ===========================================================
# predicate: is current shell zsh?
cl::is_zsh() {
  # this approach is linux specific (will not work on bsd, macos, etc.)
  #[[ "$(readlink /proc/$$/exe)" = *zsh ]]

  # the version variable is mutuable and it could also also be inherited from parent process
  # but this is unlikely and should not cause issues in practice
  [[ -n "${ZSH_VERSION:-}" ]]
}

# predicate: is current shell bash?
cl::is_bash() {
  # this approach is linux specific (will not work on bsd, macos, etc.)
  #[[ "$(readlink /proc/$$/exe)" = *bash ]]

  # the version variable is mutuable and it could also also be inherited from parent process
  # but this is unlikely and should not cause issues in practice
  [[ -n "${BASH_VERSION:-}" ]]
}

# predicate: is current user superuse?
cl::is_su() {
  (( UID == 0 && EUID == 0 ))
}

# predicate: is this a sudo envionment?
cl::is_sudo() {
  [[ -n "$SUDO_USER" ]]
}

# predicate: is
cl::is_sudo_cached() {
  sudo -n true 2> /dev/null
}

# predicate: is this a ssh session we are in?
cl::is_ssh() {
  [[ -n "$SSH_CLIENT" || -n "$SSH_TTY" ]]
}

# predicate: is this shell (indirectly) running inside an ssh session?
# Unlike cl::is_ssh this survives sudo/su, which strip the SSH_* variables:
# walk up the process tree and look for an sshd ancestor, or an ancestor that
# was started with SSH_CONNECTION in its environment (covers tmux, whose
# server is no longer a child of sshd). Ancestors owned by another user are
# unreadable, so `su otheruser` inside tmux can still miss (linux only).
cl::is_remote() {
  cl::is_ssh && return 0
  [[ -r "/proc/$$/stat" ]] || return 1
  local -i pid=$$
  local comm stat
  local -a environs=()
  while (( pid > 1 )); do
    # zsh reports a failed `< file` even with 2>/dev/null before it, so
    # group the read; parent pids can be hidden (hidepid, PRoot/Android)
    { read -r comm < "/proc/${pid}/comm"; } 2> /dev/null || break
    [[ "$comm" == sshd* ]] && return 0
    environs+=("/proc/${pid}/environ")
    # ppid is the 2nd field after "(comm)"; comm itself may contain spaces
    { read -r stat < "/proc/${pid}/stat"; } 2> /dev/null || break
    stat="${stat##*) }"
    stat="${stat#* }"
    pid="${stat%% *}"
  done
  # one grep for all ancestors, not one exec per level (~10ms each in PRoot)
  (( ${#environs[@]} > 0 )) || return 1
  grep -qaz '^SSH_CONNECTION=' "${environs[@]}" 2> /dev/null
}

# predicate: is this a login shell session we are in?
cl::is_login() {
  cl::is_zsh && [[ -o login ]] || shopt -q login_shell
}

# predicate: is CMD available?
# why not use which? https://stackoverflow.com/a/677212/7393995
cl::cmd_p() {
  local _print=:
  _cl::p_get_func "$1" >/dev/null && _print=$(_cl::p_get_func "$1") && shift

  if [[ -z "${1:-}" ]]; then
    cl::p_usg "$(cl::func_name) [-WAR|-ERR] CMD.."
    return 1
  fi

  for c in "$@"; do
    if ! command -v "${c}" >& /dev/null; then
      ${_print} "command not found: ${c}"
      return 1
    fi
    shift
  done
  return 0
}

# predicate: is given [number] an integer?
# number may NOT contain decimal separator "."
cl::is_int() {
  local _print=:
  _cl::p_get_func "$1" >/dev/null && _print=$(_cl::p_get_func "$1") && shift
  if [[ -z "${1:-}" ]]; then
     cl::cl::p_usg "$(cl::func_name) [-WAR|-ERR] NUMBER.."
     return 1
  fi

  for n in "$@"; do
    if [[ ! "$n" =~ ^\ *[+-]?[0-9]+\ *$ ]]; then
      ${_print} "not an integer: ${n}"
      return 1
    fi
    shift
  done
  return 0
}

# predicate: is given [number] a decimal number?
# number MUST contain decimal separator "." (optional, scale can be 0)
cl::is_decimal() {
  local _print=:
  _cl::p_get_func "$1" >/dev/null && _print=$(_cl::p_get_func "$1") && shift

  if [[ -z "${1:-}" ]]; then
    cl::p_usg "$(cl::func_name) [-WAR|-ERR] NUMBER.."
    return 1
  fi

  for n in "$@"; do
    if [[ ! "$n" =~ ^\ *[+-]?([0-9]*[.][0-9]+|[0-9]+[.][0-9]*)\ *$ ]]; then
      ${_print} "not a decimal number ${n}"
      return 1
    fi
    shift
  done
  return 0
}

# predicate: is given [number] positive?
# number MAY contain decimal separator "." (optional, can be integer)
cl::is_positive() {
  local _print=:
  _cl::p_get_func "$1" >/dev/null && _print=$(_cl::p_get_func "$1") && shift

  if [[ -z "${1:-}" ]]; then
    cl::p_usg "$(cl::func_name) [-WAR|-ERR] NUMBER.."
    return 1
  fi

  for n in "$@"; do
    if [[ "$n" =~ ^\ *- ]]; then
      ${_print} "not positive ${n}"
      return 1
    fi
    shift
  done
  return 0
}

# predicate: is given [value] a number? (either integer or decimal)
# number MAY contain decimal separator "." (optional, scale can be 0)
cl::is_number() { # may contain .
  local _print=:
  _cl::p_get_func "$1" >/dev/null && _print=$(_cl::p_get_func "$1") && shift

  if [[ -z "${1:-}" ]]; then
    cl::p_usg "$(cl::func_name) [-WAR|-ERR] NUMBER.."
    return 1
  fi

  for n in "$@"; do
    if [[ ! "$n" =~ ^\ *[+-]?([0-9]+|[0-9]*[.][0-9]+|[0-9]+[.][0-9]*)\ *$ ]]; then
      ${_print} "not a number: ${n}"
      return 1
    fi
    shift
  done
  return 0
}

# predicate: checks [file] against all given [predicates] using [[
cl::file_p() {
  local _print=:
  _cl::p_get_func "$1" >/dev/null && _print=$(_cl::p_get_func "$1") && shift

  if [[ -z "${1:-}" ]]; then
    cl::p_usg "$(cl::func_name) [-WAR|-ERR] PREDICATE.. FILE"
    return 1
  fi

  # get the last argument (file name) and remove it from the argument list
  local file="${*: -1}"
  set -- "${@:1:$(($# - 1))}"
  while [[ -n "$1" ]]; do
    case $1 in
      -b)
        [[ ! -b "${file}" ]] \
          && ${_print} "file not found or not ablock special: ${file}" \
          && return 1
        shift
        ;;
      -c)
        [[ ! -c "${file}" ]] \
          && ${_print} "file not found or not a character special: ${file}" \
          && return 1
        shift
        ;;
      -d)
        [[ ! -d "${file}" ]] \
          && ${_print} "file not found or not a directory: ${file}" \
          && return 1
        shift
        ;;
      -e)
        [[ ! -e "${file}" ]] \
          && ${_print} "file not found: ${file}" \
          && return 1
        shift
        ;;
      -f)
        [[ ! -f "${file}" ]] \
          && ${_print} "file not found or not a regular file: ${file}" \
          && return 1
        shift
        ;;
      -g)
        [[ ! -g "${file}" ]] \
          && ${_print} "file not found or set-group-ID bit is not (s)et: ${file}" \
          && return 1
        shift
        ;;
      -G)
        [[ ! -G "${file}" ]] \
          && ${_print} "file not found or not owned by the effective group ID [${GID}]: ${file}" \
          && return 1
        shift
        ;;
      -h|-L)
        [[ ! -h "${file}" ]] \
          && ${_print} "file not found or not a symbolic link: ${file}" \
          && return 1
        shift
        ;;
      -k)
        [[ ! -k "${file}" ]] \
          && ${_print} "file not found or s(t)icky bit not set: ${file}" \
          && return 1
        shift
        ;;
      -N)
        [[ ! -N "${file}" ]] \
          && ${_print} "file not found or not modified since it was last read: ${file}" \
          && return 1
        shift
        ;;
      -O)
        [[ ! -O "${file}" ]] \
          && ${_print} "file not found or not owned by the effective user ID [${UID}]: ${file}" \
          && return 1
        shift
        ;;
      -p)
        [[ ! -p "${file}" ]] \
          && ${_print} "file not found or not a named pipe: ${file}" \
          && return 1
        shift
        ;;
      -r)
        [[ ! -r "${file}" ]] \
          && ${_print} "file not found or no (r)ead permission granted: ${file}" \
          && return 1
        shift
        ;;
      -s)
        [[ ! -s "${file}" ]] \
          && ${_print} "file not found or size not greater than zero: ${file}" \
          && return 1
        shift
        ;;
      -S)
        [[ ! -S "${file}" ]] \
          && ${_print} "file not found or not a socket: ${file}" \
          && return 1
        shift
        ;;
      -t)
        [[ ! -t "${file}" ]] \
          && ${_print} "file descriptor not opened on a terminal: ${file}" \
          && return 1
        shift
        ;;
      -u)
        [[ ! -u "${file}" ]] \
          && ${_print} "file not found or set-user-ID bit is not (s)et: ${file}" \
          && return 1
        shift
        ;;
      -w)
        [[ ! -w "${file}" ]] \
          && ${_print} "file not found or no (w)rite permission granted: ${file}" \
          && return 1
        shift
        ;;
      -x)
        [[ ! -x "${file}" ]] \
          && ${_print} "file not found or no e(x)ecute permission granted: ${file}" \
          && return 1
        shift
        ;;
      *)
        cl::p_err "unknown predicate: $1"
        return 1
        ;;
    esac
  done
  return 0
}
# }}} = PREDICATES ===========================================================

# {{{ = COMMAND EXECUTION ====================================================
# execute command [cmd] with a [delay] (sleep syntax)
cl::cmd_delay() {
  if [[ -z "${2:-}" ]]; then
    cl::p_usg "$(cl::func_name) DELAY COMMAND.."
    return 1
  fi

  local delay="$1"; shift
  sleep "$delay"
  "$@"
}
# }}} = COMMAND EXECUTION ====================================================

# {{{ = QUERIES ==============================================================
# query (yes/no): ask any question (no: return 1)
cl::q_yesno() {
  if [[ -z "${1:-}" ]]; then
    cl::p_usg "$(cl::func_name) QUESTION"
    return 1
  fi

  local question="$*"
  local key=""
  printf "%s (y/n) " "$question"
  while [[ "$key" != "y" ]] && [[ "$key" != "n" ]]; do
    if [[ "$(readlink /proc/$$/exe)" = *zsh ]]; then
      read -r -s -k 1 key
    else
      read -r -s -n 1 key
    fi
  done
  printf "\n"
  if [[ "$key" = "y" ]]; then
    return 0
  fi
  return 1
}

# query (yes/no): overwrite given file? (no: return 1)
# return 0, without asking a thing, if [file] doesn't exist
cl::q_overwrite() {
  if [[ -z "$1" ]]; then
    cl::p_usg "$(cl::func_name) file"
    return 1
  fi

  local file="$1"
  if [[ -e "$file" ]]; then
    cl::p_war "file [$file] exists!"
    if cl::q_yesno "overwrite?"; then
      if ! rm -rf -- "$file"; then
        p_err "unable to delete the file!"
        return 1
      fi
      return 0
    fi
    return 1
  fi
  return 0
}
# }}} = QUERIES ==============================================================

# {{{ = PYTHON ===============================================================
# execute python3's print function with the given argument(s)
cl::py_print() {
  if [[ -z "${1:-}" ]]; then
    cat <<EOF
$(cl::p_usg "$(cl::func_name) [-i IMPORT] PRINT_ARG..")

Arguments:
  PRINT_ARG         Argument(s) to be passed to python print function. Can be multiple, will be separated by space.

Options:
  -i, --import IMPORT   import given module(s) before executing print. Can be multiple (e.g. -i math -i os.path)

Examples:
  cl::py_print "192,168,0,1,sep='.'"
  cl::py_print -i math "'SQRT({0}) = {1}'.format(1.3, math.sqrt(1.3))"
EOF
    return 1
  fi

  local -a py_imports=()
  while [[ "$1" =~ ^(-i|--import)$ ]]; do
    if [[ -z "$2" ]]; then
      cl::p_err "missing value for argument $1"
      return 1
    fi
    py_imports+=("$2")
    shift 2
  done

  # print arguments via python print
  python3 <<EOF
$(for lib in "${py_imports[@]}"; do echo "import $lib"; done)
print($*)
EOF
}
# }}} = PYTHON ===============================================================

return 0
