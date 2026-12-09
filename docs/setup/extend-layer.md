---
title: Extend layer (DreymaR) on keyd
hosts: [motoko, puppet]
status: open
revisit: 2027-01
tags: [keyboard, keyd, xkb, colemak, extend, sway, vscode, autohotkey]
automated_by: setup/modules/45-keyd.sh
updated: 2026-12-09
---

# Extend layer

DreymaR's *Extend* layer: hold CapsLock for a navigation / editing layer with
home-row modifiers, plus *Extend2* (CapsLock + AltGr) for a NumPad.
`status: open` until puppet runs it too.

Upstream: <https://dreymar.colemak.org/layers-extend.html>

| Platform | Implementation |
| -------- | -------------- |
| Linux | keyd: `setup/files/keyd/extend.conf` → `/etc/keyd/extend.conf` ([45-keyd](../../setup/modules/45-keyd.sh)) |
| Windows (work) | `~/git/AutoHotkey/Incl/Extend.ahk` (AHK v2; EPKL is not allowed there). The reference: both behave the same wherever possible |

History: 2026-11 to 2026-12-09 Extend was pure XKB (`custom(extend)` plus a
vendored `symbols/extend`, see git history). It cost auto-repeat on a/r/s/t
in every group, sent `Undo`/`XF86Copy` keysyms instead of Ctrl+Z/C, showed
CapsLock to VS Code (chord prefixes, T-then-S fired Ctrl+S), and gave no
Extend in XWayland or on the TTY. keyd fixes all of it.

## Architecture

keyd grabs the physical keyboard and emits **real keycodes** from a virtual
keyboard. CapsLock is a pure layer key and emits nothing. sway applies the
custom XKB layout to that virtual keyboard like to any other, so:

- **XKB** (`home/.config/xkb/symbols/custom`) does only layout, AltGr and
  Hyper: groups `custom(basic)` (Colemak, default) and `custom(qwerty)`
  (games), toggled by `Scroll_Lock` / `$mod+Insert` (`bin/kbd-layout-toggle`).
- **keyd** works on physical positions (evdev names = QWERTY positions), so
  Extend is identical in both groups, and also in XWayland, Wine and the TTY.
- **`<CAPS>` is `VoidSymbol`** in XKB: an un-grabbed keyboard or a stopped
  keyd never types anything with it. CapsLock itself is Ext+Esc; Shift
  releases it (`shift:breaks_caps`).

### Spare keycodes

Three outputs must not depend on the active group, so keyd sends keycodes no
physical key has and `custom(mods)` maps them in every group:

| Extend key | keyd sends | XKB key | Keysym |
| ---------- | ---------- | ------- | ------ |
| Ext+`/` | `setup` | `<I149>` | `Multi_key` (Compose) |
| Ext+Esc | `move` | `<I183>` | `Caps_Lock` |
| Ext2+`\` | `edit` | `<I184>` | `colon` (Shift+; under QWERTY, Shift+p under Colemak) |

Only keycodes **no other symbols file defines** work: `inet(evdev)` is merged
after the layout and overrides group 1. `<FK22>`–`<FK24>` failed that way
(`XF86Touchpad*`). Check a candidate with
`xkbcli compile-keymap --layout custom --variant basic | grep -A3 '<I149>'`.

### Device match

`[ids]` = `k:046d:c548`: the Logitech Bolt receiver (MX Mechanical Mini on
motoko). It also carries the MX Anywhere 3S; `k:` keeps the mouse node out.
keyd matches two nodes, the keyboard and its `Consumer Control` (media keys,
re-emitted unchanged). The full ID with keyd's hash (`046d:c548:ee80da6c`)
would match only the keyboard, but whether the hash survives a re-plug is
unknown. Solaar's diverted keys go over HID++ and are unaffected.

**Never `*`**: the 2026-08 keyd attempt locked the keyboard out partly that
way ([../troubleshooting/xkb-altgr-key-mappings.md](../troubleshooting/xkb-altgr-key-mappings.md)).
A USB keyboard (the Filco on motoko) stays un-grabbed as fallback: plain
Colemak, CapsLock dead. A new host adds its keyboard's ID to `[ids]`
(`sudo keyd.rvaiya monitor` shows it); a device ID may appear in one config
file only.

## The layers

Letters are **Colemak** letters (what the key types). Unassigned keys are
`noop` (swallowed, never type a letter).

### Extend1 (CapsLock held)

``` text
+------+------+------+------+------+------+------+------+------+------+------+------+------+
|`     |1     |2     |3     |4     |5     |6     |7     |8     |9     |0     |-     |=     |
|      | F1   | F2   | F3   | F4   | F5   | F6   | F7   | F8   | F9   | F10  | F11  | F12  |
+------+------+------+------+------+------+------+------+------+------+------+------+------+
|Tab   |Q     |W     |F     |P     |G     |J     |L     |U     |Y     |;     |[     |]     |
|      | Esc  |      | Back | Fwd  |      | PgUp | Home | Up   | End  | Del  | Esc  | Ins  |
+------+------+------+------+------+------+------+------+------+------+------+------+------+
|Caps  |A     |R     |S     |T     |D     |H     |N     |E     |I     |O     |'     |\     |
| EXT  | Alt  | Super| Shift| Ctrl |      | PgDn | Left | Down | Right| BkSp | Menu | Fav  |
+------+------+------+------+------+------+------+------+------+------+------+------+------+
|ISO   |Z     |X     |C     |V     |B     |K     |M     |,     |.     |/     |
|Hyper | C-z  | C-x  | C-c  | C-v  |      |      |      |      |      |Compse|
+------+------+------+------+------+------+------+------+------+------+------+
Esc = CapsLock   Space = Enter   Enter = Print   F1-F12 = media keys
```

Media keys on Ext+F1…F12, same order as Windows: Play, Prev, Next, Stop,
Mute, Vol-, Vol+, Media, Browser Home, Search, My Computer, Calculator.

The **home-row modifiers** A/R/S/T = Alt/Super/Shift/Ctrl are keyd modifier
layers (`layer(alt)` etc.); they chord with the rest of Extend, and physical
modifiers pass through:

- `Ext+T+N` → Ctrl+Left (previous word), `Ext+S+T+N` → Ctrl+Shift+Left
- `Ext+T+O` → Ctrl+Backspace, `Ext+A+4` → Alt+F4
- `Ext+R+N` → Super+Left, `Shift+Ext+N` selects
- `Ext+Z` / `Shift+Ext+Z` → undo / redo (real Ctrl+Z, Ctrl+Shift+Z)

### Extend2 (CapsLock + AltGr held, either order)

keyd composite layer `[extend+altgr]`. Its bindings drop AltGr; physical
Shift/Ctrl/Super still apply (Shift+Ext2+S = Shift+Down). Every key Extend1
binds is bound here too, so nothing falls through with AltGr attached.

``` text
 1 2 3 4 5 6 | 7   8   9   0   -   =     ->  ! @ # $ % ^ | KP7 KP8 KP9 KP- KP* KP=
 Q W F P G   | J    L   U   Y   ;   [  ]  ->  Home Up End Del Esc | PgUp KP4 KP5 KP6 KP+ ( )
 A R S T D   | H    N   E   I   O   '  \  ->  Left Down Right BkSp - | PgDn KP1 KP2 KP3 KPEnter ' :
 Z X C V B   | K M , . /                  ->  C-z C-x C-c C-v - | , KP0 KP0 KP. KP/
 Space = Space, Enter = KPEnter, Esc = CapsLock
```

`numpad:mac` keeps KP keys on digits. Windows types `=` for KP=.

## Setup

``` shell
keyd-test setup/files/keyd/extend.conf   # try a change: restores /etc/keyd after 90 s
system-setup 45-keyd                     # deploy: package, copy to /etc/keyd, service enabled
```

- The Debian/Ubuntu binary is **`keyd.rvaiya`** (Debian bug #1098982); service
  and `/etc/keyd/` keep their names. The package enables and starts the
  service on install; without a config it grabs nothing.
- `/etc/keyd` is not readable for users; checks need sudo.
- **No `keyd` group**: socket access is root-equivalent (man page), so no
  user is in it and `keyd-application-mapper` (not packaged anyway) is out.
  `keyd.rvaiya reload` needs sudo.
- **Change XKB and keyd together.** keyd re-creates its virtual keyboard on
  every restart, and sway compiles a keymap for it from the config *loaded
  now*. A restart while sway still names a removed variant gave that keyboard
  plain `us` (2026-12-09). Run `swaymsg reload` right before or after.
- Escape hatches: the USB fallback keyboard; SSH from another host;
  `keyd-test --revert`; keyd's panic sequence Backspace+Escape+Enter
  (terminates keyd); from a TTY `swaymsg-sock reload` (SWAYSOCK is unset
  there, `lib/aliases-linux.sh`).
- `keyd.service: Failed with result 'exit-code'` on every stop is cosmetic:
  keyd exits with status 15 on SIGTERM.

### keyd-test

`keyd-test [-t SECONDS] CONFIG` activates a config as the only one in
`/etc/keyd` and **always** restores the previous state (default 90 s). One
sudo. The restore is armed first as a transient root timer
(`systemd-run --on-active`), so it fires even if the terminal or the sudo
shell dies. State lives in `/etc/keyd/.keyd-test/` (persistent: after a reboot
mid-test the test config is still active; `keyd-test --status` says so,
`--revert` restores). Enter or Ctrl+C restore at once.

## VS Code

Workarounds removed after the switch (2026-12-09), each tested:

- `"keyboard.dispatch": "keyCode"` (settings.json): back to the default.
- `"keyboard.mapAltGrToCtrlAlt": true`: removed. Shown dimmed, but **active
  on linux**: AltGr+A/S in the editor opened "Select Tab Group" / did nothing
  instead of á/ß. It must stay off for Windows anyway (settings sync).
- `keybindings.json`: the two `ctrl+alt+insert` bindings (AltGr+Del = Insert
  arrives as plain Insert now) and every `capslock` chord.

## Known limits

1. **Terminal clipboard:** Ext+Z/X/C/V are real Ctrl+Z/X/C/V, so in foot
   Ext+C sends SIGINT, Ext+Z suspends, Ext+V does not paste. Accepted
   (`docs/TODO.md`).
2. **Compose in the VS Code editor** does nothing on linux (Ext+`/` `- >`
   types `->`), with or without keyd (`docs/TODO.md`).
3. **XWayland**: the X server cannot load `~/.config/xkb`, so
   `kbd-layout-toggle` gives it stock Colemak/US with `caps:none`. Extend
   works there; the three spare keycodes (Compose, CapsLock, `:`) do not.
4. **No tap action** on CapsLock, by choice (Windows: `EXT_TAP := ""`).
5. **zsh has no bindings for Shift+arrows or F-keys**: Ext+S+N prints `D`,
   Ext+5 a `~`, same as the real keys.
6. Hardware rollover decides whether five held keys (Ext+R+A+S+N) register.

## Validation

``` shell
# compile check with the library sway uses
xkbcli compile-keymap --layout custom,custom --variant basic,qwerty \
  --options numpad:mac,shift:breaks_caps --test

sudo journalctl -u keyd -b | grep -v ignoring     # parse errors, matched devices
sudo keyd.rvaiya monitor                          # what keyd sees (IDs, key names)
wev                                               # keysyms as sway hands them out
swaymsg -t get_inputs | jq -r '.[] | select(.type=="keyboard") | "\(.identifier) \(.xkb_active_layout_name)"'
```

Smoke test, in both groups: Ext+N/E/I/U arrows → Ext+T+N word jump → Ext+S+T+N
select → Ext+O backspace → hold Ext+E and plain `a` (both repeat) →
Ext+Z/Shift+Ext+Z → Ext+AltGr+L/U/Y = 456, Ext+AltGr+W/A/R/S arrows → AltGr
umlauts → Ext+W types nothing → Ext+Esc CapsLock, Shift releases it →
`ISO+w` opens the browser (Hyper) → fallback keyboard: Colemak, Caps dead.

## Open

- puppet: add its internal keyboard's ID to `[ids]`, then `system-setup
  45-keyd` and `swaymsg reload` back to back; USB keyboard as fallback.
- Swallowed keys (W G D B K M , . and Ext+`) are free for reassignment.
- An on/off mouse-keys mode, independent of Extend (rarely needed).
