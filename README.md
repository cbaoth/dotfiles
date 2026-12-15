# My Dot-Files

Andreas Weyer <dev@cbaoth.de>

## Summary

My core configuration (dot) files, shell functions and utility scripts.

### Repository Structure

```
home/            Actual dotfiles symlinked to $HOME (zsh, bash, vim, X11, etc.)
bin/             User utility scripts (added to PATH via ~/bin/)
system-scripts/  System/admin scripts (some require root)
setup/           Idempotent system setup modules (run via bin/system-setup)
lib/             Shared shell libraries (commons.sh)
tools/           Repo tooling: link.sh, fix-modelines.py, etc.
docs/            Documentation, system notes, and TODO
_archive/        Archived scripts pending review (not in PATH)
```

### System Setup (`setup/`)

`dotfiles-link` deploys config into `$HOME`. `setup/` covers what that *cannot*:
apt packages, locales, flatpak apps, docker, fonts — the things that make a fresh
machine usable in the first place.

```bash
system-setup --list                      # available modules
system-setup --dry-run --profile desktop # print what would change; change nothing
system-setup --profile auto              # detect desktop/server/wsl/container and apply
```

Modules are safe to re-run — a second run reports `0 changed`. Package sets live
in `setup/packages/*.list` as plain data, so *"what gets installed on a fresh
box"* is answerable without reading any shell. See
[setup/README.md](setup/README.md).

The devcontainer (`.devcontainer/`) is built the same way: its Dockerfile only
bootstraps and runs `system-setup --profile container` from the working tree,
which makes it a clean box for testing `setup/` changes. See
[docs/setup/devcontainer.md](docs/setup/devcontainer.md).

### Documentation & System Notes (`docs/`)

Repo documentation lives at the root of `docs/`; **system notes** — knowledge
about the machines rather than the repo — live in three buckets:
[`docs/setup/`](docs/setup/) (how a machine got this way),
[`docs/troubleshooting/`](docs/troubleshooting/) (problem journals — including
the dead ends), and [`docs/reference/`](docs/reference/) (cheatsheets). Setup
notes cross-link to the `setup/` module that automates them. See
[docs/README.md](docs/README.md).

- `ZSH` is the leading shell.
- `Bash` configs exist for rare cases in which zsh is not available, they are
  not regularly maintained and usually outdated (consolidation is however a
  backlog topic).
- Portability is a core goal: the `home/` + `bin/` + `lib/` + `tools/link.sh`
  approach is intentionally dependency-free and should work without additional
  packages or root access.
- Root gets a trimmed, root-safe subset from its own root-owned clone:
  [docs/setup/root-shell.md](docs/setup/root-shell.md).
- Restricted-host support matters: basic setup should still be usable on
  systems with only `bash` available (no `zsh`, no extra tooling).
- If not clearly `ZSH` related, all alias, function, etc. files should be `Bash` compatible _(but not always POSIX compliant)_.
- All files use the `" \{\{\{( .*)?$"` _(or `{{{ }}}` in short)_ folding comment pattern _(use e.g. [emacs](https://www.emacswiki.org/emacs/FoldingMode), [VS Code](https://marketplace.visualstudio.com/items?itemName=zokugun.explicit-folding), [eclipse](https://stackoverflow.com/a/6947590))_

> **Note:** See [docs/TODO.md](docs/TODO.md) for the full task/improvement list.

> **AI agents:** Instructions for Claude Code / GitHub Copilot are single-sourced
> in [AGENTS.md](AGENTS.md) and `.github/instructions/` — see
> [docs/agent-instructions.adoc](docs/agent-instructions.adoc) for the architecture.

### Dot-files

| File / Folder | App | Description |
|---|---|---|
| `home/.zshenv` | [ZSH](https://en.wikipedia.org/wiki/Z_shell) | Common ZSH login shell environment (variables). |
| `home/.zlogout` | ZSH | Common ZSH logout cleanup |
| `home/.zshrc` | ZSH | Common ZSH config |
| `home/.zsh.d/zshrc-freebsd.zsh` / `zshrc-motoko.zsh` / `zshrc-puppet.zsh` / `zshrc-saito.zsh` / `zshrc-11001001_org.zsh` | ZSH | OS, distribution, and/or host specific ZSH configs. |
| `home/.zsh.d/aliases.zsh` | SH | Common aliases |
| `home/.zsh.d/aliases-freebsd.zsh` / `aliases-linux.zsh` / `aliases-linux_wsl.zsh` | SH | OS, distribution, and/or host specific aliases. |
| `home/.bashrc` | [Bash](https://en.wikipedia.org/wiki/Bash_(Unix_shell)) | Common Bash config _(rarely maintained)_. |
| `home/.vimrc` | [VIM](https://www.vim.org/) | VIM configuration |
| `home/.config/mpv/config` / `input.conf` | [mpv](https://en.wikipedia.org/wiki/Mpv_(media_player)) | MPV configuration and key bindings. |
| `home/.mplayer/config` / `input.conf` | [MPlayer](https://en.wikipedia.org/wiki/MPlayer) | Old MPlayer configuration and key bindings (switched to `mpv`). |

#### Host / OS specific zsh files

Custom host / OS specific ZSH configurations, aliases and functions can be created and they are dynamically loaded in case of a match. This provides a convenient way to enrich the environment in case of a specific host / os without messing around with the core files.

This is the sequence in which zshrc's, aliases and functions are loaded from within `.zshrc`:

```bash
 # top of zshrc (always loaded)
 .zsh.d/aliases.zsh
 lib/functions.sh

 # bottom of zshrc (loaded in given sequence if host/os matches)
 .zsh.d/functions-${OS}.zsh
 .zsh.d/functions-${HOST}.zsh
 .zsh.d/functions-${HOST}-${OS}.zsh
 .zsh.d/functions-${HOST}-${OS}_wsl.zsh

 .zsh.d/aliases-${OS}.zsh
 .zsh.d/aliases-${HOST}.zsh
 .zsh.d/aliases-${HOST}-${OS}.zsh
 .zsh.d/aliases-${HOST}-${OS}_wsl.zsh

 .zsh.d/zshrc-${OS}.zsh
 .zsh.d/zshrc-${HOST}.zsh
 .zsh.d/zshrc-${HOST}-${OS}.zsh
 .zsh.d/zshrc-${HOST}-${OS}_wsl.zsh
```

The special suffix `_wsl` is used on [Windows Subsystem Linux](https://en.wikipedia.org/wiki/Windows_Subsystem_for_Linux), this allows the `-linux` files to be loaded in addition to (followed by) a WSL specific `-linux_wsl` file.

Some examples can be seen in the [Dot-files](#dot-files) list above.

### User Scripts (`bin/`)

| File | Description |
|---|---|
| `bin/media-keys` | Script to be used from within X (e.g. media key mappings) for media player control (play/pause, prev/next song) and pulse audio volume control (+/-5% and toggle mute) optionally showing an OSD. |
| `bin/bottom` | Run the `bottom` snap with the exported `XDG_*_HOME` vars unset, so it keeps its config in its own snap dir instead of failing on `~/.config`. Name-agnostic: copy it to `bin/<snap-command>` for any other snap with the same problem. |
| `bin/apt-update` | Quietly update apt package indexes and store a timestamp. |
| `bin/exif-sanitize` | Strip privacy-sensitive and clutter metadata from images and videos by profile (`guests`, `social`, `public`, `anon`, `import`) or by topic (`location`, `people`, `serial`, `makernotes`, ...). Writes sanitized copies by default for the sharing profiles; one exiftool pass per run. |
| `bin/rename-timestamp-prefix` | Rename files to carry an ISO timestamp prefix (`YYYY-MM-DDTHHMMSS_`) taken from a file time or EXIF/QuickTime creation date, optionally moving them into `YYYY`/`YYYY-MM`/`YYYY-MM-DD` directories and syncing the file mtime. |
| `bin/exif-move-to-rating-dirs` | Organize image files into a directory hierarchy based on EXIF star ratings (0-5) and color labels. Features smart caching, directory mapping with regex patterns, and move/copy modes. See `bin/exif-move-to-rating-dirs.d/README.md` for full documentation. |
| `bin/smfetch` | Fetch RTMP and direct HTTP media links from broadcaster pages using wget and rtmpdump. |
| `bin/aria2c-d` | aria2c downloader wrapper. |
| `bin/diff-ini` | Diff INI files. |
| `bin/ff-copy` | Firefox copy utility. |
| `bin/ff-copy-mpv-bookmarks` | Copy MPV bookmarks from Firefox. |
| `bin/getbyext` | Get files by extension from a given URL using wget. |
| `bin/anim-cycle` | Turn an animated GIF or WebP into a seamless ping-pong loop by appending the reversed frames (ImageMagick's "patrol cycle"); also converts between GIF and WebP. |
| `bin/audio-filters` | Switch the Easy Effects audio filters on/off (`toggle`, Mod+F11), show/hide its window (`window`), quit it (`quit`), waybar state (`waybar`). Setup: `docs/setup/easyeffects.md`. |
| `bin/gif-delay` | GIF frame delay inspector/modifier. |
| `bin/git-fix-chmod` | Fix Git file permissions (chmod). |
| `bin/git-push-token` | `git push-token` — push with an interactively-supplied token, disabling every credential helper so nothing is stored or cached. For hosts that hold a read-only credential (see `AGENTS.md`, *`~/notes` sync*). |
| `bin/image-concat` | Concatenate images. |
| `bin/input-keyboards` | List input devices that have keys (marks virtual and grabbed ones), or `debug` to watch the key events of all of them at once (evtest): key name, down/up, scan code. Stops Vocalinux while watching, since its keyboard grab hides the events. |
| `bin/mpv-find` | Find media files and play with mpv. |
| `bin/netshare-bench` | Benchmark mounted network shares (NFS/CIFS/SMB) using `fio` and `iozone`. Tests sequential/random I/O, parallel photo-app reads (Lightroom/XnView MP workload), directory traversal (readdir/getattr RPC load), and network latency. Useful for comparing protocols and configuration tuning (LAN vs. Wi-Fi, server/client settings). All output is logged to a timestamped file alongside stdout. |
| `bin/quicknote` | Append timestamped quick notes to the logical day's file in `~/notes/inbox/` (day starts at 04:00, `QN_DAY_START`), or as a `- [ ]` bullet to *Quick Notes* in `docs/TODO.md`. Zsh front-end in `.zsh.d/quicknote.zsh`: `qn TEXT` / `qn -- RAW TEXT` (quotes, backticks and `\n` taken literally) / `qn` (multi-line prompt) / `qne` (new note in `$EDITOR`) / `qnee [DATE]` (edit a day file, 3-way merge on save); `qt`/`qte` target the TODO. Drafts survive a killed editor; `quicknote --resolve` recovers them. `voice-note` saves through it. |
| `bin/rsync-parallel-backup` | Parallel rsync backup. |
| `bin/rsynclt` | rsync with limited throughput. |
| `bin/voice-note` | Dictate a quick note: records with `pw-record`, transcribes locally with whisper.cpp (`start`/`stop`/`toggle`/`status`), and appends it to today's file in `~/notes/inbox/`. No text injection and no focused window needed. Bound to Fn+F4 (toggle) and Fn+F5 (hold) on the Logitech MX Mechanical via Solaar rules (`home/.config/solaar/rules.yaml`, `setup/modules/38-solaar.sh`); `sway-lock` stops and saves a running recording on every lock and suspend. |
| `bin/translate` | Translate text locally (English ↔ German by default, other languages with `-s`/`-t`) with TranslateGemma 4B via Ollama (`-F`: faithful, a general model that keeps profanity): arguments, stdin or the selection; paragraphs are printed as they finish. Runs on the CPU by default, so it never pushes a TTS model out of VRAM: `while-read translate -t de "<<<{}" \| tts-speak -l de`. Zsh front-end in `.zsh.d/translate.zsh`: `tlde TEXT` / `tlen TEXT`, `tlde -- RAW TEXT` (like `qn`), `tlde` (multi-line prompt), `tldeF` / `tlenF` (faithful). Setup: `docs/setup/tts.md`. |
| `bin/tts-clean` | Clean text for speech (stdin to stdout): renders markdown for the ear, drops footnotes and trailing reference sections, shortens URLs and paths ("web address example dot org"), announces skipped code and large tables, expands abbreviations and units, repairs line wraps, `--chunk N` for sentence-aligned chunks. |
| `bin/tts-compare` | Render one text with many TTS voices (Piper models, multi-speaker speakers, http server voices) and play the clips back to back in mpv; `--blind` for an unbiased listening test. |
| `bin/tts-speak` | Read text aloud with a local TTS engine (Piper; `http` for OpenAI-style servers): selection, stdin or arguments. Chunked streaming into mpv: pause, seek, previous/next chunk, loop (terminal UI from a shell, small window from the hotkey). `toggle`/`stop`/`pause`/`prev`/`next`/`list`, `-o FILE` to save, `-k DIR` to keep each session (chunks, playlist, text, settings) for replay. Bound to Fn+F6 (selection first) and Fn+F7 (clipboard first, `--clipboard`) on the Logitech MX Mechanical via Solaar rules. Setup: `docs/setup/tts.md`. |
| `bin/video-cycle` | Turn a video into a seamless ping-pong loop by appending the reversed frames (the video counterpart of `anim-cycle`), using ffmpeg. |
| `bin/wget-p` | Parallel file fetching wrapper for wget. |
| `bin/while-read` | Execute a command for each line read from stdin, or for each Wayland clipboard change (`-c`, via `wl-paste`; Windows clipboard in WSL). Filter with `-m REGEX`, run in background with `-b`. _Example:_ `while-read -c -b -m '^https?://' tee -a links.txt "<<<'{}'" \| wget -nv -c -i -` _appends all copied http(s) URLs to `links.txt` and downloads them._ |
| `bin/xsuspend` | Suspend the X session. |

### System / Admin Scripts (`system-scripts/`)

Scripts intended for system administrators or privileged operations (some require root).

| File | Description |
|---|---|
| `system-scripts/backup` | System backup script with exclusion list; supports full and incremental backups. |
| `system-scripts/bedtime-shutdown/bedtime-shutdown.sh` | Force system shutdown at a configured bedtime with grace periods, desktop notifications, and emergency overrides. See `system-scripts/bedtime-shutdown/README.adoc` for full documentation. |
| `system-scripts/dbbackup` | Backup script for MySQL and PostgreSQL databases. |
| `system-scripts/docker-image-check/docker-image-check` | Report running container images that have fallen behind their upstream registry, push to ntfy (weekly timer). Covers the gap `unattended-upgrades` leaves for pinned container tags. See `system-scripts/docker-image-check/README.adoc`. |
| `system-scripts/forgejo-dump/forgejo-dump` | Consistent nightly `forgejo dump` for offsite backup (systemd timer). See `system-scripts/forgejo-dump/README.adoc`. |
| `system-scripts/nextcloud-db-dump/nextcloud-db-dump` | Consistent logical dump of the Nextcloud database, no maintenance mode needed (systemd timer). See `system-scripts/nextcloud-db-dump/README.adoc`. |
| `system-scripts/nextcloud-maintenance/nextcloud-maintenance` | Routine Nextcloud maintenance (DB indices, repair, integrity checks, update check) plus nightly preview pre-generation, as systemd timers. See `system-scripts/nextcloud-maintenance/README.adoc`. |
| `system-scripts/nordvpn-ipv6-watcher/nordvpn-ipv6-watcher` | Restore IPv6 after NordVPN 5.x disables it system-wide (daemon + systemd unit). See `system-scripts/nordvpn-ipv6-watcher/README.adoc`. |
| `system-scripts/openvpn-client-cfg` | Generate OpenVPN client configuration bundles from server PKI assets; manage static IPs, CCD, and certificate revocation. |

### Repository Tooling (`tools/`)

| File | Description |
|---|---|
| `tools/link.sh` | Symlink all files in `home/` to the user's home directory. Missing directories are created in the process. Existing files that would be overwritten are moved to a backup location. Run as root it links only the allowlist `tools/profiles/root.list` (see [docs/setup/root-shell.md](docs/setup/root-shell.md)). |
| `tools/permissions.sh` | Update dotfile repo file permissions. |
| `tools/fix-modelines.py` | Normalize and deduplicate editor modelines (Emacs, Vim, VS Code, ShellCheck) across shell scripts. |
| `tools/fix-style.sh` | Apply style fixes to shell scripts. |
| `README.adoc` | This file. |

## Shell Functions

Some of the shell functions contained in `lib/functions.sh` will be described in the following chapters.

### Print

| Function | Description |
|---|---|
| **`p_usg`** _USAGE.._ | Print a _Usage_ text. |
| **`p_msg`** _MSG.._ | Print an info message. |
| **`p_war`** _MSG.._ | Print a warning message. |
| **`p_err`** _MSG.._ | Print an error message _(stderr)_. |
| **`p_dbg`** _DBG_LVL SHOW_AT_LVL MSG.._ | Print a debug msg if the given debug level is reached. A global debug level can be set via the `DEBUG_LVL` variable, in this case `p_dbg` will use the higher level `max(arg-level, global-level)`, meaning whichever is larger. As a result the global level can be used to globally raise, but never to lower the locally used debug level. So simply set the `DBG_LVL` argument to `0` if only the global level should be considered. |
| **`p_yes`** / **`p_no`** | Print _yes_ in green and _no_ in red color. |
| **`py_print`** [-i import] PY_CODE.. | Route the given `code` through the _python3_ `print` function. Use `-i` to import additional packages. |

#### Colors

| Function | Description |
|---|---|
| **`p_colortable`** | Print 256 ansi color table. |
| **`tputs`** _STYLE.._ | Execute multiple `tput` commands in sequence. |
| **`tp`** _STYLE.._ | Set one or more tput colors and text effects by (short) name. All values are looked up from a map _(no need to run an external process)_. |

### Shell Functions

| Function | Description |
|---|---|
| **`func_name`** | Returns the current function's name: `${FUNCNAME[0]}` on `bash`, `${funcstack[1]}` on `zsh`. |
| **`func_caller`** | Returns the function's caller name _(if caller is a function)_: `${FUNCNAME[1]}` on `bash`, `${funcstack[2]}` on `zsh`. |

### Predicates

| Function | Description |
|---|---|
| **`is_zsh`** | `true` if `zsh` session, else: `false` |
| **`is_bash`** | `true` if `bash` session, else: `false` |
| **`is_su`** | `true` if root (super user) session, else: `false` |
| **`is_sudo`** | `true` if in sudo mode, else: `false` |
| **`is_sudo_cached`** | `true` if sudo has cached credentials, else: `false` |
| **`is_ssh`** | `true` if ssh session, else: `false` |
| **`is_int`** _NUMBER.._ | `true` if all given numbers are integers _(only digits)_, else: `false`. Ignores leading/trailing spaces, accepts leading +/- sign. |
| **`is_decimal`** _NUMBER.._ | `true` if all given numbers are decimals _(only digits, MUST contain decimal separator '.')_, else: `false`. Ignores leading/trailing spaces, accepts leading +/- sign. |
| **`is_number`** _NUMBER.._ | `true` if all given numbers a either integers or decimals _(only digits, CAN contain decimal separator '.')_, else: `false`. Ignores leading/trailing spaces, accepts leading +/- sign. |
| **`is_positive`** _NUMBER.._ | `true` if all numbers do _NOT_ start with a `-`, else: `false`. Ignores leading/trailing spaces. _Note: This doesn't check if the arguments are numbers (it simply checks for a leading `-`, should always be used in combination with `is_int/decimal/number`)._ |

### Queries

| Function | Description |
|---|---|
| **`q_yesno`** _QUESTION_ | Print the `QUESTION` and asks for (y)es/(n)o input. Returns true if answer is `yes`, else: `false`. |
| **`q_overwrite`** _FILE_ | Checks if the given file exists, if so asks wether to overwrite it via (y)es/(n)o input. Returns `true` only if `FILE` exists AND if answer is `yes`, else: `false`. |

### Arrays

| Function | Description |
|---|---|
| **`join_by`** _DELIMITER ARRAY.._ | Join array / arguments using the given delimiter. On ZSH consider using `${(j:del:)array}`. Note that on `zsh` the same can be achived via `${(j:.:)ip}`. |

### Command

| Function | Description |
|---|---|
| **`cmd_delay`** _DELAY COMMAND.._ | Execute a command with a delay (using `sleep` format, e.g. `3m` for 3 minutes). _Sleep timer example:_ `cmd_delay 45m systemctl suspend`. |

### Math

| Function | Description |
|---|---|
| **`calc`** _EXPR.._ | A simple wrapper for `dc`. Set the decimal scale using the `-s` option (default: 0). |
| **`py_calc`** _PY_CODE.._ | Routes `PY_CODE` through python3's `print` function with `from math import *`. Apart from this additional import it's basically the same as `py_print` so this is also possible _(even without the math. prefix)_. |

### Internet

| Function | Description |
|---|---|
| **`ytp`** _URL.._ | Download media files using [youtube-dl](https://rg3.github.io/youtube-dl/) and [aria2c](https://aria2.github.io/) _(4 concurrent downloads, 4 threads per host)_ using the same output file names provide by `youtube-dl` using the following pattern: `%(title)s [%(id)s].%(ext)s`. _Note that this is basically the same as the alias `yt` but using `aria2c` for parallel download instead of the integrated, single threaded downloader. When multiple formats are available, all `yt*` commands will favor free codecs starting with the highest quality streams (rough codec/format priority: vp9/opus/vp8/vorbis/webm/ogg/*)._ |
| **`ytap`** _URL.._ | The same as `ytp` above, but downloads audio stream only preferably to a ogg(opus/vorbis) file. _Note that this is basically the same as the alias `yta` but using `aria2c` for parallel download._ |

### Multimedia

| Function | Description |
|---|---|
| **`mpv_find`** _DIR [OPTION..] [-a MPV-ARG..]_ | Find any media file _(default: `.avi,.mkv,.mp4,.webm`, regex match can be changed)_ and play them using [mpv](https://mpv.io/). Allows sorting, fs tree recursion, list-only _(stdout, no playback)_, 'resuming' _(from a given index)_, and passing additional arguments to `mpv`. _Example: `mpv_find -r -s -R -a --no-resume-playback` will play all videos in the current, and all subfolders, in random order, ignoring mpv's `remsue-playback` function._ |
| **`to_mp3`** _INFILE [BITRATE [OUTFILE]]_ | Convert the given `INFILE` to mp3 using [ffmpeg](https://www.ffmpeg.org/) (`INFILE` may be any media file containing an audio stream processable by `ffmpeg`). A bitrate of `160k` and default output file name `{infilename}-audio.mp3` ise used if no specific options are provided. |
| **`to_opus`** _[-b BITRATE] INFILE [OPUSENC_ARG..]_ | Convert the given `INFILE` to opus using [opusenc](https://opus-codec.org) (infile may be any media file containing audio readable by `opusenc`). If no arguments are provided it uses the default `opusenc` vbr bitrate of _"64kbps per mono stream, 96kbps per coupled pair"_. The output file is `{infilename}.opus` _(currently not changeable)_. |
| **`ff_concat`** _OUTFILE INFILE.._ | Concatenates all `INFILEs` into `OUTFILE` using `ffmpeg`. |
| **`ff_crop`** _INFILE CROP [OUTFILE]_ | Crop `INFILE` video using the given `ffmpeg crop` format _(e.g. `640:352:0:64`)_ to the default outfil `{infilename}_CROP.{infileext}`. Requires imagemagick's `identify`. |

#### Images

| Function | Description |
|---|---|
| **`gif_delay`** _FILE_ | Returns all frame indexes of a gif `FILE` with their respective delays (speed). It is optionally possible to only list the delays `--delay-only` or to print only the _(rounded)_ average 1/100 sec delay `--average` of all frames. In the `--help` examples are provided on how to change the speed of a gif file using imagemagick's [convert](https://www.imagemagick.org/script/convert.php). Requires imagemagick's [identify](https://www.imagemagick.org/script/identify.php). |
| **`image_concat`** _FILE.._ | Concatenate images. _TODO: Needs further improvement._ |
| **`image_dimensions`** _FILE.._ | Returns dimensions given images in format: `{file-name}\|{w}\|{h}\|{w}x{h}\|{w*x}\|{min(w,h)}\|{max(w,h)}` (width, height, pixels, shortest/longest edge, etc.). The delimiter `|` can be changed. Requires imagemagick's `identify`. |

## Appendix

Icon pack by [Icons8](https://icons8.com/)
