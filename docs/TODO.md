Ideas and future tasks for improving the shell scripts in this repository.

**Effort:** S = < 1 hr · M = 1–4 hrs · L = > 4 hrs

# 1. Code Quality & Maintenance

## Repository Housekeeping

- [ ] [S] Review and resolve FIXME/TODO comments in `system-scripts/dbbackup`
- [~] `~/bin/` vs `~/.local/bin/`: keeping `~/bin/` for now — conventional, most distros add it to `PATH` automatically. Revisit if a full XDG migration is planned.
- [ ] [S] Consider organizing `bin/` scripts by category if the collection grows
- [x] [S] `~/.ccrun` collided between parallel agent sessions (stopgaps `.ccrun1`, `.ccrun-sandbox`, 2026-10-06). Replaced by `bin/ccrun` (2026-10-07): short numeric IDs under `~/.cache/ccrun/`, lowest free ID reused, apply guard, cleanup after verified apply

## Linting & Static Analysis

- [ ] [M] Integrate [ShellCheck](https://www.shellcheck.net/) into the development workflow
  - VS Code extension: [ShellCheck for VS Code](https://marketplace.visualstudio.com/items?itemName=timonwong.shellcheck)
  - Run against all scripts: `find bin/ lib/ system-scripts/ -type f -exec shellcheck {} +`
  - Consider a `.shellcheckrc` for project-wide settings
- [ ] [S] Evaluate [shfmt](https://github.com/mvdan/sh) for consistent formatting

## Pre-Commit Hooks

- [ ] [M] Investigate [pre-commit](https://pre-commit.com/) framework and set up hooks:
  - ShellCheck (see [pre-commit docs](https://github.com/koalaman/shellcheck?tab=readme-ov-file#pre-commit))
  - shfmt formatting check
  - Custom hook for shebang and file header validation

## Testing

- [ ] [L] Evaluate and adopt a shell testing framework ([BATS](https://github.com/bats-core/bats-core) or [ShellSpec](https://github.com/shellspec/shellspec))
- [ ] [M] Write tests for `lib/commons.sh` utility functions
- [ ] [M] Consider tests for critical `bin/` scripts (argument parsing, edge cases)

## Consistency Audit

- [ ] [L] Repo-wide audit for redundant, outdated, broken, or unused scripts, functions, and features
- [ ] [M] Build an inventory of repeated or diverging implementations (logging, output formatting, argument parsing)
- [ ] [M] Define consolidation targets; migrate callers to `lib/commons.sh` or a shared loader where sensible
- [ ] [M] Establish a ShellCheck cleanup baseline and iteratively reduce warnings to near-zero for active scripts
- [ ] [M] Privacy audit of tracked app configs (this repo is public): recently
      used files/dirs, search and replace terms, command histories, MRU lists,
      saved filters/presets, window titles. Look for names, paths, profanity,
      pasted secrets. Move such state out of the tracked file or disable it, and
      gitignore files apps write beside linked configs (`*_history` added
      2026-12-09 after htop wrote `htop_history` into the repo). Candidates:
      doublecmd (`doublecmd.xml` only holds the history switches, the content is
      in the untracked `history.xml`), VS Code, mpv, XnView, emacs.

## Locale & Collation (LC_ALL=C)

Interactive `sort`/`uniq` now default to byte collation via `alias sort='LC_ALL=C
sort'` / `alias uniq='LC_ALL=C uniq'` (deterministic order, faster, avoids the
`_a` vs `a` locale-interleave and the classic `sort | uniq`/`comm`/`join`
mismatch bug). Aliases only reach *interactive* shells, so standalone scripts and
sourced libs need explicit handling. `lib/functions.sh` already fixed
(2026-09-19).

- [x] [S] Document the convention in the shell style guide
  (`docs/shell-style-guide.md`) and AI instructions
  (`.github/instructions/cb-shell-script.instructions.md`). **Done 2026-09-19.**
  Key points:
  - **When it matters:** any `sort` feeding `uniq`/`comm`/`join` (both sides must
    agree), and where reproducible output is wanted. A C-sort next to a
    locale-`uniq` is the actual dedup bug — worse than doing nothing.
  - **When it does not:** pure `sort -n` / numeric-field sorts (locale barely
    affects them) and human-facing alphabetical *display* (rare in scripts).
  - **Standalone scripts:** prefer a single `export LC_ALL=C` (or `LC_COLLATE=C`)
    near the header over prefixing every command.
  - **Sourced files (`lib/*.sh`, `.zsh.d/`): NEVER `export` at file scope** — it
    clobbers the user's whole interactive locale. Use per-command `LC_ALL=C`
    prefixes (or `local LC_ALL=C` inside a function).
- [x] [S] Audit remaining `bin/` scripts for candidates (not a blind sweep — many
  hits are false positives: jq `unique`, fzf `--no-sort`, a var named `sort`,
  Python `sorted()`). `bin/diff-ini` (`sort -u` for INI comparison) is the main
  determinism candidate; numeric sorts (`sway-ws`, `image-concat`) can stay.
  **Done 2026-09-19:** `bin/diff-ini` fixed via `export LC_COLLATE=C` near the
  header (structural diff — `sort -u` must be byte-exact). Everything else
  confirmed a non-candidate: numeric sorts (`sway-ws`, `image-concat`),
  human-facing display order (`mpv-find` playback, `ff-copy-mpv-bookmarks`,
  `exif-sanitize` ASCII help keys), and false positives (Perl/Python `join`,
  var named `sort`).

## Aliases & Functions Review

- [ ] [S] When touching `.zsh.d/` files, opportunistically review nearby aliases/functions for conversion candidates:
  - Multi-line aliases or aliases with complex quoting → convert to functions
  - Trivial single-line functions with no arguments → consider converting to aliases (if simpler)
  - Note: global (`-g`) and suffix (`-s`) aliases must remain aliases; no function equivalent exists

# 2. Script & Library Improvements

## commons.sh

- [ ] [S] `cl::join_lines`: consider escaping additional control characters beyond
  `\r` and NUL (e.g. BEL, BS, FF, VT), or add an `--escape-all` flag for full
  control; may also want an awk fallback with a note about the silent NUL truncation
- [ ] [S] Review `unfold()` in `.aliases` now that `cl::join_lines` exists: they serve
  different purposes (`unfold` does N-line column grouping via `paste`; `cl::join_lines`
  joins all lines into one) but the naming may cause confusion. Consider renaming
  `unfold` to something more descriptive (e.g. `tabulate`) or adding a cross-reference
  comment between the two.
- [ ] [S] Fix known typos in comments (e.g., `FUNCTONS` → `FUNCTIONS`)
- [ ] [S] Add missing type declarations (`-r`, `-i`, `-a`) and ensure all functions have documentation comments
- [ ] [S] Consider versioning `commons.sh` for backward compatibility tracking
- [ ] [M] Streamline the commons.sh sourcing mechanism across scripts. One option: a `commons-loader.sh` wrapper that scripts source with a 1-liner, handling candidate paths and required-symbol validation:

  ```bash
  source "${HOME}/lib/commons-loader.sh" || exit 1
  cl::require_commons || exit 1
  ```

## Specific Scripts

- [ ] [S] Review `.vimrc` local settings to confirm modeline options (`expandtab`, `tabstop=2`, `shiftwidth=2`, `filetype`) align with the canonical header block
- [ ] [M] `bin/while-read`: add a concurrency-limited job queue for `--background`.
  Currently `-b` spawns one process per input with no throttle, so e.g.
  `while-read -b wget` fed a stream of URLs launches unbounded parallel `wget`s.
  A simple FIFO queue capping concurrent jobs at N would fix this (this was the
  never-finished intent of the removed `.zsh.d/job.zsh` stub; original ref
  <https://blog.garage-coding.com/2016/02/05/bash-fifo-jobqueue.html>, now dead).
  See the `# TODO implement a simple queue` marker in `read_loop()`.
- [ ] [S] `bin/bedtime-extra`, `bin/bedtime-sudo-extra`, `bin/bedtime-status`:
  evaluate moving them into `system-scripts/bedtime-shutdown/` so the project
  is self-contained (easy to share or publish separately; today these would be
  forgotten). They sit in `bin/` only because they need no root, so
  `dotfiles-link` deploys them sudo-free; they have no dotfiles dependencies.
  Move plan: `install.sh` deploys them to `/usr/local/bin` (0755, on sudo's
  `secure_path` too), `uninstall.sh` removes them, optionally add them to the
  lock list, update README (the `dotfiles-link` mentions). Deploy needs sudo
  outside every zone (today 09:00-12:00 and 14:00-16:30); run `dotfiles-link`
  only after the deploy, or the `~/bin` links vanish before the new copies
  exist.
- [ ] [L] bedtime-shutdown: raise the barrier against disabling it from the
  boot-time recovery / root-shell path (added 2026-11-25). In practice that is
  the remaining easy way out at night. Goal: in-window, that path should not
  give enough time or access to switch the shutdown off.
  - **Do not tell the user the bypass routes**, and do not write them here
    (public repo, and the user reads this file). Research them during
    implementation; report only *that* a path is closed, not how it was open.
  - Design constraint: that path is also the emergency exit from a real
    lockout. Closing it needs a deliberate replacement (slow and
    inconvenient on purpose, but reliable), decided before anything ships.
  - Ship opt-in and dry-runnable like the other self-defense features
    (`system-scripts/bedtime-shutdown/`).
- [x] [M] bedtime-shutdown: prominent, persistent countdown before a suspend
  or shutdown: `bin/bedtime-overlay` (layer-shell banner, all monitors, from
  10 min; done 2026-12-12).
- [ ] [S] Make critical notifications more prominent in general (swaync pops
  them up top right, far from the centre of the ultrawide screen).
- [ ] [M] bedtime-shutdown: waybar module next to the clock: next block start,
  remaining session/day time. Details on click or hotkey (overlay, web UI, or a
  foot terminal running `bedtime-status`).
- [ ] [M] bedtime-shutdown: per-zone allowance, X free minutes inside a block
  (Cold Turkey style). Not usable when going straight from free time into the
  block, so it cannot extend a long stretch.
- [x] [S] bedtime-shutdown: a locked screen counts as a break for the usage
  limits (`BSS_LOCK_SCREEN_EXE`, done 2026-12-15).
  - [x] [S] Tie the detection to the visible session (done 2026-12-28 with
    the lockscreen level): the lock binary must run in seat0's active wayland
    session of the user.
  - [ ] [S] Remaining gap: within that session it does not yet prove which
    compositor the lock screen belongs to. Harden if it ever matters (the
    compositor's lock state, if sway ever exposes it via IPC). Same rule as
    the recovery-path item: no recipe here.
- [x] [M] bedtime-shutdown: zone level `lockscreen` (done 2026-12-28, not yet
  deployed): the machine stays on for services (ollama, TTS) while the session
  is locked once and kept locked; other sessions ended; unlocked or not
  lockable -> `BSS_LOCKSCREEN_FALLBACK`. Optional PAM screen gate (manual
  pam.d line) and a block notice on the lock screen. 12-13 and 17-18 use it.
- [x] [S] bedtime-shutdown: nobody logged in at the machine (remote cold boot,
  ssh only) is away: not counted as use, no lockscreen fallback (done
  2027-01-01).
- [x] [S] bedtime-shutdown: lockscreen zones keep pure ssh tunnels (`ssh -N`),
  only sessions with a shell or command are ended (done 2027-01-01).
- [ ] [M] bedtime-shutdown: game streaming (Sunshine to the Xbox/TV) during
  lockscreen zones. Sunshine captures the sway output, i.e. the lock screen.
  Idea: a separate headless, game-only session (gamescope headless + Steam Big
  Picture?) that Sunshine captures while the physical session stays locked.
  Feasibility unverified (Nvidia, headless gamescope, Sunshine capture). Hard
  requirement: it must not offer a desktop, terminal or browser, or it is just
  a second unlocked session.
- [x] [S] Monitor power behind the lock: `bin/monitor-dim` dims via DDC/CI
  (brightness 0) from 1 min behind the lock screen (done 2026-12-31). The
  monitor ignores the DDC power-off (VCP D6), and DPMS destroys the output; see
  `docs/troubleshooting/sway-floating-geometry-on-resume.md`.
- [ ] [M] Monitor dim level in waybar: show the current DDC brightness, set
  1-2 dim levels and 100 % by click / hotkey (sway mode with overlay). Builds
  on `bin/monitor-dim`; note a DDC call takes ~0.1-0.5 s, so poll rarely and
  cache the value (or update it only from the setter).
- [ ] [M] bedtime-shutdown: cool-down phase before a block: dim the monitor
  (`bin/monitor-dim`) from the warnings / the overlay countdown on (or
  earlier), to make work and media less attractive. Optional grayscale on top:
  needs research, sway has no colour-matrix control (gamma LUTs alone cannot
  desaturate), and the monitor exposes no saturation VCP; candidates: Nvidia
  digital vibrance (X11 only?), a wlroots/sway CTM patch, monitor picture
  modes via DDC.
- [ ] [S] bedtime-shutdown: a break end that runs straight into a zone should
  say so ("break until 16:17" when the 16:30-18:30 block follows reads like
  free time in between; show the zone's end, or "then the 16:30 block").
- [ ] [S] bedtime-shutdown: strip bypass hints from root's shell history.
  Root's zsh/bash history on motoko held a ready-made list of commands that
  turn the system off (timer stop/disable, `chattr`, config edits), which made
  the way out a matter of recalling them. Idea: the tick or re-arm drops
  history lines that touch bedtime files/units, at least during zones. Decide
  first whether that is worth it (history is easy to recall anyway, and
  rewriting root's history file has its own risks).
- IDEA: bedtime-shutdown: more extensive logging, usage stats and reports over
  days and weeks.
- [ ] `bin/tts-clean` optional extras, only if listening shows a need
  (`docs/setup/tts.md`, *What the cleaner says*)
  - [ ] [S] Site rules for URLs ("the German Wikipedia article Projekt Gutenberg")
  - [ ] [M] Math: at least "formula" for `$…$`, maybe `latex-to-speech`
- [ ] `bin/translate` phase 2: closer integration with the TTS tools (phase 1,
  the standalone tool: `docs/setup/tts.md`, *Translation*)
  - [ ] [M] `tts-speak --translate LANG`: run `translate`, then set `-l LANG`.
    Decide the order with `tts-clean`: translating first keeps context (markdown
    and footnotes still in), cleaning first sends less noise to the model.
  - [ ] [M] Streaming: `tts-speak` reads all of stdin (`text="$(cat)"`) before
    it speaks, so `cat chapter | translate -t de | tts-speak -l de` waits for
    the whole translation. Feed it chunk by chunk (`translate` already prints
    each paragraph as soon as it is done).
  - [ ] [S] sway / Solaar hotkey: translate the selection, then `wl-copy` +
    notification, or translate + speak.
  - [ ] [S] Detect the source language; pass text that is already in the
    target language through unchanged (mixed input in `while-read` loops).
  - IDEA: `--gpu` with the 12B model when no TTS model is loaded; an Opus-MT
    (CTranslate2) CPU backend as a fast fallback.
  - IDEA: pick `-F` per text automatically (e.g. a profanity word list), or a
    config default per use (`tts-speak --translate` for fiction).
  - CONSIDER: add the two `ollama pull`s (TranslateGemma, Qwen3.6-35B-A3B for
    `-F`) to `39-ollama`, so a fresh motoko setup has them.

- [ ] [M] Generic audio converter (replaces the removed `tomp3.sh` / `tomp3all.sh`,
  which needed the no longer installed `mplayer`): one `bin/` script, e.g.
  `toaudio`, built on `ffmpeg`. Same approach as `bin/toanim` (several output
  formats per run, skip existing outputs, INT/TERM trap that stops the file
  loop, parallel batch mode).
  - Formats: mp3 (`libmp3lame`), opus (the primary modern target), maybe
    vorbis/`.ogg` (low priority, opus supersedes it).
  - Keep the old quality presets `hq|mq|lq|speech`, mapped to per-codec
    settings (old lame values: `-V2` / `-V4` / `-V6`, speech = mono 22.05 kHz).
  - Overlaps with the `~/bin` audit below (`mp32ogg.sh`, `ogg2mp3.sh`,
    `cd2ogg.sh`, ...); do that review first or together.
- [ ] [L] Audit untracked scripts in `~/bin` (shell and Python) on all hosts.
  Start with saito: it has the oldest home directory, the other hosts were
  reinstalled within the last 12 months and may hold files restored from a
  backup without review. Per script decide:
  - still useful and working: add it to the repo (`bin/`, style guides apply)
    if it fits, or leave it local only
  - obsolete or broken: delete it (review before archiving or committing: the
    repo is public and old scripts may carry personal data or hardcoded paths)
  - Method: list non-symlink files in `~/bin` (`find ~/bin -maxdepth 1 -type f`),
    check the required tools with `command -v`, run `--help` only if safe.
  - Known leftovers on motoko: `oggcrop.sh`, `cd2ogg.sh`, `mp32ogg.sh`,
    `mp3record.sh`, `ogg2mp3.sh`
  - Already handled: `togif.sh`, `todivx.sh`, `tokentool`, `tomp3*.sh`,
    `tomp4.sh` (removed 2026-12-19, never committed)

## General Output

- [ ] [S] Consolidate output text formatting if gaps remain
  - Consider [Zsh Prompt Expansion](https://zsh.sourceforge.io/Doc/Release/Prompt-Expansion.html) for zsh scripts (e.g., `print -P "%Uunderlined%u"`)

## Zsh Plugins (zinit)

Follow-ups after the zplug → zinit migration:

- [ ] [S] Turbo-load `zsh-autosuggestions` too (currently loaded
  synchronously so its keybinding resolves). Move its `bindkey` call into an
  `atload'…'` ice so the widget exists when bound, then drop the sync load.
- [ ] [S] fzf trial (replaced zaw 2026-10-18): decide which of Ctrl-R /
  Ctrl-T / Alt-C / `**<Tab>` stay, rebind or drop the rest (FZF section in
  `home/.zshrc`).
- [ ] [S] Clean up leftover zplug state once the migration is confirmed good:
  `rm -rf ~/.zplug ~/.zplug-skip-install-prompt ~/.zplug-force-install`.
- [ ] [S] Re-evaluate `zsh-expand` config vars (`ZPWR_EXPAND*`, `ZPWR_CORRECT`,
  `ZPWR_EXPAND_BLACKLIST`) and the dropped `magic-space` binding after living
  with the new space-key behavior.
- [ ] [S] Audit the OMZ plugin list — several were loaded but rarely used; prune
  what you don't need to further cut startup cost.
  2026-09: broken/redundant ones removed (catimg, docker, git, git-extras, mvn,
  tmux, vagrant, web-search). Never-used ones are commented out as "ON TRIAL"
  in `.zshrc` (encode64, jsontools, systemd, urltools, vscode): try or delete.

# 3. Desktop / Sway Setup

**Decided and done (2026-09-28): no display manager.** `gdm3` and `gnome-shell`
are purged on puppet; sway is started from a TTY via `sway-start`.

Why purge rather than `systemctl disable gdm`: on motoko a disabled gdm came
*back* after an update — a reboot landed on the gdm greeter instead of a TTY.
Disabling is not durable state; not having the package is. The trigger was the
25.10 → 26.04 upgrade asking for a gdm conffile merge, which is a prompt worth
never seeing again.

**Do not reinstall `ubuntu-desktop-minimal` or `ubuntu-desktop`** to get a GNOME
app back: both have a hard `Depends: gdm3`, so either drags the display manager
in again. Install the specific package instead.

What survived the purge and needs no action — verified 2026-09-28, none of these
depend on `gnome-shell`: `gnome-keyring` (running, secrets + pkcs11/ssh),
`libsecret`, `seahorse`, `gnome-control-center`, `gnome-settings-daemon`,
`gnome-session-bin`, `gnome-session-canberra` (marked manual, so safe from
autoremove — `sway/config` needs it for sounds), `xdg-desktop-portal-{gtk,wlr}`.
`apt autoremove` currently queues 41 packages, all of them GNOME introspection
typelibs and folks/telepathy leftovers; the only judgement calls are
`gstreamer1.0-pipewire` (`apt-mark manual` it if GStreamer-based screen capture
is ever wanted) and `switcheroo-control` (genuinely useless — Intel iGPU only,
no discrete GPU).

`xdg-desktop-portal-gnome` is still installed but unused: `portals.conf` sets
`[preferred] default=wlr;gtk` with ScreenCast/Screenshot/GlobalShortcuts pinned
to `wlr`, and an explicit `[preferred]` overrides `UseIn=` backend matching.
Removable as dead weight, not a correctness issue.

## Tasks

- [x] [S] Decide on approach — **no display manager** (2026-09-28)
- [x] [S] Remove GDM — purged outright rather than disabled (see above)
- [x] [S] Start a **polkit authentication agent** from sway. gnome-shell used to
      provide it; without one, GUI privilege prompts never appear.
      **Done 2026-09-28:** `exec /usr/lib/policykit-1-gnome/polkit-gnome-authentication-agent-1`
      in `config.d/90-launch-apps.conf`. Its own XDG autostart entry cannot do
      the job — `OnlyShowIn=XFCE;Unity;X-Cinnamon`, so sway is excluded, and
      `xdg-desktop-autostart.target` is inactive in this session anyway.
- [ ] [S] Verify the polkit agent actually prompts after the next sway restart
      (`nm-connection-editor` → edit and save a connection is the quickest test).
      **Found 2026-11-25:** it never ran — `policykit-1-gnome` was not
      installed (`input-remapper-gtk` failed with "No session for cookie").
      Now in `setup/packages/desktop.list`.
- [ ] [M] TTY auto-login: systemd `getty@tty1` drop-in + start sway from
      `~/.zprofile`, so a boot lands in sway without typing a password twice.
      Currently still a manual `sway-start` after logging in at the TTY.
- [ ] [S] Update `docs/setup/sway.md` with the no-DM approach, the purge (and the
      `ubuntu-desktop-minimal` → `gdm3` trap), and the polkit agent.
- [ ] [S] Verify YubiKey unlock still works (KeePassXC prompt visible at login)
- [ ] [S] Apply the same purge to motoko, where the gdm-came-back incident
      happened — it is still installed and merely disabled there.
- [~] [M] **Sticky indicator that follows focus** (parked 2026-10-26). Sticky
      floating windows get a thicker border plus a pin badge via
      `title_format "$title_sticky"` (`config.d/20-styles.conf`). Sway has no
      per-window border color and no focused/unfocused `title_format`, so the
      badge color is fixed; only the title text (`client.*`) follows focus. A
      fixed color that reads well on both the focused and unfocused title bar
      works for now. If not: a small daemon on `swaymsg -t subscribe
      '["window"]'` that re-sets `title_format` with a focused/unfocused color
      on the sticky window gaining/losing focus (cost: one more process,
      possible one-frame lag).

## Conky

- [x] [M] Add conky config for puppet (notebook): first draft (2026-10-18), stats
  left third (`conky-left.conf`), journal + session log right two thirds
  (`conky-right.conf`)
- [ ] [S] Tune the puppet conky draft on screen (sizes, fold width, line counts)
- [ ] [S] motoko conky: per-core rows are off by one -- `cpubar cpu0` and
  `conky_color_cpu_core 0` are the overall total, threads count from `cpu1`, so
  "Core #1" shows the total and the last thread is missing (`freq_g` is
  1-based too)

## Clipboard — XWayland → Wayland copy (resolved 2026-10-17)

Fixed by `bin/xwayland-clipboard-bridge` (systemd user unit, started from
sway). Journal, dead ends and limits:
[`docs/troubleshooting/xwayland-clipboard-to-wayland.md`](troubleshooting/xwayland-clipboard-to-wayland.md).

- [ ] [S] Verify on puppet (deployed by `dotfiles-link`, untested there)
- [ ] [S] Bridge `PRIMARY` too? Only if select-in-wine → middle-click-in-Wayland
      turns out to be missed
- [ ] [M] Clipboard keeper for Wayland apps: a copy should survive closing
      its source window (copy in a throwaway foot terminal, close it, paste:
      today the copy is gone, unlike X11/Windows/Android). X11 copies already
      survive via the bridge (`wl-copy` serves them).
  - **First search for existing, well-maintained tools** (active upstream,
    packaged or easy to install) before writing one; prefer one that also
    brings useful extras (history, search/picker, per-app rules, images).
    Check how it fits the existing vicinae clipboard history.
  - Hard requirement: a **block list / secret handling**, so it never keeps
    or restores copies from password managers. KeePassXC marks its copies
    with `x-kde-passwordManagerHint`; skip those, and never restore the
    clipboard after a deliberate clear (KeePassXC's clear-timeout must keep
    working). Optionally also block by source app.
  - Why `wl-clip-persist` was rejected (2026-10-17): it restores every
    emptied clipboard and so fights KeePassXC's clear; see
    [`docs/troubleshooting/xwayland-clipboard-to-wayland.md`](troubleshooting/xwayland-clipboard-to-wayland.md).
  - Not a fix for the sway clipboard fd-leak freezes (wlroots#3580,
    [`docs/troubleshooting/awakened-poe-trade-sway.md`](troubleshooting/awakened-poe-trade-sway.md)
    section 10); a keeper adds a Wayland clipboard source that X11 apps read
    through the same relay, so test it with the fd watchdog running.

## XnView MP (flatpak): "Open with" host apps and scripts

Goal: XnView's "Open with" (`Alt+N`, context menu) launches other flatpaks
(GIMP, Avidemux) and host scripts (e.g. AIMetaTools
`to-clipboard-workflow.sh`) with the selected file's path.

- [ ] [M] Make "Open with" reach the host. State 2026-12-06:
  - Needs `flatpak override --user --talk-name=org.freedesktop.Flatpak
    com.xnview.XnViewMP` (lets XnView run `flatpak-spawn --host`, i.e. any
    host command: no sandbox left). Tried, then rolled back
    (`--no-talk-name=...`); re-grant to continue.
  - Path `/usr/bin/flatpak-spawn` + arguments `--host flatpak run <app-id>`
    fails: `bwrap: execvp <image path>: Permission denied`, i.e. XnView
    apparently drops or reorders the Arguments field and the file ends up as
    the command. Unconfirmed; check what XnView actually passes.
  - `/var/lib/flatpak/exports/bin/<app-id>` is not visible in the sandbox.
  - Forum answer (newsgroup.xnview.com, p=207193): one wrapper script per
    target app, path only, no arguments. Works, but means one script per
    app, kept in sync with installs.
  - Ideas: one generic dispatcher (`flatpak-spawn --host` + target derived
    from its own name via `$0`) plus symlinks generated from `flatpak list`
    (like the existing auto-generated flatpak shell functions); or look for
    an existing tool that already does this first.
- [ ] [S] AIMetaTools `to-clipboard-workflow.sh` (fixed for uv + `wl-copy`
      2026-12-06, works from a shell): test it from XnView once the above works.

## Game streaming — Moonlight / Sunshine (parked 2026-08-16)

Snaps removed 2026-08-16. The client is easy (Flatpak, same version); the open
question is the **Sunshine host on motoko**, where AppImage/Flatpak cannot do
KMS capture at all — `setcap` has no real binary to attach to. Full context,
including the unverified udev/ufw setup that was already applied:
[`docs/troubleshooting/sunshine-kms-capture.md`](troubleshooting/sunshine-kms-capture.md).

- [ ] [S] Try the Moonlight **Flatpak** client — likely a straight swap
- [ ] [M] Sunshine host: try the native `.deb` instead of the AppImage, so
      `setcap cap_sys_admin+p` works and KMS capture is available
- [ ] [S] Re-check the `usermod -aG input` step — it grants read access to every
      input device including the keyboard; the `uaccess` udev tag may suffice
- [ ] [S] If it sticks, extract a `setup/` module + `docs/setup/` note and drop
      the `~/Applications` AppImage symlink (invisible to `dotfiles-link`)

## Chorded Keybindings — keyd / xremap (dropped 2026-08-15)

Both experiments were removed along with `docs/misc/` (the configs remain in git
history at `93d3913`). What replaced them lives in
`home/.config/xkb/symbols/custom` — pure xkb, no daemon.

Why each was dropped, plus the Super/Mod4 and VS Code dead ends:
[`docs/troubleshooting/xkb-altgr-key-mappings.md`](troubleshooting/xkb-altgr-key-mappings.md).

- [ ] [M] Revisit only if a WM with weaker keybinding coverage than sway is
      adopted (GNOME, …). A chord prefix needs an evdev-level remapper; check
      first whether that compositor lets the remapper's own keymap survive.

## Keyboard — Extend layer & Hyper (trial started 2026-10-23)

Extend runs on keyd since 2026-12-09 (before: XKB `custom(extend)`, from
2026-10-24); design, maps, limits and smoke test:
[`docs/setup/extend-layer.md`](setup/extend-layer.md).

- [x] [L] **Move Extend to keyd** (decided 2026-12-08, done on motoko
      2026-12-09): a/r/s/t repeat, real Ctrl+Z/X/C/V, no CapsLock in VS
      Code, Extend in XWayland/TTY and under QWERTY, `custom(basic)` is plain
      Colemak, two groups.
- [ ] [S] keyd on puppet: add the internal keyboard's ID to `[ids]` in
      `setup/files/keyd/extend.conf`, then `system-setup 45-keyd` and
      `swaymsg reload` back to back (see *Setup* in extend-layer.md).
- [ ] [S] After keyd: Ext+Z/X/C/V are real Ctrl+Z/X/C/V, so in a terminal
      (foot) Ext+C is SIGINT, Ext+Z suspends, Ext+V does not paste. Accepted
      for now (rarely used, user 2026-12-08). Possible fix: a sway focus-event
      script that rebinds these keys per app via `keyd.rvaiya bind` (e.g. foot:
      C-S-c / C-S-v). Needs access to the keyd socket, which is root-equivalent,
      so only if it becomes a real problem.
- [ ] [S] VS Code (linux): Compose (Ext+`/`, `Multi_key`) does nothing in
      the editor: Ext+`/` `- >` types `->`. Works in other apps and in VS
      Code on Windows. Findings 2026-12-09: VS Code runs native Wayland
      (`--ozone-platform=wayland`, no `--enable-wayland-ime`). Before keyd
      the shortcut recorder showed Ext+`/` as "`capslock` chord to
      `keyincomposition`"; with keyd it records nothing (Ext is no longer
      CapsLock, `<I149>` has no DOM key code). Tried without effect
      (2026-12-09, VS Code killed first, after a full upgrade):
      `code --enable-wayland-ime --wayland-text-input-version=3` (both flags
      reach Electron). Probably needs an input method (fcitx5/ibus) for
      text-input-v3; unconfirmed. Ext+`'` sends the `compose` keycode (Menu),
      not Multi_key, so it is no workaround. XWayland (`--ozone-platform=x11`) would not help: the stock X11 keymap
      from `kbd-layout-toggle` leaves `<I149>` unmapped.
- [ ] [M] **AltGr dead-key layer review** (both systems): list what stock
      `us(colemak)` and the Windows Colemak layout put on AltGr / AltGr+Shift,
      keep what is used (ä ö ü ß), re-map the rest to useful text/code symbols.
      Input: DreymaR's Colemak[eD] dead keys. Arrows (→ ← ⇒ ⇐): AutoHotkey
      dropped its AltGr+. , m hotkeys for Compose on Ext-/ (2026-12-09, X11
      sequences `- >` etc.), so the stock AltGr dead keys stay on both systems.
      Same item in `~/git/AutoHotkey/Docs/TODO.md`.
- [ ] [S] **VS Code (personal, synced profile): make it AltGr-safe for
      Windows**, checked and fixed on linux before the profile is ever used
      there. Windows sends AltGr as LCtrl+RAlt, so AltGr+key fires
      `ctrl+alt+key` bindings (found on the work host 2026-12-09: AltGr+S
      gave PgDn instead of ß).
      - [x] `keyboard.mapAltGrToCtrlAlt: true` removed from user settings
        (2026-12-09). It was active on linux too, despite being shown
        dimmed: AltGr+A/S in the editor opened "Select Tab Group" / did
        nothing instead of á/ß. Keep it at its default `false`.
      - Review every `ctrl+alt+…` / `ctrl+shift+alt+…` user keybinding;
        drop the ones Extend covers (page up/down: Ext+J/H). Note
        `keybindings.json` syncs per platform by default
        (`settingsSync.keybindingsPerPlatform`), so check both.
      - Windows side (AutoHotkey) already sends ä ö ü ß as Unicode on AltGr,
        so shortcuts cannot steal them in any app.

- [x] [S] Decide after a few weeks: keep Extend, retire `custom(basic)`, or both
      → keep Extend, on keyd; `custom(basic)` is now the Colemak group (2026-12-09)
- [x] [S] Windows parity: `EXT_TAP := ""` in `~/git/AutoHotkey/Incl/Extend.ahk` (done, 2026-12-07)
- [ ] [M] Re-map the swallowed Extend keys (W G D B K M , . and Ext+`;
      mouse keys removed 2026-12-08, Ext+Z/X/C/V are real Ctrl+keys since
      keyd) to something useful. Ext+R = Super (2026-12-05).
- [ ] [M] Idea: a dedicated **mouse mode** instead of mouse keys on Extend,
      for the rare case without a working mouse: a toggle (sway mode or key)
      under which arrows move the pointer, PgUp/PgDn scroll and 1..n click
      button n. Ext+` is free for it (`noop` in the keyd config).
- [x] [S] VS Code: every Extend key failed on the first press while CapsLock
      was held. Cause: the `capslock z` chord bindings (Undo/Redo) made
      CapsLock a chord prefix. Disabled in `~/.config/Code/User/keybindings.json`
      (2026-12-06), arrows work; Ext+Z undo in VS Code is gone (Ctrl+Z stays).
- [ ] [M] Use Hyper (ISO key) more: non-critical shortcuts in emacs, VS Code,
      sway, maybe zsh/foot. ISO-only, so never for anything an ANSI keyboard
      (notebook) needs. Check first what Electron makes of Mod3
- [ ] [S] ISO key as a second Extend key, or a key for a further layer
- [ ] [L] Extend for pointer devices: gestures, temporary pointer/scroll speed
      change, virtual extra mouse buttons (Ext+Btn1/2/3 → 6/7/8), or a mouse
      thumb button as the layer key. Probably needs libinput/sway config or an
      evdev remapper, not XKB
- [ ] [M] **VS Code navigation keys mirroring sway** (idea 2026-12-10, rough):
      bindings for focusing and moving editors, groups, panels etc. that follow
      the same pattern as the new sway workspace/container bindings
      (`docs/reference/sway-window-management.md`), with different modifiers.
      Builds on the recent changes: the new sway key pattern, and Extend on
      keyd now working almost fully in VS Code/Electron (only Compose is
      missing, which is fine). Mind the AltGr-safe item above when choosing
      modifiers.

## Window Placement & Layout Persistence

Background, with the sway-1.11 source traces behind every claim:
[`docs/reference/sway-window-placement.md`](reference/sway-window-placement.md).

Done 2026-09-30: workspace placement migrated from `for_window … move container
to workspace` to `assign` (the former re-fires on title change after a reload and
on every remap — that was the "window jumps back to its assigned workspace" bug),
and `bin/sway-float-geometry` now brackets suspend to stop floating windows
piling up in the centre on resume
([note](troubleshooting/sway-floating-geometry-on-resume.md)). 2026-10-06: it
also runs as a `watch` daemon, since an output can vanish without a suspend
(monitor standby) and a save without an output used to write an empty state.

Remaining:

Done 2026-09-30: `bin/sway-arrange` ($mod+Alt+x mode: 1 browser, 2 vscode,
3 claude, 0 all) sweeps each app's windows (tiled and floating; only tiled ones
are ordered) onto their mapped workspace and sets the tab
order, from `home/.config/sway/window-map.conf` (rule order = tab order).
Two measurements shaped it: a VS Code title is still **null** at `window::new`,
so per-folder placement can never be a rule; and `move container to mark`
inserts after the mark, so ordering needs no `move left/right` walking.
Grouping into a tabbed container needed no code — `workspace_layout tabbed`
already does it.

- [ ] [M] Two sibling tabbed containers on one workspace (ws3: code tabbed
      left, browsers tabbed right). `workspace_layout tabbed` puts every child
      of a workspace in ONE tabbed container, so a newly built container lands
      *inside* it rather than beside it (measured). Needs a per-workspace
      `workspace_layout` override, or building the split above sway's automatic
      container. This is the one piece of the original "place + tab + order"
      goal still done by hand.
- [ ] [S] Ordering across two apps sharing a workspace is only sweep order —
      `sway-arrange` orders each app within itself; the later-swept app gets the
      later tabs (`[rules]` block order decides `0`/`all`). Interleaving is not
      expressible.
- [x] [M] Show which level is selected: `bin/sway-focus-path`, a waybar module
      in place of `sway/window` (2026-12-01), see
      `docs/reference/sway-window-management.md`.
- [ ] [M] Trial of the WASD shortcut set (since 2026-12-05): directions on
      `a w r s` (QWERTY keycaps A W S D), `mod` = selection and structure,
      `mod+Alt` = the window, arrows (also Extend n/e/i/u) = new split level.
      Key map and rationale: `docs/reference/sway-window-management.md`.
      Decide after some weeks of use; adjust whatever does not stick.
      - [ ] Check on real keys: `--to-code` letter bindings (also in the QWERTY
            group via Scroll_Lock), `mod+Left` etc. via Extend+R+N (rollover
            of five held keys).
      - [ ] Port to `home/.config/sway/wslg/config` (own direction variables,
            mode-based) and AutoHotkey on Windows (`~/git/AutoHotkey`), so the
            muscle memory is the same on both.
      - Dropped with the set: `mod+h`/`mod+v` (layout splith/splitv),
        `mod+Shift+h`/`mod+Shift+v`/`mod+Shift+u`, `mod+Alt+z`, `mod+Alt+t`,
        `mod+Shift+b`, `mod+p`, `mod+Shift+s` (stacking), all arrow-key
        duplicates of the letter directions. Geometry save/restore moved into
        the `mod+x` mode (`g`/`G`), border to `mod+Alt+b`.
      - Free for later: `mod+w`/`mod+r` (+Shift), `mod+q`, `mod+g`,
        `mod+Shift+<arrow>`, `mod+Alt+d`. `mod+Shift+r` stays free on purpose:
        the MX Mechanical's Fn+F8 sends it when Solaar's divert is lost.
- [ ] [S] Only if `mod+f`/`mod+Shift+f` plus the path in the bar still means too
      many key presses: a separate mode (e.g. on the free `mod+q`) to jump to a level (`c`
      window, `t` topmost container, `d` desktop/workspace, digits per level).
      Not `mod+f` itself as a mode: only a mode's own bindings work inside it.
- [ ] [M] `bin/sway-layout` — snapshot/restore the container tree of
      **already-running** windows: workspace, nesting, `tabbed`/`stacked`, order,
      split ratios. Never relaunches anything, so `con_id` matching is exact
      within a session and there is no cross-boot identity problem. Build it with
      `splith`/`splitv` + `move` + `focus` + `layout tabbed`, and
      `resize set <n> ppt` applied top-down shallowest-first with the last child
      left unsized. There is no `append_layout` in sway (PR #3022 closed
      unmerged, 2020), so no placeholder/swallow shortcut exists.
- [ ] [L] Only if the above proves insufficient: relaunch + cross-boot matching
      via a hand-curated title-regex map, along the lines of `sway-layout` (Go)
      or `sway-session-restore`. Note up front that this **cannot** be fully
      automatic for VS Code and browsers — they serve N windows from one process,
      so `/proc/<pid>/cmdline` cannot say which window is which.
- [ ] [S] Evaluate `window_type=dialog` and `shell=xwayland` in
      `70-window-rules.conf`. `window_type` is the generic "is this a dialog"
      handle and would collapse the per-dialog rules; `shell` is a cleaner
      XWayland discriminator than maintaining paired `app_id`/`class` twins.
      Overlaps the `class` → `app_id` switch that winewayland forces (see the
      *Clipboard* subsection above).
- [ ] [S] Remaining `assign` gap: a genuine unmap/remap still re-fires the rule
      (`view_unmap()` clears the per-view executed-criteria list), so an XWayland
      window that remaps can still jump back. A full fix needs an IPC daemon that
      marks manually-moved windows and refuses to re-place them. Deferred —
      `assign` covers the common cases.
- [ ] [S] Watch sway/wlroots for `xdg-session-management-v1` (already in KWin
      6.4 and Mutter). It solves window identity across restarts properly and
      obsoletes most of the above.
- [ ] [S] Confirm the `after-resume` restore timing over a few real suspend
      cycles; raise `--wait` before reaching for a `sleep` if windows still land
      centred.

# 4. Dotfiles Linking Enhancements

Current implementation documented in `docs/linking-system.md`. Low priority; revisit only if requirements change.

## Host-Specific Configuration

- [ ] [M] Commands that must never run as root: `mount-all`, `unmount-all` and
      similar. The `/srv/*` mounts are user-level on purpose (user can read/write,
      ownership and modes stay intact); root interaction can mix those up.
      2026-11-07: `unmount-all` as root on puppet unmounted vital filesystems and
      forced a reboot. Find where they are defined, then pick per command:
  - guard inside the code (`(( EUID == 0 )) && exit/return 1` with a message), or
  - do not define/expose it at all in root's shell (precondition at load time).
  Then audit for other candidates (anything that mounts, chowns or chmods
  user-level trees) and check `tools/profiles/root.list` does not pull them in.

- [ ] [M] Implement a clean host-specific override mechanism (replaces ad-hoc `_overrides/`):
  - Option A: Conditional loading in `.zshrc`/`.bashrc`: `[[ -f ~/.zshrc.local.$(hostname) ]] && source ...`
  - Option B: Extend `link-config.conf` to define host-specific sync directories per hostname
  - Option C: Adopt chezmoi if multi-host templating becomes complex (currently single-user, single-host focus)
- [ ] [S] Host-specific opt-out for global AI agent instructions (work PC): skip linking
  `home/.claude/rules/` + `home/.copilot/` and/or leave `COPILOT_CUSTOM_INSTRUCTIONS_DIRS`
  unset there, so personal conventions (esp. commit messages — Gerrit at work) don't leak into
  work repos. Could reuse the host-override mechanism above (e.g. per-host `.linkignore` entries).
  See `docs/agent-instructions.adoc`.

## Extensibility

- [ ] [M] Add support for symlink groups (e.g., `gaming-tools`, `work-setup`) that can be toggled on/off
- [ ] [S] User-level override config (`~/.dotfiles-link-local.conf`) for personal customizations
- [ ] [S] Dry-run mode that estimates space impact (useful on constrained systems)

## Observability & Debugging

- [ ] [S] **`--dry-run` must report pending work.** It currently prints
      `Dry-run completed successfully. No changes were made.` and nothing else,
      even when links *are* missing — the pending creations only show under
      `-vv`. Found 2026-09-28 on puppet: the tokyo-night starship prompt was not
      active because `~/.config/starship.toml` had never been linked, and a plain
      `--dry-run` reported nothing wrong while four symlinks were pending
      (`starship.toml`, `_starship-preset-test`, `lib/env-saito.sh`,
      `lib/env-11001001_org.sh`). A dry run whose whole purpose is previewing
      work should summarise it by default: *N to create, N to replace, N stale to
      remove*, with the list. Same class of silent inertness as
      `check-release-updates` never being scheduled (§7) — the tool existed, ran,
      and said nothing.
- [ ] [S] Consider a `--verify` / status mode for the same reason: answer "is
      this host fully linked?" without a dry run and without `-vv` parsing. Would
      have surfaced the drift above at any point in the weeks it existed. Folds
      naturally into the checksum-verification item below — one command answering
      "is this host correct?" beats two.
- [ ] [M] Add optional JSON output mode (`--format=json`) for automation/dashboards
- [ ] [S] Checksum-based verification to detect if a symlink target has been modified on disk vs. repo
- [ ] [M] Optional hook system: `run_before_link()` / `run_after_link()` for custom setup steps

## Documentation

- [ ] [S] Add troubleshooting guide to main README linking to `docs/linking-system.md`
- [ ] [S] Document recovery from accidental file deletions using the backup copies
- [ ] [S] Consider `.nolink` as a more discoverable alternative to `.linkignore` (low priority)

# 5. Archived Scripts Backlog

Scripts in `_archive/` awaiting individual evaluation: keep as-is, update/rewrite, find a modern alternative, or delete.

- [ ] [S] `audio-volume.sh` — Toggle mute/volume via hotkeys. Likely superseded by `bin/media-keys`; confirm full overlap then delete.
- [ ] [S] `gallery.sh` — Static HTML image gallery with JPEG thumbnails (2005). Evaluate against modern alternatives (sigal, thumbsup).
- [ ] [S] `getbyext.sh` — Fetch media files by extension via wget (2001). Compare with `bin/getbyext`; delete if redundant.
- [ ] [S] `pdfprint.sh` — Print PDF/PS with n-up and duplex via `psnup` (2003). Check if still functional; evaluate cups/lp alternatives.
- [ ] [S] `backup2ftp.sh` — Copy backups to FTP server (2010). Consider replacing with rsync/sftp/rclone if FTP backup is still needed.
- [ ] [S] `wget-mp.py` — Parallel wget in Python 2 (2010). Evaluate against `bin/wget-p` and modern alternatives (aria2c).
- [ ] [S] `clear-cache.sh` — Clear local caches and temp files (2011). Cache paths likely stale; review and update or delete.

# 6. Git & Cross-Host Workflow

## Auth: move own repos to SSH with dedicated per-host keys

Current state: the dotfiles remote (and other own repos) use **HTTPS with a
shared "saito" PAT**, copied by hand to saito, the vserver, and sometimes work,
and left in plaintext via a repo-local `store` helper (`~/.git-credentials`).
The credential *cache* was an ad-hoc "stop asking me" workaround. One token
reused everywhere = large blast radius; manual copying; plaintext at rest.

Target: **SSH for own repos, with a dedicated key _file_ per host** — not agent
forwarding, which keeps breaking on WSL/dev-containers and depends on a
long-lived setup that never quite stays working. Each host's public key added
to the GitHub account (or a per-repo deploy key). Then: no PAT, nothing to copy,
per-host revocation, works headless.

**Progress (2026-08-15, puppet):** `dotfiles`, `AutoHotkey` and `notes` all use
SSH remotes here, verified with `git pull` (and `push` for `dotfiles`), and
`~/.git-credentials` is gone on this host. Remaining hosts untouched.

Deliberate deviation from the "key file per host" target above: there are **no
key files in `~/.ssh`**. The ed25519 keys live in KeePassXC and are published to
the session SSH agent by its agent integration. This is not agent *forwarding*,
so the objection above does not apply — and it is arguably better than key
files: encrypted at rest in the vault, and revocable from one place. Open
question is only whether the remaining hosts follow the same model.

**Progress (2026-10-10, saito):** `notes` only, for the unattended
`notes-sync.timer`: a dedicated passphrase-less key
`~/.ssh/id_ed25519_github_notes`, added on GitHub as a **write deploy key
scoped to cbaoth/notes**, used through the ssh alias `github-notes`
(`IdentitiesOnly yes`; remote `git@github-notes:cbaoth/notes.git`). Interim
until the repos move to Forgejo; then the key needs adding there instead.

**Progress (2026-12-11, saito):** `dotfiles` uses SSH (switched 2026-12-10; the
saito PAT has expired). Without agent forwarding the local `~/.ssh/id_ed25519`
is used, cached for 8h, see *Client side* in `docs/setup/ssh-hardening.md`.

- [ ] [M] Generate a dedicated ed25519 key per remote host (saito, vserver,
      WSL@work); add each to GitHub; retire the shared PAT.
- [~] [S] Switch own-repo remotes from HTTPS to SSH
      (`git remote set-url origin git@github.com:cbaoth/<repo>.git`).
      Done on puppet; still to do on motoko, saito, vserver, work.
- [ ] [S] vserver: account-key vs. a write **deploy key** scoped to only the
      repos it needs (it may push notes back). Narrower is better.
- [ ] [S] Remove the plaintext `~/.git-credentials` / repo-local `store` helper
      once SSH is in place.
- [ ] [S] WSL: local key file over agent forwarding (the fragile path). Real
      work identity/paths live in `~/notes`, not in this public repo — the
      `includeIf` template in `home/.gitconfig.local.example` is ready.

## Automated cross-host file sync (deferred)

For now, cross-host coordination = git (dotfiles + `~/notes`) as the bus, plus
`bin/hsync` (rsync wrapper) for blobs. That is likely sufficient.

- [ ] [S] Evaluate **Syncthing** for continuous, bidirectional saito<->vserver
      (and maybe desktop) sync of a shared working dir. It sidesteps the
      NordVPN-inbound problem via relays and needs no manual trigger, but wants
      install + device pairing on both ends. Revisit if `hsync` proves too manual.

## Docker & Devcontainers

Pattern and current state: `docs/setup/devcontainer.md`.

- [ ] [M] Port `~/git/cb-voice-lab` to the reference Dockerfile (uv instead
      of conda, `system-setup --profile container`).
- [x] [M] Port `~/git/web-tools-container` the same way (2026-11-01: plus
      `24-yt-dlp` and ffmpeg; conda, deno, nodesource, openvpn3 dropped;
      verified on motoko, `0 changed` on a dry-run inside).
- [ ] [S] Run web-tools-container on saito (`dcup` + `dcsh` in tmux, or its
      compose service); symlink `~/container/web-tools` to the bulk storage
      first if downloads should land there.
- [ ] [M] `setup/` module for nvidia-container-toolkit (GPU devcontainers:
      cb-voice-lab TTS server, `runArgs: ["--gpus=all"]`).
- [ ] [S] Docker prune helpers once the need shows (old `vsc-*` images pile
      up GBs: `docker system df`, `docker image prune`).
- [ ] [S] Grow the `d*`/`dc*` shortcuts from real use; per-repo ones only if
      a repo is used often enough.
- [ ] [S] Shared base image in the Forgejo container registry, if the
      per-repo builds get slow.
- [ ] [S] 26.10 (interim release) container variant, if a desktop-only
      issue needs a clean box.

## Quick Notes

Just some quick unrefined notes, before I forget:

- `bin/bt-audio-reset` fails when no profile is active
  - `ERROR: card 'bluez_card.AC_80_0A_15_0E_96' has no active A2DP profile (currently: off)`
  - example scenario (with WH-1000XM4):
    1. start voice input in vscode github copilot chat -> switches to HSP/HFP MSBC
    2. stop voice input -> switches to off (instead of back to the best A2DP profile)
  - potential fixes:
    - instead of resetting, which could reset to an undesired profile like in this case off, choose the best possible profile for the device. i assume there is a way to identify it, or potentially some kind of default for hifi stereo audio output. if not consider some kind of lookup (which profiles do exist) and choose the best from a predefined (hard coded list). simplest but least desirable case: hard code A2DP SBC-XQ (works for WH-1000XM4 at least).
    - check the github copilot chat extension behavior: why does it behave this way? can the behavior be changed?
  - hints:
    - the script is used by a sway shortcut (`home/.config/sway/config.d/40-keybindings.conf`)
    - i verified that the claude code extension, opposed to copilot, always selects A2DP SBC-XQ after turning of voice input, no matter which profile was active before initiating voice input (including off). so it seems to choose the best profile automatically, which is the desired behavior (at least for WH-1000XM4)
- [ ] Audio input problems on motoko, found 2026-12-01 (parked, all unconfirmed)
  - Sennheiser Momentum 5: the headset mic (HSP/HFP) never comes up. Every
    switch to the headset profile fails right away (`spa.bluez5: Failure in
    Bluetooth audio transport`, kernel `hci0: SCO packet for unknown
    connection handle`), WirePlumber falls back and the card can get stuck
    on profile `off` (no output device; fix: `pactl set-card-profile
    bluez_card.<MAC> a2dp-sink`). A BT restart and headset power cycle did
    not help. Suspects: multipoint (a second device holding the HFP link),
    the headset firmware, the MediaTek adapter (`0489:e10a`, logs "Enhanced
    Setup Synchronous Connection … not supported" at boot). Test with the
    second device disconnected first. pavucontrol's input-level meters open
    the BT mic and can trigger the switch themselves.
  - WH-1000XM4 + Claude Code dictation: works once if the stream is moved to
    the headset mic by hand in pavucontrol; after the headset goes back to
    A2DP, the next dictation gets no signal although the stream still names
    the headset. The default-source flag also drops on every profile switch.
  - C922 webcam mic delivers digital silence (every sample 0, at +50 dB,
    unmuted, capture switch on, stream running), also after a USB replug.
    Next: test on the Windows work PC to tell hardware from Linux.
  - Vocalinux 0.18.2 deadlocks when the mic stream stalls (here: the failed
    HFP link): `_record_audio` calls `source.read_chunk()` while holding
    `_buffer_lock`, `stop_recognition` gives up the 2 s join and then blocks
    on that lock forever, freezing the UI and D-Bus (`vocalinux --toggle`
    times out). Only `kill` helps. Worth an upstream report; append to
    `docs/troubleshooting/vocalinux-ptt-stuck-recording.md`.
  - Scarlett 2i2 (connected 2026-11-30) had become WirePlumber's configured
    default sink (`~/.local/state/wireplumber/default-nodes`), so volume keys
    and the BT fallback went to it. Reset by `pactl set-default-sink` to the
    headphones; unplug it or set its profile off if it creeps back.
- evaluate if our custom dotfiles linking system is still the best option for all hosts
  - consider that i would like to have at least a minimal root user setup as well, which is currently not the case. i tried to use the dotfiles repo for root, the basics seem to work, but i think it's a bad idea unless we clearly separate certain things, ensure that no canonical paths to user space are used, and ensure that shell scripts and such are safe to run with root permissions (mostly not designed for that purpose, might be dangerous, mess with file permissions, or similar).
  - i had juast a very brief look into the following tools, there might be more, but i think they are worth a look and evaluation. all "claims" are just anecdotes i read online, vague from memory (so not necessarily accurate):
    - [chezmoi](https://www.chezmoi.io/) - seems to be the pretty popular, but i think it may be a bit overkill for our use case (as far as i understand it).
      - e.g., we don't need templating for example (single user + root, no enterprise setup), no extra key management (unless it can be a reasonable addition to keepassxc and gnome keyring). while the encryption feature seems nice, it may be overkill as well (we try to keep sensitive data out of this repo, i'm considering making the repo proviate which would at least lower the risk of data leaks; but whatever we do, there is always the risk of e.g. some app writing a sensitive token into a config file that is tracked by git).
    - [yadm](https://yadm.io/) - seems to be more minimalistic than chezmoi, but also less popular. a single comment i read claims, that it uses tools that are no longer maintained. but i also read that it uses common gnu/linux tools only, which makes it future proof.
      - https://github.com/yadm-dev/yadm (assuming that's the official and best maintined repo) - last commit bbb58e (as of 2026-09-19) was over 1 year ago at 2025-03-23, so it seems to be not very actively maintained it seems.
    - [nix home](https://nix-community.github.io/nix-home/) - seems to be a bit more complex, but also more powerful. i saw some github repos of people who migrated from chezmoi to nix os or nix home (+ ansible), and they seemed to be happy with the decision.
      - regarding nix: some say that nix os in particular (not an option for me, at least right now) is great, after a steep learning curve, while others say that it is great as long as it works, but as soon as something breaks, it can be a nightmare to fix plus it needs a lot of disk space due to the way it works.
      - regarding ansible: we setup our own system-setup scripts. i have some experience with ansible (not a lot, and some time ago), but if it is still considered a good and modern option, it might be worth a second look. considering that at least nix os seems to combine both in one.
  - related things to consider, if not already covered by the current solution, or a potential future solution (open topic, see previous point:
    - orphan pruning of symlinks (see `tools/link.sh`), potentially empty dirs as well (this can however be dangerous, unless we know that i dir is only used for dotfile repo purposes).
    - potentially an uninstall option, to remove all symlinks (and other fs objects that were created by the dotfiles setup, and that can safely be removed)
- [ ] quicknote: mobile voice/AI notes to saito (sftp), ingest via `quicknote --stdin --at <mtime> --suffix mobile` (or an `inbox/_incoming/` drop dir) _(2026-10-05)_
  - the backend already supports --at/--suffix; only the transport and an ingest loop are missing

# 7. System Updates — Reminders, Auto-Update & Release Upgrades

**Planned 2026-11-08, build in progress.** Goal: stop relying on memory to
keep software current across hosts. Two scopes, with different answers:
**package/app updates** (below) and **Ubuntu release upgrades** (own
subsection at the end) — the latter is the one that can silently strand a host
on an unsupported release.

**Decisions (2026-11-08).** Auto-apply where breakage is cheap, report the rest
once, and keep one fixed apply command:

| Source | Policy |
| ------ | ------ |
| apt security | unattended-upgrades on all hosts |
| Browsers and VS Code (desktops) | auto, via extra origins; all channels including nightly/unstable |
| flatpak (system + user) | auto |
| nix profile, `uv self update`, `yt-dlp -U` | auto, weekly user timer |
| Node (fnm) | auto within the installed major, never `fnm install --lts` (it crosses majors); notify on major bumps and EOL lines only |
| zinit, rustup | report |
| Containers on servers | report only; `docker-image-check`, later with endoflife.date |
| Devcontainers | warn on the age of the `system-setup` layer, not the image date: 30 days, 14 for Node-heavy ones |
| AppImages | report age only, later |

Build order:

- [x] [S] Quick fixes (2026-11-08): saito auto-upgrades, `docker-image-check`
      on the vserver, flatpak catch-up on motoko, `pkgu` really upgrading apt.
      puppet is out of service; catch up everything when it returns.
- [ ] [M] Idempotent `setup/` module for the auto-apply rows above.
- [ ] [M] One cached check per ecosystem (`~/.cache/cb-updates/<name>`, user
      timer); `pkgu` / `pkgu <name>` applies and clears the entry. Warn when the
      cache itself is stale, so a dead timer cannot look like "all good".
- [x] [M] Login signal (2026-11-16): `~/.hushlogin` silences the MOTD; the zsh
      welcome is dimmed and adds colored lines only for a pending reboot (red
      after 3 days), failed units, held security updates and local mail. The
      update count is apt's cached MOTD value and can disagree with
      `apt list --upgradable`; the per-ecosystem cache will replace it.
      On saito and the vserver `/run/reboot-required` is empty, which is why
      the stock MOTD never showed the restart notice there.
      Fixed 2027-01-01: the alerts never ran (`IS_DOCKER` is set to `false`, not
      empty). They now show in every interactive shell, count apt updates live
      and report held updates and an NVIDIA module/library mismatch.
- [ ] [M] Reboots: automatic on the vserver (no LUKS, containers restart
      themselves), report only on saito and the desktops (LUKS needs a person).
- [ ] [M] ntfy only for security, severe or urgent topics. Done 2026-11-16:
      netdata reboot alert delayed 72h (`/etc/netdata/health.d/reboot.conf`, a
      full copy of the stock file), `caddy-catchall` dropped from the fail2ban
      alert, vserver postfix fixed (it failed at every boot). Still open:
      `notes-sync` should alert only after repeated failures, the saito-side
      Forgejo check only after a few minutes, and a fail2ban action plan that
      decides which numbers are worth a push.
- [ ] [S] Later: AppImage ages, Nextcloud `occ update:check` (the image tag does
      not cover `custom_apps`), per-service "re-check on upgrade" notes.

Project dependency updates are a separate topic: the repos are on Forgejo, which
has no Dependabot, so Renovate (timer on the vserver or Forgejo Actions) is the
likely answer.

**Trigger (2026-09-24):** the Tailscale client on the vserver (11001001) was
outdated without anyone noticing. It only came up because `tailscale get
operator` failed with an unknown subcommand; `sudo tailscale update` fixed it.
Without that accident it would have stayed outdated for a long time.

**Trigger (2026-09-28):** puppet (notebook) was found running **Ubuntu 25.10
(questing), two months past EOL** — no security updates since July 2026. It
surfaced only because `foot.ini`, written against foot 1.25 on motoko, failed
on puppet's foot 1.21 (`[colors2]` and `color-theme-toggle` rejected,
`foot --check-config` exit 230). Nothing was tracking the release itself.
Upgraded to 26.04.1 the same day.

**Current state, as far as known:**

- Only **apt** is auto-updated, via unattended-upgrades (verified 2026-11-08:
  active on motoko, puppet and 11001001; saito was missing its
  `20auto-upgrades` switch). Options and the "fold into bedtime-shutdown" idea
  are in [docs/setup/unattended-upgrades.md](setup/unattended-upgrades.md).
  Third-party repos (Tailscale, browsers, Netdata) are not in the allowed
  origins.
- **flatpak**: several desktop apps, practically never updated unless an app
  prompts or something breaks.
- **snap**: rarely used, but present.
- **Containers** (docker on saito and the vserver): images updated only by hand.
  - Pinned to exact versions on purpose, so an update is an edit plus a
    `compose up -d`, never a surprise. What is missing is the *notification*
    that a new release exists — the pin means nothing tells you.
  - **A container upgrade can carry a checklist item**, not just a new tag:
    SilverBullet runs with `user: "1000:1000"` only because 2.10.0 silently
    ignores `PUID`/`PGID` (the rust rewrite dropped the setup shim). If a later
    release restores it, that line can go — and if the workaround ever stops
    working, the space fills with root-owned `.md` files that SilverBullet and
    `sb-sync` then cannot write. So whatever mechanism reports new images
    should be able to carry a per-service "re-check this on upgrade" note.
    Details: `~/notes/systems/11001001/silverbullet.md`.
- **Software outside package managers** (software with their own update features,
  static binaries, vrious package managers, etc.), e.g.:
```bash
# should work unless it is installed via deb package, which it should not
yt-dlp --update

# zsh plugin manager (--all is implied by default)
# note that per repo the git log is shown using a pager (per default)
# in this case (other may exist) it might be helpful to check for fatal git errors (e.g. "fatal: Not possible to fast-forward, aborting.") since from what i can tell, the zinit command still success in such a case.
zinit update

# claude code cli may notify, and i'm not sure what happens when updating while instances are running (update may exit, not sure)
claude update   # Claude Code

# npm update npm -g  # nodejs `node`, `nvm`, 'npm`
# presumably best to only use fnm where possible instead of installing a single nodejs version into a fixed location in home
fnm install --lts && fnm default lts-latest` (no update iirc, but install, and maybe uninstall e.g. the previous version?)

# at least assuming the user is tailscale operator (see `tailscale get operator`, either `cbaoth` or empty), which should be the case on desktop and notebook, but is currently not the case for servers (saito, vserver).
tailscale update

# python pip: `pip install --upgrade pip` (or `python -m pip install --upgrade pip`) but wouldn't work with system python (deb package), so unless conda, venv, or similar is currently used (not done by default), this may be worth an alias but presumably not an auto update mechanism. also consider that from what i know `uv` should always be the prefered method nowadays.
uv self update

# rust/cargo
rustup update

# rclone on saito: official static binary in ~/.local/bin (Ubuntu's 1.60 is too
# old for bisync, which drives the Nextcloud replica). `--check` only reports,
# so it suits a reminder; self-updating in place needs no sudo. Run it between
# timer runs (rclone-bisync@*.timer): replacing the binary mid-sync is untested.
rclone selfupdate --check
rclone selfupdate
```
  - One exception is `nix`, which prints a "MOD" message when opening a new shell, or connecting remotely via SSH. Which can be a bit annoying at times (rather regularly, maybe a weekly or bi-weekly cadence would suffice), but at least it is a reminder. Auto update would surely be convenient, if it can be done reliably and safely (e.g. weekly cron/timer early in the morning, or on next startup when the system was down, which is likely the case for desktop and notebook).
- **Ubuntu release upgrades**: nothing tracks them at all — see the subsection
  below. `bin/check-release-updates` exists for exactly this and is inert
  (never scheduled, and blind on non-LTS).
- There is no regular habit of checking for updates. In practice updates happen
  only when a tool nags or when something breaks or is missing.
- Existing helpers: the `pk*` shell functions/aliases (e.g. `pku` updates apt,
  snap and flatpak in one go). They only run when invoked by hand.
- Consider that some updaters may install script snippets into .zshrc, .bashrc, .profile, or similar. this should be avoided since the current config should already handle these cases. And there is a presumably low risk, that an update requires a change in the way the tool environments are set up.

On a somewhat related note, it would be good if there were some kind of install mechanism for at least some of the tools mentioned above (vs. searching online), since it's usually just a `curl | bash` or similar command that could easily be added to a script or alias. Examples:

```bash
# https://docs.astral.sh/uv/getting-started/installation/
curl -LsSf https://astral.sh/uv/install.sh | sh

# https://github.com/Schniz/fnm
curl -fsSL https://fnm.vercel.app/install | bash

# https://github.com/DeterminateSystems/nix-installer
curl -fsSL https://install.determinate.systems/nix | sh -s -- install

# https://doc.rust-lang.org/cargo/getting-started/installation.html
curl https://sh.rustup.rs -sSf | sh

# https://github.com/VocaHQ/vocalinux/blob/main/docs/INSTALL.md
# done (2026-10-14): system-setup 33-vocalinux (VOCALINUX_UPDATE=1 to update), see docs/setup/vocalinux.md
curl -fsSL https://raw.githubusercontent.com/VocaHQ/vocalinux/main/install.sh -o /tmp/vl.sh
bash /tmp/vl.sh
# note: snap may be an option in the future (iirc still in review, thus old version or manual download only), in which case auto update would be convenient.
#   at the the time of writing this, using the installer script is the recommended way
#   flatpak and appimage exists as well, afaik both with manual update only


```

For these it might be sensible to reference the official install doc or repo page so the user can have quick look to confirm that the install procedure is still the recommended one. Or alternatively just show or open the url (basically a bookmark instead of a adding the code to our repo). On the other hand we already have a few such cases (e.g. `bin/ffmpeg-install`, `setup/modules/27-wine.sh`, `setup/modules/35-tailscale.sh`, and more).


**Ubuntu Pro (free personal subscription, 2026-09-27):** attached on motoko,
saito and 11001001 (`sudo pro attach <token>`, then `apt update` +
`full-upgrade`): ESM Apps/Infra security updates plus Livepatch (snap).

Interim hosts need no Pro: ESM covers LTS only, so the token was removed from
motoko and puppet (2026-11-08).

**Questions for the session:**

- [ ] [L] Inventory per host (puppet, motoko, saito, 11001001): what is installed
      from which source, and how does each source update today?
- [ ] [M] Where is auto-update safe and reasonable (e.g. flatpak apps on
      desktops, security-only on servers), and where should it stay a
      reminder only (e.g. containers with state, anything on the public vserver)?
- [ ] [M] Native options first: unattended-upgrades origins, flatpak's own
      update timer or GNOME Software, snap refresh (already automatic?), and
      container options (Watchtower or similar; or just a "newer image
      available" check).
- [ ] [M] Reminder channel: login/MOTD message, zsh startup hint, waybar/tray
      indicator on desktops, ntfy (already used for Netdata alerts; see
      [docs/setup/monitoring.md](setup/monitoring.md)), or a periodic report.
- [ ] [S] Review the `pk*` functions: keep, extend (flatpak/snap/containers/
      non-package tools), or replace with whatever comes out of this.
- [ ] [S] If parts are idempotent: `setup/` module(s) plus a `docs/setup/` note,
      as usual.

## Ubuntu release upgrades (added 2026-09-28)

**Policy (decided 2026-09-28):** desktop and notebook (motoko, puppet) track
the **interim** releases — recent kernels and drivers for current hardware are
worth the 9-month cadence, and past breakage has been rare and manageable under
no time pressure. Servers (saito, 11001001) stay on **LTS**: containers have
removed the old reason to chase runtime versions (PHP and friends no longer need
backports or manual installs), and services being down under time pressure is a
far worse trade than a cosmetic desktop glitch. motoko's current `Prompt=lts` is
an artifact of 26.04 being an LTS, not a decision.

What the interim half of that policy costs, and therefore needs:

- **Interim releases get no Ubuntu Pro ESM.** ESM covers LTS only, so the
  attached Pro account is worth nothing on an interim host. Miss the upgrade
  window and there are *zero* security updates — precisely what happened to
  puppet.
- 26.10 (stonking) releases **2026-10-15** and reaches **EOL 2027-07-15**.
  For comparison, 26.04 LTS is supported to 2031-05-29 (ESM 2036-04-23).
- Upgrades are **sequential**: from 26.04 only 26.10 is offered; 27.04 cannot be
  reached without passing through 26.10. Skipping an interim release is not an
  option, only delaying it.
- Every release bumps the **codename-pinned third-party repos**. puppet carries
  ~19 apt sources; winehq, netdata, tailscale and the Launchpad PPAs
  (safeeyes, ulauncher, cryptomator) are per-series, while the browser/vscode
  ones pin a fixed `stable` suite and only need re-enabling. Small PPAs are
  also likeliest to lag on an interim release. `do-release-upgrade` disables all
  of them, so this is a 9-monthly chore on interim hosts instead of 2-yearly.
- **Cross-host config skew stops being incidental.** With desktops a release
  ahead of the servers, any dotfile written against the newer package breaks the
  LTS hosts — the flat symlink layout has no per-host layer. foot.ini is the
  first case; the version guard in `lib/aliases-linux.sh` is the pattern that
  handles it, and foot's `include=` is an escape hatch where a guard will not do.
- Worth knowing for the risk assessment: the churn on interim releases has moved
  from application versions down into **core userland** — uutils coreutils,
  findutils, diffutils, sudo-rs, and dbus-broker replacing dbus-daemon in 26.10.
  That is the layer this repo's scripts and configs *are*, so breakage now lands
  closer to home than the old "newer Firefox" tradeoff suggested. The uutils
  guard is first-hand evidence; it cost three lines, but it was not free.

Tasks:

- [x] [S] **Manage `Prompt=` in `/etc/update-manager/release-upgrades`.**
      **Done 2026-09-28:** `setup/modules/05-release-upgrades.sh`, keyed to
      `st::profile` — desktop → `normal`, server/wsl → `lts`. `wsl` is grouped
      with the servers on purpose (work machine); flip it in the module if that
      changes. Note `docs/setup/release-upgrades.md`. Ties into §8 *Per-host
      profile override* — a host pinned to the wrong profile flips its upgrade
      channel, which is now a real consequence rather than a cosmetic one.
      Confirmed while writing it: the 25.10 → 26.04 upgrade **rewrote** puppet's
      `Prompt=normal` to `lts` on its own, which is the argument for managing it.
- [x] [M] **Fix the EOL check in `bin/check-release-updates`.**
      **Done 2026-09-28.** It was worse than the "non-LTS blind spot" recorded
      here earlier: `pro security-status --format json` has **no `eol_date` field
      at all** (verified on 26.04 with Pro attached), so the LTS path read
      `"null"` and compared `"2026-09-28" > "null"` — false, since `2` sorts
      below `n`. The EOL warning therefore could not fire on *any* host, and the
      non-LTS branch skipped it explicitly on top. Now uses
      `ubuntu-distro-info --days=eol` (distro-info-data: offline, and correct for
      interim releases), warns `CRU_EOL_WARN_DAYS` (default 60) *ahead of* EOL,
      and exits `2` when action is needed so a timer or MOTD hook can key off it.
      Also fixed in passing: the root requirement was unnecessary and blocked
      exactly the unattended use this needs (nothing here writes anything);
      `-v` could not actually be repeated despite the help saying so; and the
      release-name parse kept the quotes and dropped the `LTS` suffix
      (`'26.04.1` instead of `26.04.1 LTS`). Added `-q/--quiet` for timers.
- [ ] [M] **Schedule it.** Still nothing runs `check-release-updates`
      periodically — no cron, no timer, no module — which was the actual cause of
      the puppet incident, not the script's logic. Now that it no longer needs
      root, a **user** timer is on the table alongside a system one, which makes
      reaching the desktop user's session easier. Blocked on the channel decision
      below; the two should be designed together rather than bolting a timer onto
      an undecided output path.
- [ ] [S] Decide the reminder channel for release EOL specifically. It needs a
      louder one than "a newer package is available" (see *Reminder channel*
      above): the deadline is fixed, known months ahead, and the consequence is
      no security updates at all. `check-release-updates -q` is built for this —
      silent when healthy, exit `2` and a short message when not.
- [ ] [S] Give `docs/` notes a **release dimension**. `hosts:` frontmatter alone
      stops being sufficient once desktops and servers run different releases;
      several notes already treat "Ubuntu 26.04" as an implicit global
      (`docs/setup/dark-theme.md`,
      `system-scripts/nordvpn-ipv6-watcher/README.adoc`, and the `ubuntu-26.04`
      tag on `docs/troubleshooting/uutils-ls-group-directories-first.md`).
- [x] [S] Write up the release-upgrade procedure as a note. **Done 2026-09-28:**
      `docs/setup/release-upgrades.md` — the channel policy, what the interim
      cadence costs, why `Prompt=` is managed, and the post-upgrade third-party
      repo split (codename-pinned vs suite-pinned). Anything host-specific from
      `_local/dist-upgrade-notes.md` still belongs in `~/notes/systems/puppet/`
      rather than `_local/`, which is synced by nothing.

# 8. system-setup — Profiles & Host Targeting

Not urgent; for a later discussion. Context: saito (historically a TV box with
a VNC server) had its desktop purged 2026-09-26 and is now headless, running
the odd GUI app remotely only (xpra). The profile system has to cope with
hosts like that.

- [ ] [M] **Per-host profile override.** Pin a host to a profile (e.g. saito →
      `server`) so `--profile auto` or a mistyped `--profile desktop` cannot
      apply desktop-only steps there. Discuss other use cases (per-host module
      opt-in/opt-out, host-specific values), pros/cons, and how it relates to
      the linking system's host overrides (§4 *Host-Specific Configuration*).
- [ ] [M] **Desktop detection.** `st::is_desktop` now only checks for a
      graphical session (`WAYLAND_DISPLAY`/`DISPLAY`); the `gnome-shell` check
      was dropped (2026-09-24) because leftover desktop packages made servers
      look like desktops. Modules now use the chosen `--profile` via
      `st::profile` rather than guessing again. Open: a fresh desktop install
      may be set up from a TTY/SSH (auto then detects `server`). Goal both ways:
      no server-specific steps on a desktop, no desktop-specific steps
      (e.g. the Tailscale operator) on a server.
- [ ] [S] Revisit the Ansible question (`setup/README.md` *Why bash and not
      Ansible*; also the tool evaluation in §6 *Quick Notes*) if host targeting
      makes the bash runner noticeably more complex.

## Termux: Claude Code via proot-distro (added 2026-12-30)

- [ ] [M] Claude Code does not run in native Termux (no Android build). Try an
      Ubuntu in `proot-distro` inside Termux, without a desktop. Until then:
      DroidDeck on the tablet, or a session on saito.
      Open points, none tested:
  - `IS_PROOT` / `st::is_proot` test for `android` in `uname -r`; proot-distro
    probably fakes the kernel release.
  - Default login is root, so `link.sh` would pick the `root` profile: create a
    user with sudo first, then `--profile proot` for setup and linking.
  - Whether Termux commands can be run from inside the distro.

# 9. SSH / firewall (added 2026-09-23)

See `docs/setup/ssh-hardening.md`; host-specific addresses in
`~/notes/systems/motoko/ssh.md`.

- [x] [S] motoko: add the ufw rules for port 22 (done 2026-09-24, rules
      `[12]`–`[15]` on `wlp14s0`; verify a real login from the notebook)
- [x] [S] saito: run `system-setup 56-sshd` to adopt the managed baseline — the
      hand-written `10-hardening.conf` gets replaced and its `AllowUsers` moves
      to `01-local.conf` automatically (done 2026-10-17, `AllowUsers cbaoth`
      carried over)
- [x] [M] 11001001: adopt the module — rename `01-hardening.conf` to
      `01-local.conf`, keep only the host-specific lines, and update
      `bootstrap-new-server.sh` in the notes repo so a rebuild does not
      reintroduce the old file (done 2026-10-17, see ssh-hardening.md)
- [x] [S] motoko: review ufw rules for KDE Connect `1714:1764`, open from
      Anywhere on every interface (done 2027-01-01: LAN only, on `wlp14s0`)
- [ ] [M] motoko: narrow the ufw rule `ALLOW IN 10.0.24.0/24` (the direct link
      to saito) to the services that link actually carries; SSH from saito must
      stay allowed

# 10. Prompt, Terminal Theme & Shell Startup (added 2026-09-25)

**State:** powerlevel10k replaced by starship (zinit `gh-r`, config
`home/.config/starship.toml`, based on the `tokyo-night` preset + username/
hostname for ssh/root). Remote sessions (detected through sudo/su/tmux by
`cl::is_remote`, plus saito/vserver as a safety net) tint the first segment
amber via a generated `palette = "remote"` copy; root gets a red username and
a red `▲ λ` block on the input line (added 2026-10-07). foot has two palettes,
`theme-dark.ini` and `theme-light.ini` (current picks: their `# Theme:` line),
toggled with `Ctrl+Shift+t`; any other theme can be tried per window with
`foot-theme` (added 2026-10-25, see `docs/reference/foot-themes.md`).

## Terminal palette (foot)

- [ ] [M] Research foot themes + starship presets online and find a combo that
      works as a whole. Constraints learned so far:
  - Pure black background preferred (`000000`); a grey one (foot's default
    `242424`) is not wanted.
  - **`ls` type contrast matters most:** Tokyo Night was rejected on this —
    regular files turn bluish and blur into blue directories, symlinks sit
    in between with no clear hue difference. Tango keeps white files.
  - Light text on mid/bright backgrounds is hard to read (see prompt below).
- [ ] [S] Pick two themes with `foot-theme` (library: `~/.config/foot/themes`,
      or `-d ~/git/iTerm2-Color-Schemes/foot`): a regular one, and a calmer,
      warmer one for evenings / overstimulation. `foot-theme save dark|light`.
      `[colors-light]` counts as the *light* theme for apps querying mode
      2031, so a dark evening palette there may flip such apps to light mode.
- [ ] [S] Consider `LS_COLORS` / `dircolors` tuning if the palette alone
      doesn't give distinct file types.
- [ ] [S] Consider an explicit foot font (`font=FiraMono Nerd Font:pixelsize=12`):
      `monospace` resolves to DejaVu Sans Mono, Nerd Font glyphs only render
      via fallback.
- [ ] [S] Evaluate foot server mode (`foot --server` + `footclient`; units
      `foot-server.{service,socket}` are installed and enabled by the package
      but inactive — sway's `$term` is plain `foot`). Pros: faster window
      startup, one shared font/glyph cache (less RAM). Cons: all windows die if
      the server crashes; config changes need a server restart; windows inherit
      the server's environment, not the launching shell's.

## Starship prompt — build our own, step by step

Liked facets per preset: tokyo-night (current base; left edge "emerges" from
the window border with `░▒▓`), catppuccin-powerline (black text), gruvbox-rainbow
(calm warm tint, prompt on its own line), pastel-powerline (triangular
separators, time segment). Hard requirements: input on its **own line** in a
fixed column; see when it's **not my user** (root/other/ssh) and which host
over ssh.

- [ ] [S] Path segment readability: preset uses `#e3e5e5` on `#769ff0`
      (contrast 2.08). Dark text fixes it: `#1a1b26` → 6.5, `#090c0c` → 7.5.
      Same idea for any light-text-on-bright segment.
- [ ] [S] Prompt character: the old style — a solid block with a background
      color ending in a triangular tip, `λ` inside (or a compact variant);
      color reflects state (error, vi command mode, sudo cached, root).
- [ ] [S] Re-add modules the preset dropped and the old prompt had: exit
      status, command duration, sudo indicator, background jobs, battery
      (notebook; done 2026-11-16), plus language/tool modules beyond the preset's five
      (python, docker, …).
- [ ] [S] Separators: triangles instead of rounded ends (optional; rounded is
      fine for now).
- [ ] [S] Root: decide on a separate, lightweight root shell setup instead of
      root using this repo (see §6 *Quick Notes* — root setup / linking).
- [ ] [S] Drop leftover p10k state once settled (every host):
      `zinit delete romkatv/powerlevel10k` and `rm -f ~/.cache/p10k-*`.
- [ ] [S] WSL / NTFS: starship's `git_status` is very slow under `/mnt/c/...`
      (docs tip). Unverified whether it hurts at work or on motoko's Windows
      side. When on the work PC or Windows: `cd` into a git repo on `/mnt/c`
      and time the prompt (`starship timings`). If slow, either disable
      `git_status` there or set `windows_starship` (needs a Windows-native
      starship.exe); then record the result in `docs/setup/wsl-work.md`.
- [x] [M] Battery indicator, **only on devices with a battery** (puppet).
      Found missing 2026-11-07, when puppet's battery had swollen unnoticed.
      Done 2026-11-16, all built-in modules, which hide themselves without a
      battery (no per-host config needed):
  - starship: `[battery]` in the tier5 segment, always shown, `warn`/`error`
    colours below 30 / 15 % (sysfs read per prompt, < 1 ms).
  - waybar: `battery` module (charging / plugged icons, tooltip with health).
  - tmux: catppuccin + tmux-battery, guarded by `if-shell` on
    `/sys/class/power_supply/BAT*`. It was configured before but rendered
    empty: catppuccin loaded after the `set -agF` lines (also hid cpu/ram).
- [ ] [S] Battery health warning: notify when health drops below ~80 % or the
      battery is not charging on AC below the conservation cap.
- [ ] [S] Maybe: battery in tmux on Android/termux (tmux-battery supports
      `termux-battery-status`, needs the Termux:API app).
- [ ] [S] Maybe: foot `prompt-prev`/`prompt-next` (`Ctrl+Shift+z/x`, jump
      between prompts in scrollback) need OSC 133 prompt marks — check whether
      starship emits them or a small precmd hook is needed.

## Shell startup time

Measured on motoko: ~1.6 s full, ~1.5 s even with `PLUGIN_MODE=skip` — plugins
and prompt are no longer the bottleneck.

- [ ] [S] `.common_env`: cache `determinate-nixd completion zsh` output to a
      file, regenerate only when the binary changes (**0.6 s** per start).
- [ ] [S] `.common_env`: lazy-load nvm on first `node`/`npm`/`nvm` use
      (~0.17 s). Benefits bash too.
- [ ] [M] Profile the remaining ~0.7 s of `.zshrc` (zprof, or
      `PS4='+%D{%s.%6.} %N:%i> ' zsh -xic exit`); `compinit` without a
      cache check is a suspect.
- [ ] [S] Simplify plugin modes: drop `mini` — since the OMZ `git` plugin was
      removed (2026-09), `full` now differs from it only by `ssh-agent`. Keep
      `full` and `skip` (debugging kill switch, Termux).
- [ ] [S] Keep the one-line fallback prompt (`$IS_STARSHIP || prompt fade 0`),
      but drop the per-host `prompt fade N` overrides in `zshrc-motoko.zsh` /
      `zshrc-puppet.zsh` (only matter without starship).

# 11. Root shell dotfiles (added 2026-09-26)

A separate, stripped-down, safer dotfiles deployment for `root`, used on every
host (irrelevant elsewhere). Motivated by the tmux auto-attach trial: parked
`sudo -i` root shells can live for days in a session, and my own risk tolerance
for that is "fine for now" — but a root-only profile lets us add a root-only
idle timeout without touching the interactive user shell (where an idle timeout
is unwanted: I deliberately leave prepared commands sitting at a prompt).

- [ ] [M] Design a root profile with **no canonical references to a user's
      `$HOME`** — no sourcing `/home/<user>/...`, no files owned by root landing
      in a user home. Decide the mechanism (own `bin/` deploy target, or a
      guarded minimal set of files) so `dotfiles-link` can deploy it as root
      without dragging in the full user config.
- [ ] [S] Once the root profile exists: add a **root-only idle timeout**
      (`(( EUID == 0 )) && TMOUT=<n>` in the root rc). Covers `sudo -i`,
      `sudo -s`, `su -`. Best-effort only — `TMOUT` fires at an idle prompt,
      not while a foreground program (vim, `journalctl -f`) is running.
- [ ] [S] Revisit after living with tmux auto-attach on saito / 11001001:
      if forgotten root shells actually bite, raise priority; if not, this can
      stay parked.


## Text to speeck (TTS)

look into TTS options. it should help reading longer texts; including AI agent responses (e.g. claude code), articles, and documentation.

basice piper test setup already done:

```shell
cd ~/
# common venv already created in the past
# use `uv venv` to create a new one if needde
. ./.venv/bin/activate
uv pip install piper-tts

# download some default voices into a new local data dir
# official voices can be found here: https://huggingface.co/rhasspy/piper-voices/tree/main
mkdir -p ~/.cache/piper-tts
cd ~/.cache/piper-tts

python3 -m piper.download_voices en_US-amy-medium
piper -m en_US-amy-medium --data-dir ~/.cache/piper-tts --cuda -- This is a test of the Piper TTS-Stimme "Amy".

python3 -m piper.download_voices de_DE-thorsten-high
piper -m de_DE-thorsten-high --data-dir ~/.cache/piper-tts --cuda -- Das ist ein Test der Piper TTS-Stimme "Thorsten".
```

- consider tool or custom script
- read:
  - selected text (e.g. in terminal window / shell, editor, browser)
  - from cursor location
  - entire document
  - file (e.g. by filename in clipboard, selected file or file name in in editor, nautilus, doublecmd, terminal window / shell)
- tool or sway keyboard shortcuts
  - play any of the above read modes (auto detect would be nice if possible, otherwise one per mode in case there are multiple, at least selected test should be supported)
  - stop playback
  - if possible forward/rewind (e.g. by word, paragraph, or similar)
  - increase/decrease/reset playback speed (+/- 0.25 increments seem reasonable). default should be to remember the last used speed, and fallback should be 1.0 for starters but that may change (could also be voice specific, e.g. `"length_scale": 1` in voice's json)

## Emacs comeback (started 2026-10-10)

Trial: Emacs as the one terminal editor, or back to nvim. Fresh config in
`home/.config/emacs/`, zsh back in emacs mode. Details, decisions and the
full open-items list: [docs/setup/emacs.md](setup/emacs.md).

- [ ] [M] Relearn basics (`C-h t`), daily terminal use; verdict by 2026-12
- [ ] [S] Install on desktop (`emacs-pgtk`), try daemon + `emacsclient -c`, TRAMP
- [ ] [M] VS Code settings/keybindings/extensions review for common ground (on the desktop)
- [ ] [S] Decide `$EDITOR` (nvim vs `emacsclient -t -a ''`)

## yt-dlp standalone install + curl_cffi (started 2026-10-30)

New `setup/modules/24-yt-dlp.sh` (standalone binary into `~/.local/bin`, skips
the vserver). Details and the apt/curl_cffi/PEP 668 reasoning:
[docs/setup/yt-dlp.md](setup/yt-dlp.md).

- [x] [S] Run `system-setup 24-yt-dlp` for real on motoko (2026-10-30: curl_cffi
      installed, confirmed working)
- [x] [S] Run it on saito too (2026-10-31: curl_cffi installed; apt never had
      `yt-dlp` there at all, so nothing to remove)
- [x] [S] `sudo apt remove yt-dlp` on motoko (2026-10-30) — orphaned
      `python3-mutagen`/`pycryptodome`/`websockets` then `apt autoremove`d on
      motoko too (2026-10-31): a real video download + merge on saito without
      any of the three present still worked fine, so dropped rather than kept
      "just in case". Install manually later if a specific feature needs one
      (metadata embedding, encrypted streams, some live-chat/API paths).
- [ ] [S] Puppet was offline during this pass — run there once back online
- [x] [M] `~/git/web-tools-container`'s yt-dlp came from conda-forge (stale,
      no self-update, no curl_cffi). 2026-11-01: the port to `system-setup`
      installs it via this module (see Docker & Devcontainers)

# 12. Agent permissions — Claude Code ↔ Copilot (added 2026-12-02)

Research, options and open decisions: [docs/setup/agent-permissions.md](setup/agent-permissions.md);
dead ends: [docs/troubleshooting/copilot-autoapprove-scopes.md](troubleshooting/copilot-autoapprove-scopes.md).

- [ ] [S] Decide: curated Copilot allow list + generated guard list (option A3) and where it lives
- [ ] [M] Domain list generator → VS Code URL rules, Copilot CLI `allowedUrls`, Claude `WebFetch(domain:)`
- [ ] [M] Copilot CLI wrapper with hard `--deny-tool` list (decide first)
- [ ] [S] Test whether the WSL-side machine settings file applies `autoApprove` rules
- [ ] [S] Try Assisted permissions and the sandbox privately; check the work policy first
- [ ] [S] Narrow rules for read-only `npm`/`pip`, `systemctl`, `code --list-extensions` (User settings)
