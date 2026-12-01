---
title: MX Mechanical Fn keys stop working — Solaar divert lost (motoko)
hosts: [motoko]
status: open
revisit: 2027-03
tags: [solaar, logitech, keyboard, hidpp, sway, fn-keys]
updated: 2026-12-01
---

# MX Mechanical Fn keys stop working: Solaar divert lost

**Recovered on its own, cause unconfirmed.** The Solaar-diverted Fn keys
(Fn+F4/F5/F6/F7/F9, see `docs/reference/keyboard-input.md`) fell back to
their stock behaviour. About an hour later they worked again, without a
recognisable fix.

## Symptoms (2026-12-01)

| Key | Expected (Solaar rule) | Observed |
| --- | ---------------------- | -------- |
| Fn+F6 | `tts-speak toggle` | tabbed container became side-by-side; pressing again did nothing |
| Fn+F9 | `mic-mute-toggle` | nothing |
| Fn+F8 | screenshot | nothing visible (separate bug, see below) |

Fn+F6 undiverted sends **Super+H**, which is `$mod+h layout splith`. That sets
the layout rather than toggling it, which is why a second press "did nothing"
(unlike `$mod+s`, `layout toggle split`). Fn+F9 undiverted sends nothing at all.

**The pattern to recognise:** a Fn key doing a sway `$mod+…` action, or nothing,
means the key is *not diverted*. It is not a sway, xkb or dotfiles problem.

## What was checked

- **Recent dotfiles commits**: none touched the Fn bindings or Solaar; dead end.
- **`swaymsg reload`**: no change (expected: sway never sees diverted keys).
- **Keyboard power off/on**: no change at the time.
- **Solaar running?** Yes, since boot (8 days). `~/.config/solaar/config.yaml`
  intact (~4.1 KB), `divert-keys` still has the Fn keys set to `1`. So Solaar's
  *wish* was right; the keyboard's actual HID++ state was not.
- **Restart Solaar** (`pkill solaar; setsid solaar -w hide &`): **no immediate
  change.** It worked again later, so either the restart only took effect on
  the keyboard's next reconnect (sleep/wake), or something else fixed it.
  Unconfirmed.
- **Kernel driver**: the Bolt receiver (`046d:c548`) is bound to `hid-generic`,
  not `hid-logitech-dj`, and `hid_logitech_*` modules are not loaded. Looked
  suspicious, but it is the same in every earlier boot, when diversion worked.
  **Not the cause**; don't chase it again unless diversion fails permanently.
- **The receiver re-enumerates almost daily** (`journalctl -k | grep c548`):
  it sits behind a USB hub that is switched to the Windows work PC (which runs
  Logi Options+). Each switch is a fresh HID++ session, and diversion is
  per-session state that Solaar must re-apply. Prime suspect for losing it, but
  **not confirmed**: the failure was noticed hours after the last switch.

## Diagnosis method that worked

`libinput` CLI is **not installed** (`libinput-tools`); a first capture attempt
failed with *No such file or directory*. `evtest` works for one device;
python3-evdev is installed and covers all receiver nodes at once:

```python
#!/usr/bin/env python3
# keycap.py [SECONDS] — print key down/up from all Logitech receiver nodes.
import select, sys, time, evdev
end = time.monotonic() + float(sys.argv[1] if len(sys.argv) > 1 else 20)
devs = {d.fd: d for d in map(evdev.InputDevice, evdev.list_devices())
        if "Logitech USB Receiver" in d.name}
while (left := end - time.monotonic()) > 0:
    for fd in select.select(list(devs), [], [], left)[0]:
        for ev in devs[fd].read():
            if ev.type == evdev.ecodes.EV_KEY and ev.value in (0, 1):
                print(devs[fd].name, "down" if ev.value else "up",
                      evdev.ecodes.KEY.get(ev.code, ev.code), flush=True)
```

Run it **yourself in a terminal** (`python3 -I keycap.py 20`) and press only
the test keys. A background capture with a timed window missed the keys and
recorded ordinary typing instead. It logs every key, passwords included.

Reading the result:

- **No output** for a Fn key: it is diverted (good). If its action still did
  not run, the problem is the Solaar rule or the command, not the diversion.
- **`LEFTMETA` + a letter**: not diverted, the stock macro reached sway.

## Fn+F8: separate, pre-existing bug

Fn+F8 is not diverted and sends **Super+Shift+S** (`$mod+Shift+s` =
`layout stacking`; from tabbed that looks like nothing happened). The sway
config binds the screenshot to `$mod+Shift+r` instead, based on an older,
wrong observation. Fix pending (Solaar rule, or keyboard-independent AltGr
bindings).

## Next time

1. Note the time. Check whether the receiver re-enumerated shortly before:
   `journalctl -k --since -3h | grep -i c548`.
2. Confirm with `keycap.py` that the keys are really undiverted.
3. Wake/reconnect the keyboard (power switch, then a keypress) and **wait** a
   few seconds before testing; then restart Solaar if still broken.
4. If it keeps happening after switching from the work PC: check whether Logi
   Options+ sets a *persistent* remap in the keyboard (Solaar lists
   `persistent-remappable-keys`), which would override the session divert.
5. Do **not** run `solaar config` / the `38-solaar` module next to a running
   Solaar (see the gotcha in `docs/reference/keyboard-input.md`).
