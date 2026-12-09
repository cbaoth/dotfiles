---
title: Invisible tray popup swallows clicks (sway, opacity 0)
hosts: [motoko]
status: resolved
tags: [sway, floating, window-rules, keepassxc, opacity]
updated: 2026-12-05
---

# Invisible tray popup swallows clicks

**Verdict: fixed** in `bin/sway-place` (`--match`) and the `$poptray` /
`$poptray_sheer` rules. No `setup/` module: script and config only.

## Symptom

Now and then a window is there but not visible: clicks on the window below do
nothing, focus and the waybar focus path jump to the invisible one, the cursor
changes over its text fields and its tooltips (separate surfaces) do show.
Seen with a locked KeePassXC after a sway restart.

## Cause

`$poptray` hid the new window (`opacity 0`) and ran `sway-place`, which moved
and revealed the **focused** window. `exec` in a `for_window` rule is
asynchronous: if the new window does not have focus by then (several apps
autostarting, an app raising itself in the background), another window gets
moved and the new one is never revealed. The failure trap in `sway-place`
revealed the focused window too. `tts-speak` had hit the same thing earlier.

## Diagnosis

Sway reports no opacity over IPC. This probe only succeeds if the window is
**not** at 0; the error `opacity value out of bounds` confirms it is (con id
from `sway-winfo`):

``` bash
swaymsg '[con_id=ID] opacity minus 0.01'   # if it succeeds, undo with "plus"
```

Rescue: `swaymsg '[con_id=ID] opacity 1'`.

## Fix

Each rule names its app (`$poptray keepassxc`), and `sway-place --match` places
the newest floating window of that app and reveals any other match.
