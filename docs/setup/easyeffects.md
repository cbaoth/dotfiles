---
title: Easy Effects (audio filters for badly mixed videos)
hosts: [motoko, puppet]
status: open
tags: [audio, pipewire, easyeffects, sway, waybar, compressor, youtube, twitch]
updated: 2026-12-15
automated_by: setup/modules/00-apt-base.sh
---

# Easy Effects: optional audio filters

Levels out streams and reaction videos where the hosts are much louder than
the content they show, and catches shouts and loud alerts. Switched on only when
needed. On trial since 2026-12-15: measured, not yet judged by ear.

- **Install:** `easyeffects` and `lsp-plugins-lv2` in
  `setup/packages/desktop.list`. The LSP plugins are only a Recommends, which
  `system-setup` skips, but compressor, limiter and equalizer need them.
- **Not started at login.** The first toggle starts it in service mode; closing
  the window keeps the filters running.
- **Set by hand in the app's preferences** (kept in
  `~/.config/easyeffects/db/`, which also holds device names and window state,
  so it is per machine and not in the repo):
  - Tray icon off: the waybar icon replaces it.
  - Style > Window > Color Scheme: Breeze Dark; the default is a light theme.
  - Experimental Features > Native window of effects: on, as an experiment. Adds
    a button to each effect that opens the LSP plugin's own window (time graph,
    more controls). These ignore sway's close command; close them with the same
    button. They open floating, sticky and centered.
  - Experimental Features > Global shortcuts (XDG): left off. Hotkeys are kept
    in the sway config, and Mod+F11 already covers the bypass.

## Controls

| Where | Action |
| ----- | ------ |
| Mod+F11 | filters on/off (global bypass), with OSD |
| waybar sliders icon, click | show/hide the window (top right, sticky) |
| waybar sliders icon, right click | filters on/off |
| waybar sliders icon, middle click | quit the app and its service (`audio-filters quit`) |

Icon: green = filters on, yellow = app running but filters off, dim = not
running (colours in `style.css`). All of it is `bin/audio-filters`. Good to know:

- The icon follows the bypass switch only: it is also green when the filter list
  is empty. It polls every 5 s.
- The script switches and polls over the app's socket
  (`$XDG_RUNTIME_DIR/EasyEffectsServer`, via `socat` from `personal.list`), not
  with `easyeffects -b N`: that command, like `-l NAME`, closes an open window
  (8.2.8) and takes 0.2 s instead of 1 ms.
- The script loads the `leveler` preset only when it starts Easy Effects itself
  and no filters were ever set up. It never loads one into a running instance:
  that would replace filters added in the window and not saved yet.
- `easyeffects --hide-window` does nothing to an already open window (8.2.8), so
  the script closes it through sway.

## Presets

Output presets live in the repo (`home/.local/share/easyeffects/output/`, linked
as a directory, see `LINK_DIRS`): whatever is saved in the window shows up in
`git status` and reaches the other desktop. Load one from the window or with
`easyeffects -l NAME`.

If `dotfiles-link` replaces the preset directory while Easy Effects is running,
the app keeps watching the old one and its preset list stays empty, although
saving works. Restart it: middle click, then click the waybar icon.

### `leveler`

Compressor (threshold -36 dB, ratio 4:1, attack 10 ms, release 250 ms, makeup
+15 dB), then limiter (-3 dB). Measured with noise at typical YouTube levels,
in an isolated PipeWire instance:

| | Hosts above content | Shouts above hosts |
| - | - | - |
| off | 18 dB | 8 dB |
| `leveler` | 5 dB | 2 dB |

The host level stays the same, so switching it on and off compares fairly.

| Problem | Change |
| ------- | ------ |
| Content still too quiet | ratio up (6:1), or threshold down with makeup up |
| Audible pumping | release up (400-600 ms), ratio down |
| Noise in pauses too loud | threshold and makeup closer to 0 |
| Muffled sound | add an equalizer, +3 to +6 dB around 2-4 kHz |

## Limits

- Hosts and content share one track. While both talk, the content stays quiet.
- What a copyright filter removed cannot be brought back.
- Alerts get quieter, they do not disappear.

## Why not something else

- **Filters with a long buffer** (`dynaudnorm`, about 1.5 s look-ahead; possible
  in mpv, which keeps audio and video in sync) were no better than the
  compressor in the same kind of measurement.
- **YouTube's "Stable volume"**: switching it made no clear difference on the
  first test video.
- **A bare PipeWire filter chain** needs fewer packages but has no window to
  tune by ear.
