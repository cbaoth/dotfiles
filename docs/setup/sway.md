---
title: Sway setup
hosts: [motoko, puppet]
status: resolved
tags: [sway, wayland, waybar, keepassxc, nvidia, tray, config, keyboard, modes, osd]
updated: 2026-12-14
automated_by: setup/modules/00-apt-base.sh
---

# Introduction

This document covers the one-time setup steps required to run Sway on Ubuntu when migrating from (or alongside) a GNOME desktop. It focuses on things that are **not** handled automatically by the config files or the `sway-start` launch script — those are considered working by definition.

The Sway configuration lives at `~/.config/sway/config` (symlinked from `dotfiles/home/.config/sway/config`). The launch script is `~/bin/sway-start`.

## Configuration layout (config.d fragments)

The config is **split into ordered fragments** under `config.d/`, loaded by a single line in the main file:

``` text
include config.d/*.conf
```

The main `~/.config/sway/config` is now a thin loader: the install-notes banner, a structure comment, and that `include`. Everything else lives in numbered fragments (`dotfiles/home/.config/sway/config.d/`, each individually symlinked into `~/.config/sway/config.d/` by `dotfiles-link`):

|  |  |
|----|----|
| Fragment | Contents |
| `00-nvidia.conf` | Nvidia driver notes (no live settings) |
| `10-output-input.conf` | Outputs (monitors), wallpaper, keyboard/pointer/touchpad |
| `20-styles.conf` | Font, borders, focus behavior, base16 colors, waybar `bar {}` |
| `30-variables.conf` | `$mod`/`$hyper`, workspaces, opacity, apps, window-state commands |
| `40-keybindings.conf` | All `bindsym` + meta modes (window, system + confirmations, arrange, pointer) |
| `41-hyper-mode.conf` | `$mod+y` Hyper mode (ANSI fallback), includes the generated `~/.cache/sway/hyper-mode.conf` |
| `70-window-rules.conf` | `for_window`/`no_focus` criteria, workspace assignment |
| `90-launch-apps.conf` | Startup `exec` + tray applets (after waybar) |

**Load order matters and is why the fragments are numbered.** Sway resolves the `include` path relative to the config file's own directory and expands the glob in **sorted (lexical)** order, so the numeric prefixes fix the sequence. `30-variables` must load before the bindings (`40`) and window rules (`70`) that reference `$mod`/`$ws*`/`$term`. The base16 colors are defined and used entirely within `20-styles`, so that fragment is self-contained.

The `include` resolves correctly whether or not sway dereferences the config symlink: both the repo path (`home/.config/sway/config.d/`) and the linked home path (`~/.config/sway/config.d/`) hold the same fragments. This also means `sway --validate -c home/.config/sway/config` works straight from the repo, before `dotfiles-link` has run.

To read the effective config as one stream (e.g. to connect a `$variable` definition to its uses): `cat ~/.config/sway/config.d/*.conf`, or `grep` across them. After adding or renaming a fragment, run `dotfiles-link`.

## Keyboard: layout toggles and Hyper on ANSI

| Keys | Action |
| ---- | ------ |
| `Scroll_Lock` / `$mod+Insert` | Toggle Colemak ↔ QWERTY (`kbd-layout-toggle`); OSD on switch, waybar shows the active one (gold = not default). Also works on the lock screen; locking resets to the default |
| `$mod+y`, then a key | Same as `$hyper+<key>`, for keyboards without the ISO key |

Layout diagrams (Colemak, AltGr, QWERTY, Extend):
[keyboard layouts](../reference/keyboard-layouts.md).

- **CapsLock = Extend** (hold) in both groups, built by keyd from the
  physical keyboard, see [extend-layer.md](extend-layer.md). In XKB
  (`custom(mods)`) CapsLock is dead, so an un-grabbed keyboard or a stopped
  keyd never types anything with it. `numpad:mac` keeps a keypad on digits,
  `shift:breaks_caps` releases an accidental CapsLock (Ext+Esc).
- **From a TTY** (sway on another VT, SWAYSOCK unset): `swaymsg-sock reload`,
  `sway-sock` lists the sockets (`lib/aliases-linux.sh`).
- **XWayland keeps its own keymap** (Wine/Proton games, legacy X11 apps): every layout
  change must go through `kbd-layout-toggle`, which also runs `setxkbmap` on
  `:0`. A bare `swaymsg … xkb_switch_layout` leaves X11 apps on the old layout;
  `swaymsg reload` resyncs it.
- **Hyper mode is generated**, not maintained: `sway-hyper-mode-gen` mirrors
  every top-level `bindsym $hyper+…` into `mode "hyper"` (modifiers like
  `Ctrl`/`Alt`/`Shift` included). Sway reads includes *before* `exec_always`,
  so the script reloads sway once when the output changed. Loop guards: reload
  only on a content change, only if `sway -C` validates (sway itself does
  **not** abort on config errors), at most once per 30 s, under `flock`.
  Inspect with `sway-hyper-mode-gen --print`.

# Required Packages

Install before first launch. Some of these are optional but strongly recommended.

``` bash
sudo apt install \
  sway swaylock swaynag swayidle \
  foot \
  waybar \
  rofi \
  sway-notification-center \
  grim slurp \
  brightnessctl \
  swayosd \
  network-manager-applet \
  xdg-desktop-portal-wlr \
  playerctl \
  flameshot
```

|  |  |
|----|----|
| Package | Purpose |
| `sway`, `swaylock`, `swaynag`, `swayidle` | Core Sway components |
| [`foot`](https://codeberg.org/dnkl/foot) | Primary terminal emulator (Wayland-native, default `$term`) |
| `waybar` | Status bar (replaces i3bar/i3status) |
| `rofi` | Application/run launcher (`mod+r`, `mod+space`) |
| `sway-notification-center` | Notification daemon `swaync` (`org.freedesktop.Notifications`) + control-center panel |
| `grim`, `slurp`, `grimshot` | Screenshot tools (Wayland-native). `grimshot` is the wrapper the key bindings use — see [Screenshots](#screenshots) |
| `brightnessctl` | Backlight control (replaces `xbacklight` which is X11 only) |
| `swayosd` | On-screen display for volume/brightness/caps-lock (see [Volume / Brightness OSD](#volume--brightness-osd-swayosd)) |
| `network-manager-applet` | nm-applet tray icon (WiFi/VPN status) |
| `xdg-desktop-portal-wlr` | XDG desktop portal backend for wlroots compositors (Sway). Required for file pickers, screen sharing, and other portal-based features in Firefox, VS Code, etc. Ubuntu ships `xdg-desktop-portal-gnome` by default which requires a GNOME session. |
| `playerctl` | Media key support (used by `media-keys` script) |
| `flameshot` | Screenshot GUI (Print key binding) |

> [!NOTE]
> `ulauncher` is intentionally excluded. Rofi covers the use case and works reliably on Wayland without a background daemon.

# Launching Sway

Sway must be started from a TTY (not inside an existing Wayland/X11 session). The `sway-start` script sets required environment variables and, if the proprietary Nvidia driver is detected (or forced via `--nvidia`), adds the Nvidia-specific flag/vars automatically.

``` bash
# In a TTY — stop GDM first if it is running
sudo systemctl stop gdm

# Launch Sway, redirect output for debugging
sway-start >/tmp/sway.log 2>&1
```

To inspect startup issues:

``` bash
cat /tmp/sway.log
```

## Why stop GDM?

Running Sway on top of an active GDM/GNOME session causes conflicts: many apps (browser, KeePassXC, etc.) detect an existing instance and refuse to open a second one, or connect to the GNOME session’s D-Bus services instead of the Sway session’s.

If you want to keep GDM running (e.g., for multi-seat), you can switch to a free VT and start Sway there, but the app-conflict issue remains.

# Secrets / Keyring

**`gnome-keyring-daemon` with the secrets component** is the secrets provider for both Sway and GNOME sessions. It provides `org.freedesktop.secrets` on D-Bus, which is used by VS Code, Chromium-based browsers, and most other apps.

KeePassXC is used as a standalone password manager only — its Secret Service Integration must remain **disabled** (`Tools → Settings → Secret Service Integration`) to avoid claiming `org.freedesktop.secrets` and conflicting with gnome-keyring.

> [!NOTE]
> KeePassXC’s Secret Service implementation has a known limitation: it fails silently when the database is locked, so apps that check at startup (VS Code, browsers) see "no keyring" even if the database unlocks a moment later. gnome-keyring handles this correctly with proper session unlock semantics.

## Setup (one-time per machine)

The gnome-keyring-daemon override is managed by the dotfiles repo at `dotfiles/home/.config/systemd/user/gnome-keyring-daemon.service.d/no-secrets.conf` (symlinked to `~/.config/systemd/user/gnome-keyring-daemon.service.d/`). It explicitly enables all three components (`pkcs11,ssh,secrets`):

``` bash
mkdir -p ~/.config/systemd/user/gnome-keyring-daemon.service.d
ln -sf ~/dotfiles/home/.config/systemd/user/gnome-keyring-daemon.service.d/no-secrets.conf \
    ~/.config/systemd/user/gnome-keyring-daemon.service.d/no-secrets.conf
systemctl --user daemon-reload
systemctl --user restart gnome-keyring-daemon
```

## Keyring unlock

No PAM auto-unlock: `/etc/pam.d/login` (the TTY login that `sway-start` runs
from) has no `pam_gnome_keyring.so` lines, on purpose and on every host. Only
the stock `password optional pam_gnome_keyring.so` in `common-password` is
left; it only matters when changing the password with `passwd`.

The keyring password is the same as the account password, so PAM *could*
unlock it on a password login. It is still left out:

- **U2F / YubiKey login:** `pam_u2f` is `sufficient` in `common-auth`, so a
  login by key touch hands PAM no password to unlock anything with.
- **Wrong collection on motoko:** `pam_gnome_keyring` only unlocks the
  `login` collection, but motoko keeps its secrets in `Default_keyring`
  (puppet still has them in `login.keyring`).
- **One unlock path:** the gnome-keyring dialog right after `sway-start`, the
  same on every host and every login method.

The dialog comes at session start on purpose:
`exec sway-run-after-waybar ~/bin/unlock-secrets --keyring-only` in
`90-launch-apps.conf` (since 2026-12-14; before, the first app that needed a
secret raised it, usually VS Code, which left it unclear whether the keyring
was still locked). It prompts for each locked collection that holds user
secrets: `Default_keyring` on motoko, `login` on puppet. Enter the password
once and the keyring stays unlocked for the whole session: screen lock and
suspend do not lock it again (`lock-secrets --keep-keyring` in `90-launch-apps.conf`,
decided 2026-10-23), swaylock's PAM check is the protection. So after that one
prompt, an app error is never a locked keyring.

Tried on puppet 2026-12-13 (the three `pam_gnome_keyring` lines in
`/etc/pam.d/login`, staged 2026-11-07) and reverted the same day to match
motoko; no reason had been recorded for it.

`login.keyring` differs per host. **Check before deleting it:**

- **motoko:** the secrets moved to `Default_keyring` in 2026-05; `login.keyring`
  holds only a gnome-keyring internal marker (`gkr:compat:*`), which
  `unlock-secrets` skips. Harmless; leave it
  ([secret-stores-locked-after-resume.md](../troubleshooting/secret-stores-locked-after-resume.md)).
- **puppet:** `login.keyring` *is* the keyring with all secrets (there is no
  `Default_keyring`). Never delete it.

A spurious, empty `login.keyring` can appear when gnome-keyring-daemon is
restarted while a session is live. Only if `ls -l ~/.local/share/keyrings/`
shows it next to a real `Default_keyring` and Seahorse lists no items in it,
remove it:

``` bash
systemctl --user stop gnome-keyring-daemon gnome-keyring-daemon.socket
rm -f ~/.local/share/keyrings/login.keyring
systemctl --user start gnome-keyring-daemon.socket gnome-keyring-daemon
```

## VS Code

VS Code must be told explicitly to use gnome-libsecret. File at `~/.config/Code/argv.json` (note: `Code/` root, not `Code/User/`):

``` json
{
  "password-store": "gnome-libsecret"
}
```

### Electron apps in Sway: XDG_CURRENT_DESKTOP workaround

This affects **every Electron app**, not just VS Code — the symptom differs per app, the cause and fix do not. Known affected: VS Code, Claude Desktop.

Even with `password-store=gnome-libsecret` set, VS Code shows *"OS keyring couldn’t be identified for storing the encryption related data"* and falls back to basic-text storage when launched in Sway.

Root cause: Electron calls `safeStorage.isEncryptionAvailable()`, which in turn calls into Chromium’s `OSCrypt::IsEncryptionAvailable()`. Chromium checks `XDG_CURRENT_DESKTOP` and returns `false` for any desktop it does not recognise (GNOME, KDE, MATE, Cinnamon are recognised; `sway` is not). This `false` result short-circuits the `password-store` setting — VS Code never attempts to use gnome-libsecret.

The fix is `~/bin/code` (symlinked from `dotfiles/bin/code`), a wrapper that **appends** `GNOME` to `XDG_CURRENT_DESKTOP` before exec-ing the real binary (`sway` → `sway:GNOME`). It only does so when the list does not already contain a recognised desktop, so the wrapper is a no-op in GNOME sessions and idempotent if re-entered.

`XDG_CURRENT_DESKTOP` is a **colon-separated list, most specific first** (per the `portals.conf(5)` spec) — not a single value. Appending rather than replacing matters:

- The real desktop stays first, so child processes still see `sway`. In particular the VS Code integrated terminal exports `sway:GNOME`, and the shell's `source_ifex_custom` (see `~/.common_rc`) splits the list and still loads `~/.zsh.d/aliases-sway.zsh`. A bare `GNOME` broke this — the terminal saw no `sway` and skipped the sway aliases.
- `portals.conf` is matched **last** (after `sway-portals.conf`, `gnome-portals.conf`, neither of which exists here), so it still statically selects the `wlr` backend; file pickers and screen sharing are unaffected.

Chromium's `OSCrypt` scans the whole list for a recognised name, so `GNOME` anywhere in it enables libsecret — verified that both `sway:GNOME` and `GNOME:sway` unlock the keyring for Claude Desktop.

Launcher entries must point at this wrapper too (the package's own `.desktop` file does not): see [vicinae.md](vicinae.md), *launcher starts plain VS Code*.

`~/.local/share/applications/code.desktop` (symlinked from dotfiles) overrides the system `.desktop` to call `code` (the wrapper, found via PATH) instead of `/usr/share/code/code` directly, so both terminal and rofi drun invocations go through the wrapper.

#### Claude Desktop

Installed from Anthropic’s apt repo (`downloads.claude.ai/claude-desktop/apt`). Symptom: *"Your sign-in won't be saved on this device. Install and unlock a system keyring (such as GNOME Keyring), then restart the app."* — shown even while `gnome-keyring-daemon` owns `org.freedesktop.secrets` and `Default_keyring` is unlocked. The login has to be redone on every start.

Same fix, one step shorter: `~/bin/claude-desktop` (symlinked from `dotfiles/bin/claude-desktop`) wraps `/usr/bin/claude-desktop`. **No `.desktop` override is needed** — unlike VS Code, the packaged entry (`/usr/share/applications/com.anthropic.Claude.desktop`) already uses a PATH-relative `Exec=claude-desktop %U`, and `~/bin` precedes `/usr/bin`, so rofi drun and terminal launches both pick up the wrapper. An apt upgrade replaces `/usr/bin/claude-desktop` but never the wrapper, so the fix survives updates.

Verify the keyring itself before blaming it — these commands should show the daemon owning the name and the collection unlocked:

``` bash
busctl --user call org.freedesktop.DBus /org/freedesktop/DBus \
  org.freedesktop.DBus GetConnectionUnixProcessID s org.freedesktop.secrets
busctl --user get-property org.freedesktop.secrets \
  /org/freedesktop/secrets/collection/Default_5fkeyring \
  org.freedesktop.Secret.Collection Locked   # expect: b false
```

Note the D-Bus path escaping: `Default_keyring` appears as `Default_5fkeyring` (`_` → `_5f`); using the unescaped name returns a confusing "Object does not exist" that looks like a missing keyring.

## Cloud file services (GNOME Online Accounts)

GNOME Online Accounts (`goa-daemon`) — used by Nautilus for Google Drive and OneDrive integration — requires a full GNOME session and is not available in Sway regardless of which secrets provider is used. Use sync clients (rclone, nextcloud, etc.) for cloud file access instead.

# XDG Desktop Portal

Ubuntu ships `xdg-desktop-portal-gnome` as default. Outside a GNOME session it times out, breaking file pickers (Firefox save dialogs, VS Code open file, etc.) and screen sharing.

The Sway config handles this by:

1.  Propagating `WAYLAND_DISPLAY` and `XDG_CURRENT_DESKTOP=sway` to the systemd user session via `dbus-update-activation-environment`.

2.  `~/.config/xdg-desktop-portal/portals.conf` (symlinked from dotfiles) explicitly selects the `wlr` backend — no `GNOME` session required and no manual portal restart needed at startup.

The portal starts on demand via D-Bus socket activation and reads `portals.conf` automatically. No `exec` restart in sway config is needed or wanted — restarting the portal at the same time waybar starts causes a race condition.

If file pickers or screen sharing still fail, restart manually:

``` bash
systemctl --user status xdg-desktop-portal.service
# Should be: active (running)

# Manual restart if needed
dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP=sway DISPLAY
systemctl --user restart xdg-desktop-portal
```

# KeePassXC

KeePassXC is launched via sway config (`exec sway-run-after-waybar flatpak run org.keepassxc.KeePassXC` — see [Tray applet startup](#tray-applet-startup-ordering)). The XDG autostart entry (`~/.config/autostart/keepassxc.desktop`) has `NotShowIn=sway;` so systemd’s autostart generator does not start a duplicate.

KeePassXC with the **SSH Agent** integration (Settings → SSH Agent) can serve as the SSH agent, injecting keys after database unlock. This works independently of GNOME Keyring.

## Window placement

The sway config makes all KeePassXC windows **floating and sticky** (visible on every workspace). This is essential: without it, the unlock prompt and Secret Service auth dialogs appear on the assigned workspace (ws10 by default) while apps waiting for secrets appear to hang on other workspaces.

The regex `(?i).*keepassxc.*` is required (not `keepassxc.*`) because the Flatpak app_id is `org.keepassxc.KeePassXC` — sway anchors the regex, so the `.*` prefix is necessary to match.

## Minimize to tray

Enable **Tools → Settings → GUI → Close button minimizes instead of quitting the application** in KeePassXC so that closing the main window hides it to the system tray rather than exiting. The database remains unlocked and the Secret Service integration stays active.

## Browser integration

KeePassXC browser integration works when the browser is installed via `apt` (not Flatpak). Flatpak browsers cannot access the KeePassXC socket.

# Waybar

Waybar is configured at `~/.config/waybar/config.jsonc` (symlinked from `dotfiles/home/.config/waybar/config.jsonc`).

The Ubuntu system default (`/etc/xdg/waybar/config.jsonc`) includes `custom/media`, `custom/power`, and `mpd` modules that require scripts and services not present in a minimal setup — it will crash on first start without user config.

The user config uses safe built-in modules only. Waybar icons use Unicode characters from common symbol fonts; for the full icon set install a Nerd Font or Font Awesome:

``` bash
sudo apt install fonts-font-awesome
```

## One-time setup

Ubuntu enables `waybar.service` in the systemd user session by default (`preset: enabled`). When the graphical session activates, systemd starts waybar with the **system** config before Sway has a chance to start it with the user config — causing two competing instances and unreliable bar display.

Mask the service so Sway exclusively manages waybar via `swaybar_command`. `disable` alone is insufficient because the package preset enables it in global scope — `mask` creates a `/dev/null` symlink that overrides all presets:

``` bash
systemctl --user mask waybar
```

## Colour scheme

`style.css` is monotone by default; colour only means a level, the same one in
every module (the header of `style.css` is the reference):

| Level | Colour | Meaning, e.g. |
| ----- | ------ | ------------- |
| info | blue | intentional, benign, not the default — auto keep-awake, benign modes |
| notice | yellow | stay aware of it — manual keep-awake, power-saver/performance, System mode |
| warn | orange | getting risky — high load, power-warn |
| crit | red | broken or dangerous — network down, critical notification, confirmations |

Escalation is two-step: first the **text** takes the colour (worth noticing,
nothing to do — CPU at 80%), then the segment **inverts** (needs attention —
RAM at 90%, volume above 100%, network down). Thresholds are waybar `"states"` in
`config.jsonc`, which add the state name as a CSS class.

- **Volume and microphone are custom modules** (`custom/volume`, `custom/mic`,
  both `bin/audio-status`, event driven via `pactl subscribe`), not waybar's
  `pulseaudio` module. Why: its `"states"` match "at or below" and only
  cover the output, so a value above the highest bound (pavucontrol allows
  153%, +11 dB) matched no state and looked *safer* than 100%; and one set of
  thresholds cannot fit headphones (port type Headphones/Headset/Handsfree or
  a headset icon, which includes Bluetooth) and speakers alike. The script
  picks a class, `style.css` colours it; the threshold table is in the
  script's header:

  | | muted | low | notice | warn | hot | crit |
  | - | - | - | - | - | - | - |
  | output, headphones | 0 | | 70-89 | 90-100 | 101-114 | 115+ |
  | output, other | 0 | | 100 | 101-114 | 115-124 | 125+ |
  | input | 0 | 1-19 | 101-114 | | 115-124 | 125+ |

  Muted counts as 0% and is red inverted; notice/low = yellow text, warn =
  yellow, hot = orange, crit = red (inverted). Above 100% is digital gain: it
  clips loud signals and, on the input, lifts the noise floor. Clicks open
  `pavucontrol -t 3` (Output Devices) / `-t 4` (Input Devices); scrolling the
  volume changes 5%, capped at 100%. Mute toggle on the MX Mechanical: Fn+F9,
  see [keyboard input](../reference/keyboard-input.md).
- **Write Font Awesome glyphs as `\uXXXX` JSON escapes** in `config.jsonc`.
  The BMP private-use glyphs (U+F000–F8FF) had silently gone missing from the
  file (wifi, volume, scratchpad showed no icon). Nerd Font glyphs outside the
  BMP (`󰍛` U+F035B) survive as literal characters.
- Modules are dark segments on a darker bar with a small gap; the window title
  has no segment (context, not status).

# Binding modes & overlay

Every meta mode name follows one format, parsed by `bin/sway-mode-osd` — the
mode name is the *only* copy of the help text:

``` text
set $mode_x Title | Group: [k]ey text · [K] other | Group2: ...
```

The first `|` segment is the title, each further segment one row, `[...]`
marks a key. The title sets the severity: `System` is **danger** (yellow), a
title ending in `?` is a **confirmation** (red, blinking in the bar), anything
else **benign** (blue). A `set $mode_*` must come *before* any binding that
names it: sway expands variables at parse time.

| Keys | Mode |
| ---- | ---- |
| `$mod+x` | Window: close / force-kill, resize (repeatable, live size shown) |
| `$mod+Escape` | System: lock, reload, exit, awake, power, BT reset, nag |
| `$mod+Alt+x` | Arrange windows |
| `AltGr+Scroll_Lock` | Pointer acceleration |
| `$mod+y` | Hyper (ANSI fallback, generated) |

Every mode leaves on `Escape`, `Return` or `Ctrl+g`, or after
`$mode_timeout_secs` (`bin/sway-mode-timeout`).

**Two displays, one source:**

- `sway-mode-osd waybar` feeds the waybar `custom/mode` module (replaces
  `sway/mode`): short title plus severity class, full help as tooltip.
  Built-in `sway/mode` only exposes `#mode`, no class per mode, and the full
  mode string got truncated on narrower outputs.
- `sway-mode-osd daemon` (`exec_always … --replace` in `90-launch-apps.conf`)
  draws a GTK4 layer-shell panel centred on the focused output: coloured
  title, key rows, and a countdown bar read from
  `$XDG_RUNTIME_DIR/sway-mode-timeout.deadline` (written by
  `sway-mode-timeout`). It takes **no keyboard and no pointer input**, so the
  mode's own bindings keep working and clicks go through.
  Requires `python3-gi python3-gi-cairo gir1.2-gtk4layershell-1.0`
  (`setup/packages/desktop.list`); without them it raises a notification
  saying so and the bar label still works.

**Keyboard confirmations instead of swaynag.** swaynag has no keyboard
handling at all. Exit (`X`), reboot (`R`) and shutdown (`D`) enter a
confirmation mode: the same key again or `Return` confirms; `Escape`,
`Ctrl+g` or the timeout cancel. Unbound keys pass through to the focused
window, so typing on cannot confirm (verified).

**Config errors.** `$mod+Escape c` runs `bin/sway-reload`: `sway --validate`
first (needs `--unsupported-gpu` on Nvidia, harmless elsewhere), reload only
when valid; errors go to a critical notification and the running config
stays. `swaynag_command sway-nag` (top of the main config) keeps swaynag for
errors sway itself reports, but saves the details:
`$mod+Escape e` shows them in a terminal, `$mod+Escape n` dismisses every nag.

**Feedback.** `$mod+x c` / `k` (`bin/sway-kill-focused [--close]`) and
`sway-reload` confirm via a short `swayosd-client --custom-message` OSD: big,
centred, not muted by Do Not Disturb. The notification stays as the record.

**Considered and not used:**

- *rofi `-dmenu -auto-select` as a mode menu*: works single-key, but has a
  startup lag in which a fast `$mod+x k` types `k` into the focused window,
  cannot repeat (held resize keys), and grabs the keyboard. Kept for pickers
  over dynamic lists.
- *vicinae dmenu*: no auto-select (`vicinae dmenu --help`).
- *wlr-which-key*: not in apt, replaces sway modes and grabs the keyboard.
- *swaync notification as the help panel*: hidden by DND, clutters history.
- *`mode --pango_markup` colouring*: works without a script, but ugly mode names.

What went wrong while building this:
[sway-mode-osd-and-resize-timeout.md](../troubleshooting/sway-mode-osd-and-resize-timeout.md).

# Tray applet startup ordering

Tray applets (KeePassXC, NordVPN, Trayscale, Nextcloud, Blueman, Solaar, CopyQ) must not start until **waybar's system tray is ready to host them**. Launched too early, they register their `StatusNotifierItem` before the tray exists, end up with no icon, and have to be restarted by hand.

The old workaround, copy-pasted onto every tray `exec`, only *guessed* at readiness:

``` bash
# don't: proves the process exists, not that the tray is ready
exec sh -c 'until pgrep -x waybar > /dev/null; do sleep 1; done; sleep 2; keepassxc'
```

`pgrep` only confirms waybar's *process* is up, so the trailing `sleep 2` was a race-prone guess at how long the tray module needs. The real dependency is the **`org.kde.StatusNotifierWatcher`** D-Bus name, which waybar's tray module registers on the session bus once it can host items (verified live: waybar also owns `org.kde.StatusNotifierHost-<pid>`).

`~/bin/sway-run-after-waybar` (symlinked from `dotfiles/bin/sway-run-after-waybar`) blocks on that name via `gdbus wait`, then execs the command — deterministic, not timed. A timeout guard (default 30 s, `-t SECS`) launches the app anyway if the tray never appears, so a missing bar never silently swallows an applet.

``` bash
# do: wait for the actual tray-ready signal, then launch
exec sway-run-after-waybar flatpak run org.keepassxc.KeePassXC
exec sway-run-after-waybar copyq
```

`nm-applet` is the deliberate exception — it dedupes itself over D-Bus (and is also started via XDG autostart), so it launches directly with no wait.

Inspect the tray state on the live session:

``` bash
busctl --user list | grep -i StatusNotifier
# waybar owns org.kde.StatusNotifierWatcher + org.kde.StatusNotifierHost-<pid>;
# each applet owns an org.kde.StatusNotifierItem-<pid>-N
```

> [!NOTE]
> The tray `exec` lines use `exec`, not `exec_always`, so `swaymsg reload` does
> **not** re-run them — a reload never relaunches (or kills) the applets. They
> run only on a fresh Sway start, which is where the tray race lives.

# Screenshots

`grimshot` (a `grim` + `slurp` wrapper) is bound to `Print`, `AltGr+F8` and
`$hyper+p`; Fn+F8 on the MX Mechanical is a Solaar rule (it sends
Super+Shift+S, not Super+Shift+R as noted earlier). Adding `Ctrl` (on AltGr+F8
also `Shift`) switches from the current output to
"select an area, window or output". Every binding uses `savecopy` — the shot is
written to a file *and* put on the clipboard — followed by the freedesktop
`screen-capture` shutter sound (`canberra-gtk-play`, from
`gnome-session-canberra`), because a notification can be occluded in fullscreen
gamescope while audio always mixes in.

**The target directory has to exist.** `grim` does not create it, and grimshot
reports the resulting failure as the thoroughly unhelpful `Error: Unable to
invoke grim` — while `slurp` still lets you select an area first, and flameshot
keeps working, which makes it look like a grim bug. It is not: see
[xdg-user-dirs.md](xdg-user-dirs.md), automated by
[`setup/modules/15-xdg-dirs.sh`](../../setup/modules/15-xdg-dirs.sh).

The bindings pass an explicit filename
(`2026-08-15T151219.153_screen.png`, `…_select.png`) instead of grimshot's
default `date -Ins`, which yields `2026-08-15T14:55:41,457393075+02:00.png` —
colons, a decimal comma and nanoseconds. The milliseconds (`date` `%3N`, *not*
`%s` — that is epoch seconds) are there purely so two shots in the same second
cannot overwrite each other.

`flameshot` stays installed as the GUI alternative — the equivalent bindings sit
commented out next to the grimshot ones in the Sway config.

# Notifications

`swaync` (SwayNotificationCenter) is the notification daemon, started via
`exec systemctl --user start swaync.service` in `90-launch-apps.conf`. Without a
daemon, apps silently drop notifications or log errors to stderr. It replaced
`mako` (2026-10-06), which (left on its defaults) showed every notification as a
large popup in one flat stack, and has no action buttons (actions only via a
`makoctl menu` picker).

**Why a systemd unit, not a bare `exec`** (learned 2026-10-07): swaync 0.12.4
crashes when an output disappears (monitor sleep, suspend/resume:
`Gtk-CRITICAL gtk_native_unrealize`). With a bare `exec` nothing restarts it.
The packaged `/usr/lib/systemd/user/swaync.service` plus the repo drop-in
`~/.config/systemd/user/swaync.service.d/restart.conf` gives:

- `Restart=always`, `RestartSec=1`: back within ~1 s after a crash.
  Verified with `kill -KILL`. Notifications shown at crash time are lost;
  the waybar watchers' subscription reconnects by itself.
- `Environment=PATH=%h/bin:…`: the user manager's PATH lacks `~/bin`, where the
  hook scripts live. Without it every `swaync-waybar` / `swaync-focus-urgent`
  hook silently fails.

**mako must not be installed alongside.** Its package ships a D-Bus activation
file plus `mako.service`. Once swaync is gone, the next notification starts mako
instead (a similar-looking popup, the waybar count stays 0). Worse, with two
units claiming `org.freedesktop.Notifications`, systemd refuses to start
*either* ("Two services allocated for the same bus name"). Then every
`swaync-client` call (waybar, `$mod+n` keys) blocks forever, even with `-sw`.
Fix: `sudo apt remove mako-notifier`
(automated: `setup/packages/obsolete-desktop.list`, applied by `system-setup 00-apt-base`). Stopgap without sudo:
`systemctl --user mask mako.service`.

Do Not Disturb survives daemon restarts, since swaync stores it persistently.
If popups seem to have stopped, check the slashed bell in waybar first.

What the config (`~/.config/swaync/config.json`) sets up:

- **Grouping**: the control-center panel groups notifications per app;
  each group collapses and can be cleared as a whole.
- **Timeouts by urgency**: low 3 s, normal 8 s, critical never (stays
  until acted on) and plays `dialog-warning.oga`.
- **Scripts**: swaync runs only the **first** matching `scripts` entry per
  notification and trigger (`run-on` receive / action); there is a `break` in
  its dispatch loop (v0.12.4). Matchers also need a non-empty match
  (`RegexMatchFlags.NOTEMPTY`, so `"^"` matches nothing), hence one entry per
  urgency to cover everything: `waybar-urgency-*` (receive) and
  `click-focus-*` (action). Extra behaviour for an urgency, such as the
  critical sound, is chained into that entry's `exec` (`/bin/sh -c`) rather
  than added as a separate entry, which would never run.
- **Transient rules** (`notification-visibility`): Bluetooth (blueman) and the
  repo's own status tools (`sway-awake`, `sway-kill`, `sway-winfo`,
  `bt-audio-reset`, `grimshot`) pop up briefly but are never kept in the
  panel, so they don't pile up. Rules match on app-name, summary, body,
  category or urgency (regex); states are `enabled`, `transient`, `muted`
  (panel only, no popup), `ignored`.
- **Action buttons** render inline, so scripts can offer choices:
  `notify-send --wait -A taken=Taken -A snooze="Snooze 30m" "Meds" "Take now"`
  prints the chosen action ID on stdout.
- **Click-to-focus**: on a click swaync hands the app an xdg-activation
  token, but sway 1.11 only *activates* for tokens from a client that had
  keyboard focus; swaync's popup is a layer surface that never does, so sway
  just marks the window urgent (red workspace, `focus_on_window_activation`
  notwithstanding). The `click-focus-*` action scripts run
  `bin/swaync-focus-urgent`, which waits up to ~1.5 s for a window that
  turns urgent after the click, or an urgent window of the notifying app
  (app_id matched against desktop-entry / app-name; it may still be urgent
  from an earlier click), then focuses it (switching workspace, raising it
  from a tab group). Apps that ignore the click simply time out. Each click
  is logged to `$XDG_RUNTIME_DIR/swaync-focus-urgent.log`.

Not supported: merging identical notifications that an app sends without
reusing its `replaces_id` (they still land in the same app group). Apps that
do not handle xdg-activation also won't get focused.

| Key | Action |
| --- | ------ |
| `$mod+n` | Toggle the control-center panel |
| `$mod+Shift+n` | Clear all |
| `$mod+Ctrl+n` | Dismiss the latest popup |
| `$mod+Alt+n` | Toggle Do Not Disturb |

Waybar `group/notification` (rightmost, so the mouse lands on it by throwing
it into the corner): bell + unread count, fed by `bin/swaync-waybar`. Left-click
opens the panel, right-click toggles DND. Colour follows the highest urgency
still present (`.low` / `.normal` / `.critical`, `.dnd` added in DND); counts
above 99 show as `∞`. swaync itself only publishes count + DND, so the script
tracks urgencies: swaync's `waybar-urgency-*` scripts call
`swaync-waybar record`, and the watchers drop ids on the `NotificationClosed`
D-Bus signal. Bell and count are two modules so each keeps a fixed width
(`min-width` in `style.css`).

Reload after editing the config: `swaync-client -R -sw` (config) and
`swaync-client -rs -sw` (CSS).

# Volume / Brightness OSD (swayosd)

`swayosd` draws the on-screen volume/brightness overlay and applies the change (PipeWire/WirePlumber-aware). The keys are bound in the Sway config to `swayosd-client` (`XF86AudioRaiseVolume` etc., plus `$mod+Alt+=/-/0`); those talk over D-Bus to a running `swayosd-server`.

**Server as a systemd user unit.** The server runs via `~/.config/systemd/user/swayosd.service` (deployed from `home/.config/systemd/user/swayosd.service`), started from the Sway config with `exec systemctl --user start swayosd.service` — *after* the `dbus-update-activation-environment --systemd` line, so it inherits `WAYLAND_DISPLAY`. No `systemctl --user enable` is needed; deploying the two files is enough.

Why a unit instead of a bare `exec swayosd-server`: the server registers **two** session-bus names (`org.erikreider.swayosd` and `org.erikreider.swayosd-server`, the latter is what `swayosd-client` calls). Started too early it can win the first name but never finish registering the second, leaving the volume keys silently dead (`org.freedesktop.DBus.Error.ServiceUnknown`) while the process still appears to run. `Restart=on-failure` in the unit recovers from that race automatically.

Diagnosing if the keys ever go dead again:

``` bash
busctl --user list | grep erikreider          # both names must be present
systemctl --user restart swayosd.service       # re-register cleanly
```

`swayosd` also ships `swayosd-libinput-backend.service`, a system service that grabs input globally so swayosd can show an OSD for keys it captures itself (Caps/Scroll/Num-Lock). **This setup does not use it** — the media keys are bound in the Sway config — and it plays no part in the volume/brightness OSD. It ships disabled; leave it that way (no action needed). If a package upgrade ever enables it per its preset, that is harmless. A `SwayOSD LibInput Backend isn't available, waiting...` line from the server (`journalctl --user -u swayosd.service`) is expected and can be ignored.

# Idle Inhibit & Keep-Awake

`swayidle` locks after 15 min, locks the secret stores at 30 min (`bin/lock-secrets` — see [security.md](security.md#locking-secrets-on-screen-lock-and-suspend)), and blanks the display after 60 min (see the `exec swayidle` line in the Sway config). Two mechanisms suppress this when appropriate, and a waybar module shows the current state at a glance.

**Automatic (media/games)** — `wayland-pipewire-idle-inhibit` keeps the screen awake whenever audio plays through PipeWire, filtering short notification sounds via `media_minimum_duration` (config: `~/.config/wayland-pipewire-idle-inhibit/config.toml`). Apps that set their own inhibitor (Firefox video, mpv) and any fullscreen window (`inhibit_idle fullscreen` catch-all) are covered too. These register as **application** inhibitors.

Install: `system-setup 23-nix` (Nix + `setup/packages/nix-desktop.list`, see
[nix.md](nix.md)). Restart sway afterwards from a fresh shell, so it inherits
`~/.nix-profile/bin`. By hand, with Nix already set up:

``` bash
nix profile add nixpkgs#wayland-pipewire-idle-inhibit
```

Alternatives: `cargo install wayland-pipewire-idle-inhibit` (needs `libpipewire-0.3-dev libspa-0.2-dev clang`), or the AUR/Nixpkgs packages.

**Manual (`sway-awake`)** — `bin/sway-awake` toggles a keep-awake state on demand. It holds a Sway **user** idle inhibitor via a tiny invisible holder window (app_id `sway-awake-idle-inhibitor`), which is what lets the bar tell manual mode apart from automatic mode.

``` bash
sway-awake toggle          # on/off
sway-awake toggle 30m      # on, auto-off after 30 min (also: 45s, 90, 1h)
sway-awake status          # off / manual / auto
```

- Hotkey: `$mod+Escape` enters the system mode, then `a` toggles (or `Shift+a` toggles with a 30-min auto-off).
- Waybar `custom/sway-awake` module: coffee = manual (yellow text), film = auto (blue text), moon = off (dim). Left-click toggles, right-click enables a 30-min auto-off. Colors encode *why* the screen is awake (manual vs media), not which button was pressed. The timeout uses a transient `systemd --user` timer (`sway-awake-timeout`).
- Dependency: the bar's automatic (blue) state uses `pactl` to detect active audio — install `pulseaudio-utils` (`sudo apt install pulseaudio-utils`). Without it, media that does not set its own inhibitor is still kept awake by the PipeWire tool, but the bar will not surface the blue "auto" state.

# Nvidia Proprietary Drivers

The `sway-start` script auto-detects the proprietary Nvidia driver (via `/sys/module/nvidia`) and, when active, sets:

- `WLR_NO_HARDWARE_CURSORS=1` — software cursor (hardware cursors not supported by the proprietary driver under wlroots)

- `sway --unsupported-gpu` — required flag for the proprietary driver

`XDG_CURRENT_DESKTOP=sway` is set unconditionally (required for portal backend selection regardless of GPU driver).

Detection (and thus the flag/vars above) goes away on its own once the open kernel modules (nvidia-open) or Nouveau are in use — no script changes needed. Use `--nvidia` / `--no-nvidia` to override the auto-detection.

# Known Harmless Log Noise

The following messages appear in `/tmp/sway.log` and can be ignored:

|  |  |
|----|----|
| Message | Reason |
| `!!! Proprietary Nvidia drivers are in use !!!` | Expected; suppressed by `--unsupported-gpu` |
| `compositor does not implement the XDG toplevel icon protocol` | Optional protocol; Sway does not implement it, apps fall back gracefully |
| `compositor does not implement the XDG system bell protocol` | Same as above |
| `xkbcomp: Unsupported maximum keycode 708` / virtual modifier warnings | XWayland limitation; X11 keycodes cap at 255. Harmless for Wayland-native apps. |
| `Gtk-CRITICAL: gtk_widget_get_scale_factor` | nm-applet/libayatana issue on Wayland; cosmetic, tray icon still works |
| `libayatana-appindicator is deprecated` | nm-applet upstream issue; no user impact |
