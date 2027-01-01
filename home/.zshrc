# -*- mode: sh; sh-shell: zsh; indent-tabs-mode: nil; tab-width: 2 -*-
# vim: ft=zsh:et:ts=2:sts=2:sw=2
# code: language=zsh insertSpaces=true tabSize=2
# shellcheck shell=bash disable=SC2148
#
# ~/.zshrc: interactive zsh configuration.
#
# interactive shell: .zshenv > .zshrc
# login shell: .zshenv > .zprofile > .zshrc > .zlogin (.zlogout on exit)
#
# https://manpages.ubuntu.com/manpages/bionic//man1/zsh.1.html
# 1. Commands are first read from /etc/zsh/zshenv; this cannot be overridden
# 2. Commands are then read from $ZDOTDIR/.zshenv.
# 3. If the shell is a login shell, commands are read from /etc/zsh/zprofile and then $ZDOTDIR/.zprofile.
# 4. Then, if the shell is interactive, commands are read from /etc/zsh/zshrc and then $ZDOTDIR/.zshrc.
# 5. Finally, if the shell is a login shell, /etc/zsh/zlogin and $ZDOTDIR/.zlogin are read.
#
# https://zsh.sourceforge.io/Intro/intro_3.html
# .zshrc is sourced in interactive shells.
# It should contain commands to set up aliases, functions, options, key bindings, etc.

# TODO:
# look into https://github.com/clvv/fasd

# PROFILING (DEBUG)
#zmodload zsh/zprof
#echo "zprof start: $(date)"

# {{{ = ZSH OPTIONS ==========================================================
# Set zsh options, see `man zshoptions` for details and `setopt` to list
# current options.

# INTERACTIVE_COMMENTS (-k) <K> <S>
#   Allow comments even in interactive shells.
# https://devdocs.io/zsh/options#index-file-clobbering_002c-allowing
#
# This is very useful (e.g. copy/paste script snippets with comments)
setopt interactivecomments

# {{{ - EXPANSION & GLOBBING -------------------------------------------------
# https://devdocs.io/zsh/options
# https://zsh.sourceforge.net/Doc/Release/Options.html#Expansion-and-Globbing

# EXTENDED_GLOB
#   Treat the ‘#’, ‘~’ and ‘^’ characters as part of patterns for filename
#   generation, etc. (An initial unquoted ‘~’ always produces named
#   directory expansion.)
# https://devdocs.io/zsh/options#index-BAREGLOBQUAL
# https://gist.github.com/roblogic/63f70f13665c689adca099c8d6d73641
#
# Allow the use of some regex/advanced matching features, for example:
# - `rm *-[0-9]##.png` deletes ".*\d+\.png"
# - `rm ^*.(tar|bz2|gz) /tmp/` deletes non-archive files (^ negates pattern)
# - `rm my-service.<12-234>.log` deletes log files with number in given range
#
# THIS IS MANDATORY FOR SOME OF THE FUNCTIONS/ALIASES USED/SOURCED BELOW!
setopt extendedglob

# CORRECT_ALL (-O)
#   Try to correct the spelling of all arguments in a line.
#   The shell variable CORRECT_IGNORE_FILE may be set to a pattern to match
#   file names that will never be offered as corrections.
# https://devdocs.io/zsh/options#index-CLOBBER
#
#setopt correctall

# AUTO_CD (-J)
#   If a command is issued that can't be executed as a normal command, and the
#   command is the name of a directory, perform the cd command to that
#   directory. This option is only applicable if the option SHIN_STDIN (-s) is
#   set, i.e. if commands are being read from standard input. The option is
#   designed for interactive use; it is recommended that cd be used explicitly
#   in scripts to avoid ambiguity.
# https://devdocs.io/zsh/options#index-AUTO_005fCD
#
# Examples: `~` does `cd ~` and `/var/log` does `cd /var/log`
#setopt autocd

# NULL_GLOB (-G)
#   If a pattern for filename generation has no matches, delete the pattern
#   from the argument list instead of reporting an error. Overrides NOMATCH.
# https://devdocs.io/zsh/options#index-CASE_005fMATCH

# Remove non-matching globs from command instead of failing
#setopt -o nullglob

# CSH_NULL_GLOB (-C)
#   If a pattern for filename generation has no matches, delete the pattern
#   from the argument list; do not report an error unless all the patterns in
#   a command have no matches. Overrides NOMATCH.
# https://devdocs.io/zsh/options#index-BARE_005fGLOB_005fQUAL
#
# Similar to `nullglob`, but still fail if not at least one pattern matches
#setopt -o cshnullglob

# GLOB_DOTS (-4)
#   Do not require a leading `.` in a filename to be matched explicitly.
# DOT_GLOB
#   GLOB_DOTS (bash compatibility)
#
# Include hidden (dot) files in glob selections.
# WARNING: THIS CAN BE DANGEROUS, E.G. `rm ^.*` WILL DELETE ALL FILES, and
# not only non-dot files (which is the case without this option set).
#setopt globdots
# }}} = ZSH OPTIONS ==========================================================

# {{{ = ENVIRONMENT (INTERACTIVE SHELL) ======================================
# {{{ - COMMON ENV VARIABLE --------------------------------------------------
# Common environment variables (e.g. PATH) are exported by ~/.common_env (sourced from .zshenv)
# Local overrides, if needed:

# globally raise (but never lower) the default debug level of cl::p_dbg -t
#export DEBUG_LVL=3
# }}} - COMMON ENV VARIABLE --------------------------------------------------

# {{{ - COMMON OPTIONS & COMMONS ---------------------------------------------
if [[ -f ~/lib/commons.sh ]]; then
  # shellcheck source=/dev/null
  source ~/lib/commons.sh
else
  echo "Warning: ~/lib/commons.sh not found, some potentially crucial environment settings or functionality may be missing!" >&2
fi
# }}} - COMMON OPTIONS & COMMONS ---------------------------------------------

# {{{ - COMMON RC ------------------------------------------------------------
if [[ -f ~/.common_rc ]]; then
  # shellcheck source=/dev/null
  source ~/.common_rc
else
  echo "Warning: ~/.common_rc not found, sourcing helpers unavailable!" >&2
fi
# }}} - COMMON RC ------------------------------------------------------------

# {{{ - SECURITY & PRIVACY RELATED -------------------------------------------
# private session
#export HISTFILE="" # don't create shell history file
#export SAVEHIST=0 # set shell history file limit to zero
# shared session
export HISTSIZE=10000 # set in-memory history limit
export SAVEHIST=10000 # set history file limit
export HISTFILE="${ZDOTDIR:-$HOME}/.zhistory" # set history file (default: ~/.zsh_history)

setopt INC_APPEND_HISTORY # write immediately (default: on exit only)
#setopt HIST_IGNORE_DUPS # don't add duplicates
setopt HIST_IGNORE_ALL_DUPS # delete old entry in favor of new one if duplicate
setopt SHARE_HISTORY # share history between sesions
setopt EXTENDED_HISTORY # store in ":start:elapsed;command" format
# some plugins enable EXTENDED_HISTORY, enable to be indepent of plugin setup
setopt HIST_IGNORE_SPACE # don't record lines stating with a space (privacy)
#setopt HIST_REDUCE_BLANKS # remove unnecessary spaces
#setopt HIST_VERIFY # don't execute immediately after history expansion
#setopt HIST_NO_STORE # don't store history / fc commands
#setopt HIST_NO_FUNCTIONS # don't store function definitions
# }}} - SECURITY & PRIVACY RELATED -------------------------------------------

# {{{ -- SYSTEM/ENV STATE ----------------------------------------------------
if ${IS_PC:-true}; then
  if ${IS_PC_NATIVE:-true}; then
    cl::p_dbg -t 0 1 "Native PC (x68 architecture) detected."
  else
    cl::p_msg "Non-native PC (x68 architecture) detected."
  fi
else
  cl::p_msg "Non-PC architecture detected ($ARCH != x68)."
  if ${IS_ANDROID:-false}; then
    if ${IS_TERMUX:-false}; then
      cl::p_msg "Android (TERMUX) environment detected."
    elif ${IS_PROOT:-false}; then
      cl::p_msg "Android (PRoot distro rootfs) environment detected."
    else
      cl::p_msg "Android environment detected."
    fi
  fi
fi

if ${IS_WSL:-false}; then
  if ! ${IS_WSL2:-false}; then
    cl::p_msg "WSL1 environment detected."
  else
    cl::p_msg "WSL2 environment detected."
  fi
fi

if ${IS_DOCKER:-false}; then
  cl::p_msg "Docker environment detected."
fi
# }}} - SYSTEM/ENV STATE -----------------------------------------------------
# {{{ - MISC -----------------------------------------------------------------
#UAGENT="Mozilla/5.0 (X11; U; FreeBSD i386; en-US; rv:1.4b) Gecko/20030517"
#UAGENT+=" Mozilla Firebird/0.6"
UAGENT="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko)"
UAGENT+=" Chrome/79.0.3945.88 Safari/537.36"
export UAGENT
# }}} - MISC -----------------------------------------------------------------
# }}} = ENVIRONMENT (INTERACTIVE SHELL) ======================================

# {{{ = CORE FUNCTIONS, SOURCING, ALIASES ====================================
# source_ifex and source_ifex_custom are defined in ~/.common_rc (sourced above)

# auto-rehash hook — must be sourced before alias files so they can register entries
source_ifex $HOME/.zsh.d/auto-rehash.zsh

# include common and zsh specific aliases
source_ifex $HOME/.aliases
source_ifex $HOME/.zsh.d/aliases.zsh

# shell-agnostic functions (bash + zsh)
source_ifex $HOME/lib/functions.sh

# hash some common directories for easy access existing (if they exist)
# TODO consider moving this to commons.sh and use in host specific files as well
__hash_mountpoints() {
  # define directories to hash
  # suffixes "_*" are ignored for hash names. they can be used define more than one path per hash (first one found is used)
  local -Ar _hashdirs=(
    # common repos
    [do]="$HOME/dotfiles"
    [dot]="$HOME/dotfiles"
    [no]="$HOME/notes"
    [not]="$HOME/notes"

    # common mount points
    [b]="/backup"  # more than one may exist, but first one found is used, add seperately if needed
    [b_mnt]="/mnt/backup"
    [b_media]="/media/backup"

    # saito server: local mount points
    [d_saito]="/media/data" # L: on windows
    #[l_saito]="/media/data"
    [h_saito]="/media/data/home/cbaoth" # ~/home/
    [s_saito]="/media/stash"

    # saito clients: common client side mount points for saito network shares
    [d]="/srv/saito/data"
    #[l]="/srv/saito/data"  # L: on windows
    [h]="/srv/saito/data/home/cbaoth"  # ~/home/, Z: on windows
    [s]="/srv/saito/stash"
    [b_saito]="/srv/saito/backup"
    [l_gvfs]="/run/user/1000/gvfs/smb-share:server=saito,share=data"
    [s_gvfs]="/run/user/1000/gvfs/smb-share:server=saito,share=stash"

    # hosts with windows partitions (dual boot or wsl), c-f should be sufficient for the most common setups
    [wc]="/mnt/c" # C: on windows
    [wd]="/mnt/d" # D: on windows
    [we]="/mnt/e" # E: on windows
    [wf]="/mnt/f" # F: on windows

    # motoko: specific mount points on motoko (windows dual boot)
    [wc_gvfs]="/media/$USERNAME/Windows" # C: on windows
    [wd_gvfs]="/media/$USERNAME/Games" # D: on windows
    [we_gvfs]="/media/$USERNAME/Data" # E: on windows
    [wf_gvfs]="/media/$USERNAME/Temp" # F: on windows
  )
  local key dir
  for key in ${(k)_hashdirs}; do
    dir=${_hashdirs[${key}]}
    [[ -d "$dir" ]] || continue
    key=${key%%_*}  # remove suffix
    # duplicate alternative directories (or otherwise already existing) on this host?
    local existing_hash=$(hash -d 2>/dev/null | grep -E "^${key}=.*")
    if [[ -n "$existing_hash" ]]; then
      cl::p_war "hash -d ${key}=${dir} skipped, conflict with existing hash: ${existing_hash}"
      continue
    fi
    cl::p_dbg -t 0 1 "hash -d ${key}=${dir}"
    # https://zsh.sourceforge.io/Doc/Release/Shell-Builtin-Commands.html
    ## run as background job to speed up shell startup e.g. in case a mount point is not (immediately) available
    ## disable notify and monitor temporarily to avoid messages when spawning background jobs (`hash ... &`)
    ##setopt local_options no_notify no_monitor
    hash -d "${key}=${dir}"
  done
}
__hash_mountpoints
unfunction __hash_mountpoints  # cleanup, not needed anymore

is_me() { [[ $USER:l =~ ^(cbaoth|(a\.)?weyer)$ ]]; }
# }}} = CORE FUNCTIONS, SOURCING, ALIASES ====================================

# {{{ = ZINIT PREPARE ========================================================
# Plugin manager: zinit (https://github.com/zdharma-continuum/zinit).
# zinit self-installs on first run and self-manages; there is deliberately no
# install/update logic on shell startup (updates are explicit, see `zplugup`).

# disable oh-my-zsh auto update (OMZ plugins are loaded as zinit OMZP:: snippets)
export DISABLE_AUTO_UPDATE=true

# custom plugin modes (full: load all, mini: load less, skip: load none)
_PLUGIN_MODE_DEFAULT="full"
# optionally deviate per environment
_PLUGIN_MODE_WSL="full"       # load all plugins in WSL
_PLUGIN_MODE_DOCKER="mini"    # load fewer plugins inside Docker containers
# Android was "skip" (zplug + powerlevel10k era). Profiled 2026-11 on a Tab S9+
# under DroidDeck/PRoot: full vs skip is within noise (~1.15s either way, after
# removing per-call forks in commons.sh); exec costs ~10ms there, so keep the
# startup path fork-free rather than dropping plugins.
_PLUGIN_MODE_ANDROID="full"   # Android distro rootfs (PRoot: DroidDeck, ...)
_PLUGIN_MODE_TERMUX="full"    # Termux (not profiled yet, flip if slow)

if [[ -z "${PLUGIN_MODE:-}" ]]; then
  PLUGIN_MODE=$_PLUGIN_MODE_DEFAULT
  ${IS_ANDROID:-false} && PLUGIN_MODE=${_PLUGIN_MODE_ANDROID:-$_PLUGIN_MODE_DEFAULT}
  ${IS_TERMUX:-false}  && PLUGIN_MODE=${_PLUGIN_MODE_TERMUX:-$_PLUGIN_MODE_DEFAULT}
  ${IS_WSL:-false}     && PLUGIN_MODE=${_PLUGIN_MODE_WSL:-$_PLUGIN_MODE_DEFAULT}
  ${IS_DOCKER:-false}  && PLUGIN_MODE=${_PLUGIN_MODE_DOCKER:-$_PLUGIN_MODE_DEFAULT}
fi
[[ $PLUGIN_MODE != $_PLUGIN_MODE_DEFAULT ]] \
  && cl::p_dbg -t 0 1 "Using non-default plugin mode '$PLUGIN_MODE' (default: $_PLUGIN_MODE_DEFAULT)."

MODE_IS_SKIP=$([[ $PLUGIN_MODE = 'skip' ]] && print true || print false)
MODE_IS_MINI=$([[ $PLUGIN_MODE = 'mini' ]] && print true || print false)
MODE_IS_FULL=$([[ $PLUGIN_MODE = 'full' ]] && print true || print false)

# Turbo (async) loading: the prompt appears instantly and plugins finish loading
# in the background — a big win on slow machines. An explicit ZINIT_TURBO in the
# environment always wins; otherwise default to turbo only for interactive shells.
# Set ZINIT_TURBO=false to force synchronous loading, e.g. `ZINIT_TURBO=false
# zsh -ic true` during a Docker build installs every plugin at build time
# (replaces the old .zplug-force-install dummy file).
if [[ -z "${ZINIT_TURBO:-}" ]]; then
  if [[ -o interactive ]]; then
    ZINIT_TURBO=true
  else
    ZINIT_TURBO=false
  fi
fi

IS_ZINIT=false
if ! $MODE_IS_SKIP; then
  declare ZINIT_HOME="${XDG_DATA_HOME:-$HOME/.local/share}/zinit/zinit.git"
  if [[ ! -f "$ZINIT_HOME/zinit.zsh" ]]; then
    cl::p_msg "Installing zinit (one-time) ..."
    command mkdir -p "$(dirname "$ZINIT_HOME")"
    command git clone --depth=1 https://github.com/zdharma-continuum/zinit "$ZINIT_HOME" \
      && cl::p_msg "zinit installed."
  fi
  if [[ -f "$ZINIT_HOME/zinit.zsh" ]]; then
    source "$ZINIT_HOME/zinit.zsh"
    IS_ZINIT=true
  else
    cl::p_err "zinit not found and install failed, plugins unavailable!"
  fi
else
  cl::p_dbg -t 0 1 "zinit init skipped as per \$PLUGIN_MODE=$PLUGIN_MODE."
fi

# Apply the turbo ice (wait lucid) to the next plugin, but only when turbo is
# enabled. Extra ice modifiers may be passed through in either case.
#   zt [extra-ice ...]; zinit light|snippet <target>
zt() {
  if $ZINIT_TURBO; then
    zinit ice wait lucid "$@"
  elif (( $# > 0 )); then
    zinit ice "$@"
  fi
}
# }}} = ZINIT PREPARE ========================================================

# {{{ = PROMPT ===============================================================
# load colors, alternative: tput https://stackoverflow.com/a/20983251/7393995
autoload colors && colors

# {{{ - BASIC ----------------------------------------------------------------
# prompt themes from /usr/share/zsh/functions/Prompts/ (the fallback prompt is
# activated in the STARSHIP section below, only if starship is unavailable)
autoload -U promptinit
promptinit

export ZSH_COMPDUMP="${XDG_CACHE_HOME:-$HOME/.cache}/zsh/.zcompdump"

# register custom completions before compinit
# In-repo tool completions (system-setup, check_script, …) ship here and are
# deployed to every host by dotfiles-link.
fpath=("$HOME/.zsh.d/completions" "${fpath[@]}")

# Completions bundled with locally cloned projects. Each dir is added only when
# it exists, so hosts without the clone are unaffected (no error, no slowdown).
# Add a new project by appending its completions dir to this list.
_cb_project_completions=(
  "$HOME/git/cb-voice-lab/completions"
)
for _d in "${_cb_project_completions[@]}"; do
  [[ -d "$_d" ]] && fpath=("$_d" "${fpath[@]}")
done
unset _d _cb_project_completions

# enable new style completion system
autoload -Uz compinit && compinit
# check cache only once per day (can be slow when done more frequently)
# https://gist.github.com/ctechols/ca1035271ad134841284
#if [[ -n ~/.zcompdump(#qN.mh+24) ]]; then
#  compinit
#  #touch .zcompdump
#else
#  compinit -C
#fi

# enable zargs built-in
autoload -Uz zargs
# }}} - BASIC ----------------------------------------------------------------

# {{{ - STARSHIP -------------------------------------------------------------
# https://starship.rs — config: ~/.config/starship.toml (home/.config/)
# Installed per user by zinit from the GitHub release binary: no sudo, same
# version on every host, updated with the other plugins via `zplugup`.
# `starship init zsh` is rendered to a file at install/update time and sourced
# from there, so startup doesn't fork starship just to print its init code.
# Termux is the exception: its own package, updated with 'pkg upgrade'.
# The prompt must load immediately (never turbo), else it isn't the prompt.
#
# Skipped on the stock kernel console (TERM=linux): its bitmap font has no
# powerline/Nerd glyphs and only 16 colors, so the host's `prompt fade`
# fallback below is used instead. Also inside tmux when the attached client is
# such a console (decided once, at shell start), or on request: CB_PLAIN_TERM=1.
# kmscon consoles set TERM=xterm-256color and keep starship (41-console.sh).
IS_STARSHIP=false
_cb_plain_term=false
if [[ "${CB_PLAIN_TERM:-}" == 1 || "${TERM}" == linux ]] \
   || [[ -n "${TMUX:-}" && "$(tmux display-message -p '#{client_termname}' 2>/dev/null)" == linux ]]; then
  _cb_plain_term=true
fi

# Remote/root markers for starship.toml (read by starship on every prompt).
# Remote = ssh session, also through sudo/su/tmux (cl::is_remote), or a known
# server as a safety net for the cases the detection can miss.
_cb_prompt_remote_hosts=(saito 11001001.org)
if { (( ${+functions[cl::is_remote]} )) && cl::is_remote; } || (( ${_cb_prompt_remote_hosts[(Ie)$HOST]} )); then
  export CB_PROMPT_REMOTE="${(U)HOST%%.*}"
else
  unset CB_PROMPT_REMOTE
fi
unset _cb_prompt_remote_hosts
(( EUID == 0 )) && export CB_PROMPT_ROOT=1 || unset CB_PROMPT_ROOT
# Container marker: the hostname, which devcontainer.json sets to a short
# project name (runArgs --hostname); docker's default is the container id.
if ${IS_DOCKER:-false}; then
  export CB_PROMPT_CONTAINER="${HOST%%.*}"
else
  unset CB_PROMPT_CONTAINER
fi
# Username shown for any user that is not mine: cbaoth everywhere, except the
# work WSL box, whose login differs. So `vscode` in a devcontainer shows.
if [[ "${USERNAME}" != cbaoth ]] && ! ${IS_WSL:-false}; then
  export CB_PROMPT_USER=1
else
  unset CB_PROMPT_USER
fi

# Remote/container/root variants: a generated copy of starship.toml per
# variant, rebuilt when the source (or this file) is newer. Remote and
# container swap the palette (container wins when both apply); root drops
# $character, since the root block on the input line already ends in a tip.
# A STARSHIP_CONFIG set by someone else (starship-preset-test) wins.
if ! $_cb_plain_term; then
  _cb_starship_dir="${XDG_CACHE_HOME:-$HOME/.cache}/starship"
  if [[ -z "${STARSHIP_CONFIG:-}" || "${STARSHIP_CONFIG:h}" == "${_cb_starship_dir}" ]]; then
    _cb_variant=() _cb_sed=()
    if [[ -n "${CB_PROMPT_REMOTE:-}" ]]; then
      _cb_variant+=(remote)
      _cb_sed+=(-e 's/^palette = "[^"]*"$/palette = "remote"/')
    fi
    if [[ -n "${CB_PROMPT_CONTAINER:-}" ]]; then
      _cb_variant+=(container)
      _cb_sed+=(-e 's/^palette = "[^"]*"$/palette = "container"/')
    fi
    if [[ -n "${CB_PROMPT_ROOT:-}" ]]; then
      _cb_variant+=(root)
      _cb_sed+=(-e 's/^\$character"""$/"""/')
    fi
    # The Termux build of starship has no battery module and warns about its
    # config.
    if ${IS_TERMUX:-false}; then
      _cb_variant+=(termux)
      _cb_sed+=(-e '/^\$battery\\$/d' -e '/^\[battery\]$/,/^\[time\]$/{/^\[time\]$/!d;}')
    fi
    if (( ${#_cb_variant} )) && [[ -f ~/.config/starship.toml ]]; then
      _cb_cfg="${_cb_starship_dir}/${(j:-:)_cb_variant}.toml"
      if [[ ! "${_cb_cfg}" -nt ~/.config/starship.toml || ! "${_cb_cfg}" -nt ~/.zshrc ]]; then
        mkdir -p "${_cb_starship_dir}"
        sed "${_cb_sed[@]}" ~/.config/starship.toml > "${_cb_cfg}"
      fi
      export STARSHIP_CONFIG="${_cb_cfg}"
    else
      unset STARSHIP_CONFIG
    fi
  fi
  unset _cb_starship_dir _cb_variant _cb_sed _cb_cfg
fi

# Load starship only now: 'starship init' renders PROMPT2 right away and needs
# the final STARSHIP_CONFIG (on Termux the default one warns about 'battery').
if ! $_cb_plain_term; then
  if ${IS_TERMUX:-false}; then
    # The GitHub release binary does not run on Android ("unexpected e_type"):
    # use the Termux package (setup/packages/termux.list).
    (( ${+commands[starship]} )) && source <(starship init zsh)
  elif $IS_ZINIT; then
    zinit ice as"command" from"gh-r" \
      atclone"./starship init zsh > init.zsh; ./starship completions zsh > _starship" \
      atpull"%atclone" src"init.zsh"
    zinit light starship/starship
  fi
  (( ${+functions[prompt_starship_precmd]} )) && IS_STARSHIP=true
fi

# fallback: basic prompt theme from /usr/share/zsh/functions/Prompts/
# (hosts may pick another color in ~/.zsh.d/zshrc-<host>.zsh)
$IS_STARSHIP || prompt fade 0
unset _cb_plain_term
# }}} - STARSHIP -------------------------------------------------------------
# }}} = PROMPT ===============================================================

# {{{ = ZINIT PLUGINS ========================================================
# TODO consider https://github.com/zsh-users/zsh-completions
#
# Loading strategy:
# - starship (above) and the widget plugin below (autosuggestions)
#   load immediately, so their keybindings further down are always available.
# - everything else is turbo-loaded (async) via `zt` when $ZINIT_TURBO is set.
# - fast-syntax-highlighting is declared last so it highlights everything.
if $IS_ZINIT; then

# https://github.com/zsh-users/zsh-autosuggestions
# loaded immediately so its `^ ` accept binding (keybindings section) works
ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=25
# Bind widgets once (first prompt), not on every precmd. Otherwise the
# turbo-loaded fast-syntax-highlighting wraps them after the first bind, the
# next precmd wraps them again, and partial accept (ctrl-right, alt-f) runs
# nested: `cd .ca` + `che/x` became `cd .cache/xche/x` (2026-10).
ZSH_AUTOSUGGEST_MANUAL_REBIND=1
zinit light zsh-users/zsh-autosuggestions

# {{{ - OH MY ZSH ------------------------------------------------------------
# oh-my-zsh plugins as individual zinit snippets (no full OMZ framework).
# https://github.com/ohmyzsh/ohmyzsh/wiki/Plugins
# A snippet fetches ONE file: OMZ plugins that ship helper files, or call OMZ
# lib/ functions (open_command, omz_urlencode, git_current_branch), break
# silently. Check before adding one (removed that way: catimg, tmux,
# web-search; wd is loaded from upstream below for the same reason).
zt; zinit snippet OMZP::command-not-found
zt; zinit snippet OMZP::dirhistory     # alt-left/right/up/down: dir history
# httpie: OMZ ships only a completion file (_httpie), no *.plugin.zsh
zt as"completion"; zinit snippet OMZP::httpie/_httpie   # completion for https://httpie.io/ (apt/snap: httpie)
zt; zinit snippet OMZP::sudo           # add sudo via 2xESC
# ON TRIAL: added to try out, never used (2026-09 shell history audit).
# Re-enable one if you miss it, then decide soon: keep and use, or delete.
# See docs/TODO.md "Audit the OMZ plugin list".
#zt; zinit snippet OMZP::encode64       # encode64/decode64
#zt; zinit snippet OMZP::jsontools      # pp_json, is_json, url*_json
#zt; zinit snippet OMZP::systemd        # systemd sc-* aliases
#zt; zinit snippet OMZP::urltools       # urlencode/-decode
#zt; zinit snippet OMZP::vscode         # vs* aliases
# wd (warp directory): loaded from upstream, not OMZP::wd — the OMZ plugin is
# multi-file (wd.plugin.zsh sources wd.sh) and a single-file snippet breaks it.
zt; zinit light mfaerevaag/wd

# ssh-agent: https://github.com/ohmyzsh/ohmyzsh/tree/master/plugins/ssh-agent
# do not load if
# 1. we are in an ssh session, use `ssh -A` agent forwarding if needed
# 2. we are in wsl/termux, use other means if needed
# 3. SSH_AUTH_SOCK is already set (e.g. KeePassXC, Gnome Keyring, Pageant etc.)
#    Note that SSH_AUTH_SOCK may also be set in .common_env
# zstyles must be set before the snippet loads (see keybindings/completion below)
# WSL only: keep ~/.ssh/agent.sock pointing at the current agent socket, for processes without
# SSH_AUTH_SOCK (VS Code git); used by the Match exec in the WSL-local ~/.ssh/config.
if ${IS_WSL:-false}; then
  _cb_link_agent_sock() {
    local sock="${SSH_AUTH_SOCK:-}" link="${HOME}/.ssh/agent.sock"
    [[ -S "${sock}" && "${sock}" != "${link}" ]] || return 0
    [[ ! -e "${link}" || -L "${link}" ]] || return 0
    [[ "${link:A}" == "${sock:A}" ]] || ln -sfn "${sock}" "${link}"
  }
fi

if $MODE_IS_FULL && ! cl::is_ssh && [[ -z "${SSH_AUTH_SOCK:-}" ]]; then
  zstyle :omz:plugins:ssh-agent agent-forwarding on
  #zstyle :omz:plugins:ssh-agent identities id_rsa ...
  #zstyle :omz:plugins:ssh-agent lifetime 4h
  # turbo loads the plugin after the first prompt, so link once SSH_AUTH_SOCK is set
  zt atload'(( ${+functions[_cb_link_agent_sock]} )) && _cb_link_agent_sock'
  zinit snippet OMZP::ssh-agent    # auto run ssh-agent
fi
# SSH_AUTH_SOCK inherited from a parent shell (no plugin load needed)
(( ${+functions[_cb_link_agent_sock]} )) && _cb_link_agent_sock

if ${HAS_CONDA:-false}; then
  zt; zinit light esc/conda-zsh-completion
fi

# }}} - OH MY ZSH ------------------------------------------------------------

# {{{ - OTHER PLUGINS --------------------------------------------------------
# Reminds you of aliases you defined but forgot: https://github.com/djui/alias-tips
zt; zinit light djui/alias-tips

# Inline expansion of aliases/globs/history on space/enter:
# https://github.com/MenkeTechnologies/zsh-expand
# NOTE: takes over the SPACE key widget — it replaces the old `magic-space` bind
# (removed in the keybindings section).
# DISABLED 2026-07: auto-expanding `ll` into its full command (e.g. the long
# `LC_COLLATE=C ls ...`) made every copy/paste and edit tedious. Prefer the
# on-demand expander instead: `Ctrl-X a` (_expand_alias) expands only when you
# want the full command for docs/sharing. Re-enable by uncommenting.
#zt nocompile; zinit load MenkeTechnologies/zsh-expand
# }}} - OTHER PLUGINS --------------------------------------------------------

# syntax highlighting: declared LAST so it highlights everything loaded before.
# https://github.com/zdharma-continuum/fast-syntax-highlighting
# (lighter alternative to zsh-users/zsh-syntax-highlighting)
# Known upstream bug: balanced command substitutions can mangle editing state
# (duplicated input / broken highlighting), including backtick form. If a
# recalled or pasted command starts duplicating keystrokes and then turns plain
# white, test with `PLUGIN_MODE=skip zsh -i` or comment this plugin first.
#
# atinit runs once all earlier plugins are loaded (this is the last one), in both
# turbo and sync modes: rebuild the completion cache so plugin-provided
# completions (e.g. wd, http/https) register, then replay captured compdefs.
zt atinit'zicompinit; zicdreplay'
zinit light zdharma-continuum/fast-syntax-highlighting

fi  # $IS_ZINIT
# }}} = ZINIT PLUGINS ========================================================

# {{{ ZSH SETTINGS ===========================================================
# load zmv extension (http://zshwiki.org/home/builtin/functions/zmv)
autoload zmv
#zmodload zsh/mathfunc

# {{{ - COMPLETION -----------------------------------------------------------
# menu
zstyle ':completion:*' menu select=1

# cache completion (to improve performance e.g. with apt/dpkg package lists)
zstyle ':completion:*' use-cache on
zstyle ':completion:*' cache-path ~/.zsh/cache/$HOST

# colorize completion menus
zstyle ':completion:*' list-colors ${(s.:.)LS_COLORS}
zstyle ':completion:*:*:kill:*:processes' list-colors '=(#b) #([0-9]#)*=0=01;31'

# prevent cvs files/derictories from being completed
#zstyle ':completion:*:(all-|)files' ignored-patterns '(|*/)CVS'
#zstyle ':completion:*:cd:*' ignored-patterns '(*/)#CVS'

# fuzzy matching for completion
# http://zsh.sourceforge.net/Doc/Release/Completion-System.html
# http://zsh.sourceforge.net/Guide/zshguide06.html
zstyle ':completion:*' completer _complete _match _approximate
# _expand: use only with tab -> complete-word, not with expand-or-complete (default)
#zstyle ':completion:*' completer _expand _complete _match _approximate _ignored

# _match context: dont insert * at the end (when pressing tab)
#zstyle ':completion:*:match:*' original only

# _expand context: suggest original string too
#zstyle ':completion:*:expand:*' tag-order all-expansions

# _approximate context: allow X errors when using the approximate completer
#zstyle ':completion:*:approximate:*' max-errors 2 numeric
# increase number of errors allowed (fuzzy matching) depending on lenght
zstyle -e ':completion:*:approximate:*' \
        max-errors 'reply=($((($#PREFIX+$#SUFFIX)/3))numeric)'

# ignore completion for non existing commands
#zstyle ':completion:*:functions' ignored-patterns '_*'

# helper functions
#xdvi() { command xdvi ${*:-*.dvi(om[1])} }
#zstyle ':completion:*:*:xdvi:*' menu yes select
#zstyle ':completion:*:*:xdvi:*' file-sort time

# kill: complete process ids with menu selection
zstyle ':completion:*:*:kill:*' menu yes select
zstyle ':completion:*:kill:*'   force-list always

# kill: specific menu
zstyle ':completion:*:processes' command 'ps -U $(whoami) | sed "/ps/d"'
#zstyle ':completion:*:processes' command 'ps ax -o pid,user,psr,pcpu,nlwp,pmem,comm --sort user,comm | sed "/ps/d"'
zstyle ':completion:*:processes' insert-ids menu yes select

# remove trailing slash in directory arguments
zstyle ':completion:*' squeeze-slashes true

# prevent selection of parent directory
# e.g. 'cd ../<TAB>' will not suggest pwd
zstyle ':completion:*:cd:*' ignore-parents parent pwd

# match uppercase from lowercase
#zstyle ':completion:*' matcher-list 'm:{a-z}={A-Z}'
# case insesitivity, partial matchin, substitution
zstyle ':completion:*' matcher-list 'm:{A-Z}={a-z}' 'm:{a-z}={A-Z}' \
       'r:|[._-]=** r:|=**' 'l:|=* r:|=*'
# offer indexes before parameters in subscripts
#zstyle ':completion:*:*:-subscript-:*' tag-order indexes parameters

# change completion description and warning text
zstyle ':completion:*' verbose yes
zstyle ':completion:*:descriptions' format '%U%B%d%b%u'
zstyle ':completion:*:messages' format '%d'
zstyle ':completion:*:warnings' format '%Bno matches for: %d%b'
zstyle ':completion:*:corrections' format '%B%d (errors: %e)%b'
zstyle ':completion:*' group-name ''

# complete only specific hosts (big host file)
#zstyle '*' hosts $HOST motoko.intra puppet.intra bateau.intra togusa.intra 11001001.org

# ssh-agent (OMZP::ssh-agent): its zstyles (agent-forwarding, identities,
# lifetime) must be set BEFORE the snippet loads — they now live in the ZINIT
# PLUGINS section, next to the `zinit snippet OMZP::ssh-agent` line.

# TODO compctl is a legacy feature which may be brittle with OMZ, review and useg compdef instead if needed
# file type command detecton
#compctl -g '*.ebuild' ebuild
#compctl -g '*.tex' + -g '*(-/)' latex
#compctl -g '*.dvi' + -g '*(-/)' dvipdf dvipdfm
#compctl -g '*.java' + -g '*(-/)' javac
#compctl -g '*.tar.bz2 *.tar.gz *.bz2 *.gz *.jar *.rar *.tar *.tbz2 *.tgz *.zip *.Z' \
#        + -g '*(-/)' extract
#compctl -g '*.mp3 *.ogg *.opus *.mod *.wav *.avi *.mpg *.mpeg *.wmv *.mkv *.webm *.mp4' \
#        + -g '*(-/)' mpv
#compctl -g '*.py' python
#compctl -g '*(-/D)' cd
#compctl -g '*(-/)' mkdir

## user name auto completion
#function _userlist {
#  [[ -r /etc/passwd ]] && reply=($(cat /etc/passwd | cut -d : -f 1))
#}
#compctl -K _userlist ps -fU
#compctl -K _userlist finger

# if set, aliases are treated as their own completion context, default: expand aliases before completion
# with this option: `alias ll=ls -all` -> `ll -<TAB>` completes `ll` options (if any, none per default)
# default behavior: `alias ll=ls -all` -> `ll -<TAB>` completes `ls -all` options)
# there should usually not be a need to set this. if aliases don't behave as expected, consider using a function with specific compcfg instead, e.g.
#   mpv() { flatpak run io.mpv.Mpv "$@" }
#   vlc() { flatpak org.videolan.VLC "$@" }
#   compdef _files mpv vlc
#setopt completealiases
# }}} - COMPLETION -----------------------------------------------------------
# {{{ - MISC -----------------------------------------------------------------
# cd ... completes cd ../../../ etc.
#rationalise-dot() {
#  if [[ $LBUFFER = *.. ]]; then
#    LBUFFER+=/..
#  else
#    LBUFFER+=.
#  fi
#}
#zle -N rationalise-dot
#bindkey . rationalise-dot

# avoid globbing on special commands
#for com in alias expr find mattrib mcopy mdir mdel which;
#alias $com="noglob $com"
# }}} - MISC -----------------------------------------------------------------
# }}} = ZSH SETTINGS =========================================================
# {{{ = ZSH KEYBINDINGS ======================================================
# http://zsh.sourceforge.net/Doc/Release/Zsh-Line-Editor.html#Standard-Widgets
# Editing model: emacs (main keymap = emacs). Emacs mode for years, vi mode
# 2026-07..10, back to emacs 2026-10 to match Emacs as the editor (same keys in
# shell and editor; see docs/setup/emacs.md). To try vi mode again, swap the
# two lines below and uncomment KEYTIMEOUT. See docs/reference/zsh.md.
#
# IMPORTANT: `bindkey -e`/`-v` RESET the main keymap to defaults, so every
# custom `bindkey` without -M MUST come after this line, or it is silently
# dropped. Binds without -M go to whichever keymap is main, in either mode.
bindkey -e
#bindkey -v   # vi key bindings (2026-07..10)

# ESC latency in vi mode. Default is 40 (0.4s), which feels laggy when leaving
# insert mode. Lowering it speeds up ESC, but multi-key Alt-chords typed with a
# human pause (e.g. `Alt-v Alt-l`) need enough time
# between chords — 20 (0.2s) is a good compromise; drop toward 1 for snappier
# ESC if you don't use those chords. (Alt-<key> itself is unaffected: terminals
# send it as one atomic ESC+key burst.)
# Vi mode only: emacs mode has no ESC-to-command-mode, and the default (40)
# leaves time for ESC typed as a Meta prefix.
#KEYTIMEOUT=20

# register the edit-command-line widget before binding it (here and in vicmd,
# below), otherwise fast-syntax-highlighting warns "unhandled ZLE widget".
autoload -Uz edit-command-line
zle -N edit-command-line
# Edit the line (or the active region only) in Emacs when it is installed,
# without changing $EDITOR for everything else. `C-x C-s C-x C-c` saves and
# returns the result to the prompt; `C-c s` in Emacs also saves a copy as an
# executable script (init.el). Hosts without Emacs fall back to $EDITOR.
(( $+commands[emacs] )) && zstyle ':zle:*edit-command-line' editor emacs -nw  # incl. the wrapper below
# Redraw the whole prompt once the editor returns. zle only redraws what
# changed and assumes the cursor is where it left it, but emacs -nw exits
# with the cursor in column 0: the edit then overwrote the start of the line,
# including starship's `❯ ` (the buffer itself was always right).
_cb-edit-command-line() {
  zle edit-command-line
  zle reset-prompt
}
zle -N _cb-edit-command-line

# Selection widgets, Emacs-style: C-SPC starts a selection, then
# C-w cuts it, M-w copies it, C-y pastes, C-g cancels it.
# ctrl-w: cut the selection if one is active, else delete the word left.
_cb_kill_region_or_word() {
  if (( REGION_ACTIVE )); then zle kill-region; else zle backward-kill-word; fi
}
zle -N _cb_kill_region_or_word
# ctrl-g: drop the selection if one is active, else abort the line (default).
_cb_deactivate_or_break() {
  if (( REGION_ACTIVE )); then zle deactivate-region; else zle send-break; fi
}
zle -N _cb_deactivate_or_break

# {{{ - EMACS EDITING KEYS ---------------------------------------------------
# Single-press editing keys, bound in the main keymap so they work in both
# modes: most are emacs-mode defaults anyway, and in vi mode they stay
# available while typing (viins), so a switch loses nothing for quick edits.
# Documented in docs/reference/zsh.md.
# ctrl-space: was autosuggest-accept until 2026-10; suggestions are still
# accepted with right-arrow, ctrl-e or End (ZSH_AUTOSUGGEST_ACCEPT_WIDGETS).
bindkey '^ '   set-mark-command        # ctrl-space: start selection
bindkey '\ew'  copy-region-as-kill     # alt-w:   copy selection
bindkey '^G'   _cb_deactivate_or_break # ctrl-g:  cancel selection / abort
bindkey '^A'   beginning-of-line       # ctrl-a:  start of line
bindkey '^E'   end-of-line             # ctrl-e:  end of line
bindkey '^K'   kill-line               # ctrl-k:  delete to end of line
bindkey '^U'   backward-kill-line      # ctrl-u:  delete to start of line
bindkey '^W'   _cb_kill_region_or_word # ctrl-w:  cut selection / del word left
bindkey '^Y'   yank                    # ctrl-y:  paste last kill
bindkey '\eb'  backward-word           # alt-b:   word left
bindkey '\ef'  forward-word            # alt-f:   word right
bindkey '\ed'  kill-word               # alt-d:   delete word right
bindkey '\e.'  insert-last-word        # alt-.:   last arg of prev cmd
bindkey '^H'   backward-delete-char    # ctrl-h:  backspace
bindkey '^X^E' _cb-edit-command-line   # ctrl-x ctrl-e: edit in Emacs/$EDITOR
bindkey '^Xa'  _expand_alias           # ctrl-x a: expand alias on demand
# }}} - EMACS EDITING KEYS ---------------------------------------------------

# {{{ - CURSOR SHAPE = MODE INDICATOR ----------------------------------------
# Visible mode indicator independent of the prompt: beam bar while typing
# (insert), solid block in command mode. Uses add-zle-hook-widget so it
# # coexists with starship's own zle-keymap-select widget, which switches the
# prompt symbol in vi command mode (a raw `zle -N` would clobber it).
autoload -Uz add-zle-hook-widget
_cb_cursor_shape() {
  case ${KEYMAP:-main} in
    vicmd) printf '\e[2 q' ;;  # command mode -> solid block
    *)     printf '\e[6 q' ;;  # insert mode  -> beam bar
  esac
}
add-zle-hook-widget keymap-select _cb_cursor_shape
add-zle-hook-widget line-init     _cb_cursor_shape
# }}} - CURSOR SHAPE = MODE INDICATOR ----------------------------------------

# alt-x and ctrl-x ctrl-z are bound in ~/.zsh.d/zle-mx.zsh (sourced below): an
# fzf widget picker that shows keys and descriptions, replacing the built-in
# execute-named-cmd / execute-last-named-cmd.
# ctrl-x ctrl-x is left at its default, exchange-point-and-mark (jump to the
# other end of the selection, as in Emacs); it was a second execute-named-cmd
# key until 2026-10.

# sudo
#bindkey "^[^[" sudo-command-line # esc, esc (if \e\e doesn't work)

# {{{ - COMPLETION -----------------------------------------------------------
# NOTE: the SPACE key is owned by zsh-expand (ZINIT PLUGINS section), which
# supersedes the old `bindkey ' ' magic-space` (!-history expansion on space).
# Re-enable magic-space here only if you disable the zsh-expand plugin.
#bindkey ' ' magic-space
#bindkey '^ ' globalias

#bindkey '^[[A' history-beginning-search-backward # up (vs. up-line-or-history)
#bindkey '^[OA' history-beginning-search-backward # up (vs. up-line-or-history)
#bindkey '^[[B' history-beginning-search-forward # down (vs. down-line-or-history)
#bindkey '^[OB' history-beginning-search-forward # down (vs. down-line-or-history)
# }}} - COMPLETION -----------------------------------------------------------
# {{{ - CURSOR NAVIGATION ----------------------------------------------------
#WORDCHARS="*?_-.[]~=/&;!#$%^(){}<>""

# input navigation using arrow keys (plus emacs: ctrl-a/e, alt-b/f)
bindkey '^[[1;5D' backward-word # ctrl-left
bindkey '^[[1;5C' forward-word # ctrl-right
bindkey '^[[1;5A' beginning-of-line # ctrl-up
bindkey '^[[1;5B' end-of-line # ctrl-down

# ctrl-w/a/s/d (w/a/r/s on colemak) arrow key navigation
#bindkey '^w' up-line-or-history # ctrl-w
#bindkey '^a' down-line-or-history # ctrl-r
#bindkey '^r' down-line-or-history # ctrl-r
#bindkey '^s' up-line-or-history # ctrl-w

if [[ "$TERM" = *xterm* ]]; then
  # end of line: emacs ctrl-a, vim
  #bindkey "${terminfo[khome]}" beginning-of-line
  bindkey "\e[1~" beginning-of-line # HOME
  bindkey '^[[7~' beginning-of-line  # HOME

  #bindkey "${terminfo[kend]}" end-of-line
  bindkey '\e[4~' end-of-line # END
  bindkey '^[[8~' end-of-line # END rxvt (also: ctrl-e)

  bindkey '^[[2~' overwrite-mode # INS (emacs: ctrl-x,ctrl-o)
  bindkey '^[[3~' delete-char # DEL (also: ctrl-d -> delete-char-or-list)
  bindkey '^?' backward-delete-char # BS (also: ctrl-h and ctrl-w -> word)
fi
# }}} - CURSOR NAVIGATON -----------------------------------------------------
# {{{ - VI MODE (command-mode binds) -----------------------------------------
# edit-command-line widget is registered in the keybindings header (above).
# Open the current command line in $EDITOR (vim -N) from command mode:
bindkey -M vicmd '^v' _cb-edit-command-line  # ctrl-v: edit line in editor

# NOTE: `v` is intentionally left at its default (visual-mode) — enters visual
# selection; `V` selects line-wise. Then `y` yank / `d` delete / `x` cut work
# natively. History search from command mode (/ and ?) is on by default.
# }}} - VI MODE (command-mode binds) -----------------------------------------
# {{{ - FZF ------------------------------------------------------------------
# https://github.com/junegunn/fzf (apt: fzf; replaced zaw 2026-10-18).
# `fzf --zsh` (fzf >= 0.48) prints the key bindings and `**<Tab>` completion
# matching the installed binary, so no version drift as with a fetched snippet.
# Must stay after `bindkey -e`, which would reset its main-keymap binds.
# ON TRIAL (2026-10-18): keep what gets used, then rebind or drop the rest.
#   Ctrl-R      fuzzy history search (was zaw-history)
#   Ctrl-T      insert file path(s)  (shadows transpose-chars; foot's theme
#               toggle is Ctrl+Shift+t, so no clash)
#   Alt-C       cd into a subdirectory (shadows capitalize-word)
#   **<Tab>     fuzzy completion, e.g. `vim **<Tab>`, `kill -9 **<Tab>`
if command -v fzf > /dev/null 2>&1; then
  source <(fzf --zsh)
fi
# }}} - FZF ------------------------------------------------------------------
# }}} = ZSH KEYBINDINGS ======================================================

# {{{ = SOURCE CUSTOM ALIASES AND FUNCTIONS ==================================
fpath=("$HOME/.zsh.d/functions" "${fpath[@]}")

# quick notes front-end (qn, qne, qnee, qt, qte); after keybindings + plugins
source_ifex $HOME/.zsh.d/quicknote.zsh
# translate front-end (tlde, tlen); after quicknote.zsh (raw-line hook, prompt)
source_ifex $HOME/.zsh.d/translate.zsh
# alt-x widget picker and zle-keys cheat sheet; after keybindings + plugins
source_ifex $HOME/.zsh.d/zle-mx.zsh

# shell-agnostic os/host env vars first (may gate the aliases below), then aliases
source_ifex_custom $HOME/lib/env
source_ifex_custom $HOME/lib/aliases
# zsh-specific os/host alias and rc files
source_ifex_custom -e .zsh $HOME/.zsh.d/aliases
source_ifex_custom -e .zsh $HOME/.zsh.d/zshrc
# }}} = SOURCE CUSTOM ALIASES AND FUNCTIONS ==================================

# {{{ = FINAL EXECUTIONS =====================================================
# {{{ - X WINDOWS ------------------------------------------------------------
# Ensure that Gnome Key Ring allows access to SSH keys
# Disabled e.g. in favor of KeePassXC (Secret Service Integration)
#
# are we in a x-windows session?
# if [[ -n "${XDG_CURRENT_DESKTOP-}" ]]; then
#     # is gnome-keyring-daemon availlable? use it as ssh agent
#     if command -v gnome-keyring-daemon 2>&1 > /dev/null; then
#         # start unless already running
#         if [[ -n "${GNOME_KEYRING_PID-}" ]]; then
#             export "$(gnome-keyring-daemon --start --components=ssh)" #--components=pkcs11,secret,ssh)
#             # SSH_AGENT_PID required to stop xinitrc-common from starting ssh-agent
#             export SSH_AGENT_PID=${GNOME_KEYRING_PID:-gnome}
#         fi
#     fi
# fit
# }}} - X WINDOWS ------------------------------------------------------------
# {{{ - DTAG -----------------------------------------------------------------
# enabale dtag (when available)
#(command -v dtags-activate >& /dev/null \
#  && eval "$(dtags-activate zsh)" \
#  || cl::p_war "unable to activate dtags, dtags-activate not found" \
#) &!
# }}} - DTAG -----------------------------------------------------------------
# {{{ - FINAL PATH UPDATE ----------------------------------------------------
# let's ensure that ~/bin and ~/.local/bin are always on top of the PATH
# e.g. to ensure that local tool installations take precedence
PATH="\
${HOME}/bin:\
${HOME}/.local/bin:\
${PATH}"

# Sanitize PATH: remove empty entries (e.g. double colons) and duplicates (first occurrence wins)
PATH="$(printf '%s\n' "${PATH}" | tr ':' '\n' | awk 'NF && !seen[$0]++' | paste -sd ':')"
export PATH

LD_LIBRARY_PATH="$(printf '%s\n' "${LD_LIBRARY_PATH}" | tr ':' '\n' | awk 'NF && !seen[$0]++' | paste -sd ':')"
export LD_LIBRARY_PATH
# }}} - FINAL PATH UPDATE ----------------------------------------------------
# {{{ - DEV TOOL COMPLETIONS -------------------------------------------------
# Dev-tool shell completions (fnm, determinate-nix, ...) -- defined in
# ~/.common_rc. Must run after compinit (PROMPT section above), which is why this
# is here and not in ~/.common_env (sourced pre-compinit via .zshenv).
command -v cb_devtools_completions > /dev/null && cb_devtools_completions
# }}} - DEV TOOL COMPLETIONS -------------------------------------------------

# {{{ - MOTD -----------------------------------------------------------------
# ~/.hushlogin silences the system MOTD (and sshd's "Last login"), so this is the
# only startup message. Routine facts are dimmed; only what needs acting on is
# colored: yellow = soon, bold red = now (docs/TODO.md §7).

# _cb_motd_line LEVEL TEXT -- LEVEL is warn (yellow) or crit (bold red)
_cb_motd_line() {
  if [[ "$1" == crit ]]; then
    printf '%s\n' "$(cl::fx b)$(cl::fx red)! $2$(cl::fx r)"
  else
    printf '%s\n' "$(cl::fx yellow)! $2$(cl::fx r)"
  fi
}

# _cb_motd_apt_refresh CACHE SINCE -- simulate `pkgu` and write one line to CACHE:
# TOTAL SECURITY HELD NAMES... (TOTAL is -1 if apt fails). HELD counts updates
# that unattended-upgrades leaves to us by policy (its Package-Blacklist, see
# docs/setup/unattended-upgrades.md); SECURITY excludes those. The mtime of SINCE
# records when held updates were first seen; it is removed once there are none.
_cb_motd_apt_refresh() {
  local -r cache="$1" since="$2"
  local sim="" hold_re="" result="-1 0 0"
  local -a patterns=()
  patterns=(${(f)"$(apt-config dump Unattended-Upgrade::Package-Blacklist 2>/dev/null \
    | sed -nE 's/^[^ ]+:: "(.+)";$/\1/p')"})
  hold_re="${(j:|:)patterns}"
  if sim="$(LC_ALL=C apt-get -s full-upgrade 2>/dev/null)"; then
    result="$(HOLD_RE="${hold_re}" awk '
      BEGIN { re = ENVIRON["HOLD_RE"] }
      $1 != "Inst" { next }
      { total++ }
      re != "" && $2 ~ ("^(" re ")") { held++; if (held <= 2) names = names " " $2; next }
      /-security/ { sec++ }
      END { printf "%d %d %d%s\n", total, sec, held, names }' <<< "${sim}")"
  fi
  mkdir -p "${cache:h}" && print -r -- "${result}" >| "${cache}.$$" && mv -f "${cache}.$$" "${cache}"
  if (( ${${(z)result}[3]} > 0 )); then
    [[ -e "${since}" ]] || : >| "${since}"
  elif [[ "${result}" != -1* ]]; then
    rm -f "${since}"
  fi
}

_cb_motd_apt() {
  local -r dir="${XDG_CACHE_HOME:-${HOME}/.cache}/cb-motd"
  local -r cache="${dir}/apt" since="${dir}/apt-held-since"
  local -i age_d=0 rest=0
  local -a f=()
  local src=""
  command -v apt-get > /dev/null || return 0
  # The simulation takes ~0.4 s: only rerun it when apt's own state changed
  for src in /var/lib/dpkg/status /var/lib/apt/lists /etc/apt/apt.conf.d; do
    if [[ ! -s "${cache}" || "${src}" -nt "${cache}" ]]; then
      _cb_motd_apt_refresh "${cache}" "${since}"
      break
    fi
  done
  f=(${(z)"$(< "${cache}")"})
  if (( f[1] < 0 )); then
    _cb_motd_line warn "apt cannot compute updates: sudo apt-get check"
    return 0
  fi
  # Security updates still pending although unattended-upgrades runs daily mean
  # that something is stuck.
  (( f[2] > 0 )) && _cb_motd_line crit "${f[2]} security update(s) pending: pkgu"
  if (( f[3] > 0 )); then
    [[ -e "${since}" ]] && age_d=$(( ($(date +%s) - $(stat -c %Y "${since}")) / 86400 ))
    _cb_motd_line "$( (( age_d >= 7 )) && echo crit || echo warn )" \
      "${f[3]} held update(s) for ${age_d} day(s) (${f[4,-1]}, ...): pkgu, then reboot"
  fi
  rest=$(( f[1] - f[2] - f[3] ))
  (( rest > 0 )) && printf '%s\n' "$(cl::fx d)${rest} other update(s) pending: pkgu$(cl::fx r)"
  return 0
}

# An NVIDIA driver update replaces the libraries at once, but the old module
# stays loaded until a reboot. Until then no new process can use the GPU, and
# the packages do not set /run/reboot-required.
_cb_motd_nvidia() {
  local loaded=""
  local -a libs=()
  [[ -r /sys/module/nvidia/version ]] || return 0
  loaded="$(< /sys/module/nvidia/version)"
  libs=(/usr/lib/*-linux-gnu/libnvidia-ml.so.<->.*(N:t))
  (( ${#libs} > 0 && ! ${libs[(Ie)libnvidia-ml.so.${loaded}]} )) \
    && _cb_motd_line crit "NVIDIA mismatch: module ${loaded}, libraries ${libs[1]#libnvidia-ml.so.}: GPU unusable, REBOOT"
  return 0
}

_cb_motd_alerts() {
  local -i age_d=0
  local text=""
  # Pending reboot (kernel, libc, ...): red once it has waited 3 days
  if [[ -e /run/reboot-required ]]; then
    age_d=$(( ($(date +%s) - $(stat -c %Y /run/reboot-required)) / 86400 ))
    text="$(sort -u /run/reboot-required.pkgs 2>/dev/null | head -n 3 | paste -sd ' ')"
    _cb_motd_line "$( (( age_d >= 3 )) && echo crit || echo warn )" \
      "REBOOT REQUIRED for ${age_d} day(s)${text:+ (${text})}"
  fi
  _cb_motd_nvidia
  text="$(systemctl --failed --no-legend --plain 2>/dev/null | awk '{print $1}' | head -n 4 | paste -sd ' ')"
  [[ -n "${text}" ]] && _cb_motd_line warn "failed units: ${text}"
  text="$(systemctl --user --failed --no-legend --plain 2>/dev/null | awk '{print $1}' | head -n 4 | paste -sd ' ')"
  [[ -n "${text}" ]] && _cb_motd_line warn "failed user units: ${text}"
  _cb_motd_apt
  [[ -s "/var/mail/${USER}" ]] && _cb_motd_line warn "local mail in /var/mail/${USER}"
  return 0
}

# Greeting: top-level shells only (no sub-shells, su, tmux, etc.)
# IS_DOCKER is always set (true|false, ~/.common_env): compare, don't test for empty
if (( SHLVL == 1 )); then
  # Print welcome message for login shells (includes ssh sessions) or docker containers
  if [[ -o login || "${IS_DOCKER:-false}" == true ]]; then
    printf "%s\n" "$(cl::fx d)Welcome to $(hostname) running $(uname -srm)$(cl::fx r)"
  fi
  printf "%s\n" "$(cl::fx d)Time: $(date '+%a %Y-%m-%d %T'), Uptime: $(uptime -p) since $(uptime -s)$(cl::fx r)"
  # defined in ~/.zsh.d/zshrc-linux_wsl.zsh (WSL only)
  (( $+functions[cb_wsl_update_check] )) && cb_wsl_update_check
fi
# Alerts: every interactive shell on a terminal, tmux and sway terminals
# included, because login shells are rare. Opt out: CB_MOTD_ALERTS=0.
if [[ -t 1 && "${CB_MOTD_ALERTS:-1}" == 1 && "${IS_DOCKER:-false}" != true ]]; then
  _cb_motd_alerts
fi
unfunction _cb_motd_line _cb_motd_apt_refresh _cb_motd_apt _cb_motd_nvidia _cb_motd_alerts
# }}} - MOTD -----------------------------------------------------------------

# opt-in per host via CB_TMUX_AUTOATTACH (see ~/.common_rc); keep this last
command -v cb_tmux_autoattach > /dev/null && cb_tmux_autoattach

# PROFILING (DEBUG)
#echo "zprof result: $(date)"
#time zprof
# }}} = FINAL EXECUTIONS =====================================================
