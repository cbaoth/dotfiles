---
title: Extend layer on keyd (evdev) instead of XKB — migration handover
hosts: [motoko, puppet]
status: open
revisit: 2027-01
tags: [keyboard, keyd, xkb, colemak, extend, sway, vscode, handover]
updated: 2026-12-08
---

# Extend on keyd — migration handover

**Handover.** Written 2026-12-08 on the Windows work host, where none of this can
be tested. Nothing on Linux is implemented yet. The decisions below were made by
the user and are settled; the *Verify* items are not. Fold the result into
[extend-layer.md](extend-layer.md) and delete this note when done.

Order: **motoko first**, end to end, pushed. Then puppet, ideally as one
`system-setup` call plus at most one manual step (adding its keyboard ID).
saito: later and optional, Colemak on the TTY is all it needs.

## Why

The XKB-only Extend ([extend-layer.md](extend-layer.md), *Known limits*) costs:

- **a/r/s/t never auto-repeat, in any group** (`repeat = no`, needed for the
  Ext+A/R/S/T home-row modifiers). Breaks XnView MP (a/s prev/next image, t tag,
  hold to skim), games with WARS movement, plain typing.
- libxkbcommon ignores `Redirect`: Ext+Z/X/C/V send `Undo`/`XF86Copy`… keysyms,
  not Ctrl+Z/X/C/V; Redo works nowhere.
- **VS Code / Electron** sees CapsLock and the *physical* key: CapsLock-chord
  prefixes, T-then-S firing Ctrl+S, `keyboard.dispatch: keyCode` workaround,
  unexpected (sometimes destructive) actions.
- No Extend in XWayland/Wine/Proton or on the TTY; key recorders see CapsLock.
- Extend2 (Caps+AltGr NumPad) consumes Shift and sends KP keysyms on letter
  keycodes (Blender on Wayland likely sees the letter).
- NumLock had to give up Mod2; type hacks in `custom(extend)`.

keyd grabs the physical keyboard and emits **real keycodes** from a virtual
keyboard. CapsLock-as-layer emits nothing itself. XKB then only does layout,
AltGr and Hyper. All of the above go away.

### The 2026 keyd failure does not apply

See [../troubleshooting/xkb-altgr-key-mappings.md](../troubleshooting/xkb-altgr-key-mappings.md).
keyd's *Unicode* output breaks under sway (sway puts `custom(...)` on the keyd
virtual keyboard and reinterprets keyd's spare keycodes). Extend only emits
standard keycodes, and sway applying Colemak to the virtual keyboard is exactly
what we want. The other causes (a forgotten `/etc/keyd/default.conf`, a global
device filter, keyboard dead even on the TTY) are setup discipline, handled by
the safety net below. Append a short "Retry 2026-12" section to that note.

## Decisions (user, 2026-12-08)

- Tool: **keyd** (apt, Ubuntu universe; 2.5.0 on 26.04). Not kanata.
- XKB groups: **two**, Colemak (default) and QWERTY (games). `custom(basic)`
  (Colemak with Caps=Ctrl) is dropped; `custom(extend)` becomes plain Colemak.
- **Extend in both groups.** keyd works on physical positions, so Extend is
  identical under QWERTY; `kbd-layout-toggle` no longer touches CapsLock.
- CapsLock key = Extend (hold) everywhere. **No tap action** (parity with
  Windows `EXT_TAP := ""`).
- Without keyd (service stopped, or an un-grabbed fallback keyboard): XKB
  `<CAPS>` = **VoidSymbol** (dead, never destructive).
- CapsLock function stays reachable as **Ext+Esc**; additionally **Shift turns
  CapsLock off** (`shift:breaks_caps`), as a rescue for an accidental CapsLock.
- **Extend2** = DreymaR NumPad layer, **hold Caps+AltGr** (either order), left
  nav block. No toggle mode. Physical modifiers pass through (Super+Ext2-S =
  Super+Right, Shift+Ext2-A selects). No Shift-level arrow glyphs (upstream's
  ⇖⇑⇗… on level 8 are dropped).
- **Mouse keys removed** (Ext+W/G/D/B/K/M/,/.); unassigned Extend keys are
  **swallowed** (never type a letter). keyd: map them to `noop` explicitly, a
  key missing from a layer falls through to the base layer.
- Windows and Linux behave the same wherever possible. The Windows side is done
  (`~/git/AutoHotkey/Incl/Extend.ahk`, 2026-12-08); use it as the reference.

## Target mapping

keyd uses **evdev key names = QWERTY positions**. The Colemak letter the key
types is in brackets. Output keycodes go through the active XKB group, so a
*letter* output means that key position: `C-z` is Ctrl + the key at QWERTY z,
which is z in both Colemak and QWERTY (z x c v share positions).

### Extend1 (Caps held)

| Key (Cmk) | Output | | Key (Cmk) | Output |
| --- | --- | --- | --- | --- |
| `esc` | CapsLock (see *Verify 4*) | | `h` (H) | pagedown |
| `1`…`0 - =` | F1…F12 | | `j` (N) | left |
| `q` (Q) | esc | | `k` (E) | down |
| `w` (W) | noop | | `l` (I) | right |
| `e` (F) | back | | `;` (O) | backspace |
| `r` (P) | forward | | `'` (') | Menu (`compose` keycode → XKB Menu) |
| `t` (G) | noop | | `\` | favorites / bookmarks |
| `y` (J) | pageup | | `z x c v` | `C-z C-x C-c C-v` |
| `u` (L) | home | | `b n m , .` (B K M , .) | noop |
| `i` (U) | up | | `/` | today Compose — keep or noop? *ask* |
| `o` (Y) | end | | `space` | enter |
| `p` (;) | delete | | `enter` | sysrq/print (Windows parity; today plain Enter on linux) |
| `[` | esc | | `]` | insert |
| `a` (A) | **Alt** (held) | | `s` (R) | **Super** (held) |
| `d` (S) | **Shift** (held) | | `f` (T) | **Ctrl** (held) |
| `g` (D) | noop | | `` ` `` | noop |

Home-row modifiers in keyd are modifier layers (`a = layer(alt)`,
`s = layer(meta)`, `d = layer(shift)`, `f = layer(control)`) and must combine
with the rest of Extend: Ext+T+N = Ctrl+Left, Ext+S+T+N = Ctrl+Shift+Left,
Ext+R+N = Super+Left, Ext+A+4 = Alt+F4. Physical Shift passes through
(Shift+Ext+N selects).

F-row: Windows has media keys on Ext+F1…F12 (Play Prev Next Stop Mute Vol- Vol+
Media BrowserHome Search App1 App2). Linux left `extend(lv5_fk)` out because it
ate Ctrl+Alt+F# and collided with `$altgr+F#` — both no longer apply when it
only fires with Caps held. Add for parity unless it collides with something.

### Extend2 (Caps + AltGr held) — keyd composite layer `[extend+altgr]`

```
 1 2 3 4 5 6 | 7   8   9   0   -   =       ->  ! @ # $ % ^ | KP7 KP8 KP9 KP- KP* KP=
 q w e r t   | y    u   i   o   p   [   ]  (Cmk Q W F P G | J L U Y ; [ ])
   Home Up End Del Esc | PgUp KP4 KP5 KP6 KP+ ( )
 a s d f g   | h    j   k   l   ;   '   \  (Cmk A R S T D | H N E I O ' \)
   Left Down Right BkSp noop | PgDn KP1 KP2 KP3 KPEnter ' :
 z x c v b   | n m , . /                   (Cmk Z X C V B | K M , . /)
   C-z C-x C-c C-v noop | , KP0 KP0 KP. KP/
 space = space, enter = KPEnter; keys not listed: fall back to Extend1
```

No home-row modifiers in Extend2; modifiers come from physical keys.
Symbols are emitted as shifted keycodes; `S-1` = `!` etc. are the same in
Colemak and QWERTY, but **`:` is `S-p` under Colemak and `P` under QWERTY**
(the semicolon key moved). Accept that, or drop the key (*ask*).
`numpad:mac` stays in `xkb_options`, so KP keys are always digits.

## Safety net — build and confirm BEFORE the first remap

1. **Fallback keyboard.** Identify every keyboard (`keyd monitor`, `evtest`,
   `swaymsg -t get_inputs`). Pick a fallback that keyd must **not** grab and
   confirm with the user that it is plugged in and works.
2. **Allowlist, never `*`.** `[ids]` lists only the target keyboard(s)
   (`vendor:product`; check `man keyd` of the installed version for `k:`/`m:`
   prefixes and exclusions). Logitech receivers expose keyboard and mouse
   nodes with the same IDs: make sure only the keyboard node is grabbed. USB
   vendor:product IDs are fine for this public repo.
3. **Start, don't enable**, while testing: a reboot always returns to plain XKB.
   Remove the Ubuntu package's default config if it ships one (the 2026 failure).
4. **Dead-man switch `kbd-remap-try`** (`bin/`, bash, per
   `cb-shell-script.instructions.md`): starts or reloads keyd with the candidate
   config and arms a rollback with `systemd-run --on-active=120` (stop keyd or
   restore the last good config). The user disarms it with a command **typed
   through the new mapping**; only then `enable`. Reuse it for every later config
   change. It needs root: stage the runs via `ccrun` (see `AGENTS.md`).
5. keyd's panic sequence (Backspace+Escape+Enter terminates keyd) and SSH from
   another host are the last resort. Tell the user both before the first run.

## Implementation outline

1. `setup/` module for keyd: package, config deployed to `/etc/keyd/` (copy or
   install, **not** a symlink into `/home`: root must not depend on a user
   clone, see `AGENTS.md` *Root*), service, `keyd` group membership for
   reload without sudo if the package provides it (*verify*). One committed
   config with the `[ids]` of all hosts' keyboards, so puppet needs no edits
   beyond adding its ID. Document with `automated_by:` / `MODULE_DOC`.
2. keyd config: Extend1 + Extend2 as above, plus `capslock = layer(extend)`.
3. XKB (`home/.config/xkb/symbols/custom`), after keyd works:
   - drop `custom(extend)`'s Extend parts, the vendored `symbols/extend`, all
     `repeat = no`, the `*_WITH_LEVEL5_LOCK` re-typing, `custom(mods)`'s
     Mod2/`<LVL5>`/`<NMLK>` plumbing (NumLock no longer has to give up Mod2;
     the sway comments about it go too). Keep Hyper on `<LSGT>`, AltGr
     level 4 arrows, AltGr+Del = Insert.
   - `<CAPS>` = VoidSymbol in both groups; `shift:breaks_caps`; keep `numpad:mac`.
   - sway `10-output-input.conf`: two groups, new options.
     `kbd-layout-toggle`: two groups, XWayland `setxkbmap` without
     `ctrl:nocaps` (Caps is dead there too; keyd already gives XWayland Extend),
     waybar/OSD labels.
4. VS Code (Linux): see below.
5. Docs: rewrite [extend-layer.md](extend-layer.md) (architecture, both maps,
   new Known limits, validation), update `sway.md`, `sway-wslg.md` (its NumLock
   note), `docs/TODO.md` (*Keyboard — Extend layer* section), the troubleshooting
   note. Delete this handover.

## VS Code (Linux)

Today's workarounds, to be **removed once keyd works** (each one tested before
and after):

- `"keyboard.dispatch": "keyCode"` in user `settings.json` → back to default.
- `~/.config/Code/User/keybindings.json`: every binding that mentions
  `capslock` (the disabled `capslock z` undo/redo chords and any other
  CapsLock workaround). `grep -in capslock` it, show the user the list, remove.

Keybindings come through Microsoft Settings Sync, not this repo. Keybindings
sync per platform by default (`settingsSync.keybindingsPerPlatform`), so the
Windows side is not affected; confirm that setting before editing.

Test in VS Code after the switch: Ext+N/E/I/U move the cursor on the **first**
press; Ext+S+T+N selects a word; Ext+Z/Shift+Ext+Z undo/redo; Ext+Q closes the
command palette; Ext+1 = F1; holding T then pressing S does **not** save; the
keybinding recorder shows `LeftArrow` for Ext+N, never `CapsLock`.

## Verify (unknown until tested)

1. keyd layer lookup: with `[extend]` and `layer(control)` both active, does
   `j` resolve to Ctrl+Left? (Order of active layers in keyd.)
2. Composite `[extend+altgr]` activates with Caps and AltGr in either order;
   keys it does not define fall back to `[extend]`, not to plain letters.
3. AltGr (`rightalt`) still acts as LevelThree for umlauts/AltGr glyphs with
   keyd running (keyd's default `rightalt` behavior emits RightAlt).
4. **Ext+Esc vs. dead Caps:** keyd emitting `capslock` hits `<CAPS>` =
   VoidSymbol. Options: XKB `<CAPS>` = `[ VoidSymbol, Caps_Lock ]` and keyd
   sends `S-capslock` (but `shift:breaks_caps` releases the lock on the same
   Shift press, so it may only ever turn CapsLock *on*); or route Ext+Esc to an
   unused keycode mapped to `Caps_Lock` in XKB. Pick what toggles reliably.
5. Repeat: a/r/s/t repeat in both groups; Ext+E (Down) repeats; held Ext+T no
   longer arrives as Ctrl+t.
6. sway sees the keyd virtual keyboard under `type:keyboard` and applies the
   custom layout (`swaymsg -t get_inputs`); no per-device block needed.
7. Blender (Wayland) receives KP keys from Extend2; Explorer-like tree views
   (Nautilus?) expand with KP+/KP-.
8. XWayland app (e.g. a Wine program) and a TTY get Extend.
9. Hardware rollover: Ext+R+A+S+N (five keys) registers.

## Smoke test (both groups, Colemak and QWERTY)

Arrows and Ext+T+N / Ext+S+T+N word jump and select → Ext+O backspace → hold
Ext+E (repeat) → hold `a` (repeat) → Ext+Z/X/C/V → Ext+AltGr+7/L/N/M digits,
Ext+AltGr+W/A/R/S arrows, Shift+Ext+AltGr+S selects → `ISO+w` still opens the
browser (Hyper) → AltGr umlauts → swallowed keys (Ext+W/B) type nothing →
fallback keyboard: plain Colemak, Caps dead → `systemctl stop keyd`: same.

## puppet

When motoko works and everything is pushed: ideally `system-setup` (or the
module alone) plus adding puppet's keyboard ID to the committed config. If it
needs more, either stage it with `ccrun` on puppet, run it over SSH, or write
a short follow-up handover for a session on puppet. The safety net applies
there too (internal keyboard grabbed, a USB keyboard as fallback).
