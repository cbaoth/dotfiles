---
title: Keyboard layouts (Colemak, QWERTY, AltGr, dead keys, Compose)
hosts: [all]
status: resolved
tags: [keyboard, xkb, colemak, qwerty, altgr, deadkeys, compose, extend]
updated: 2026-12-10
---

# Keyboard layouts

Two XKB layout groups, defined in
[`home/.config/xkb/symbols/custom`](../../home/.config/xkb/symbols/custom).
`Scroll_Lock` or `$mod+Insert` toggles between them (`bin/kbd-layout-toggle`);
locking the screen resets to Colemak.

| Group | Variant | Use |
| ----- | ------- | --- |
| 1 (default) | `custom(basic)`: `us(colemak)` plus a few overrides | everything |
| 2 | `custom(qwerty)`: `us(basic)` | games |

Both groups share:

- **CapsLock** is the [Extend layer](#extend-layers) (keyd). On a keyboard
  keyd does not grab it does nothing.
- **ISO key** (between left Shift and Z) is **Hyper** (Mod3), for sway
  bindings.

## Colemak (default)

![Colemak base layer](../images/keyboard/colemak.svg)

Big label = plain, top = Shift, bottom right = the everyday AltGr characters.

## Colemak AltGr layer

![Colemak AltGr layer](../images/keyboard/colemak-altgr.svg)

Hold **AltGr** (right Alt). Big label = AltGr, top = AltGr+Shift, top left =
the key's Colemak letter. Red keys are **dead keys**.

Not in the diagram:

- `AltGr+Delete` = Insert (our override, for keyboards without an Insert key).
- AltGr+Shift on most dead keys (and on `/`, `\`) types `~`. That is filler
  from `us(colemak)` and is left out; `AltGr+Shift+T` is a second dead key
  (˝, double acute).

## Dead keys

Press the dead key (AltGr + key), release, then type the letter. They exist in
the Colemak group only.

| AltGr + | Accent | Example |
| ------- | ------ | ------- |
| `R` | grave | è à ù |
| `T` | acute | é ć ń |
| `Shift+T` | double acute | ő ű |
| `D` | diaeresis | ë ï ÿ |
| `X` | circumflex | ê â ô |
| `` ` `` | tilde | ã ñ õ |
| `H` | caron | č š ž |
| `B` | breve | ă ğ |
| `K` | ring above | å ů |
| `M` | macron | ā ē ō |
| `,` | cedilla | ç ş |
| `.` | dot above | ż ė |
| `G` | ogonek | ą ę |

## Compose

**Ext+`/`** (`Multi_key`), release, then type the sequence. Works in both
groups, but not in XWayland apps or (on linux) the VS Code editor, see
[known limits](../setup/extend-layer.md#known-limits).

| Sequence | Result | | Sequence | Result |
| -------- | ------ | --- | -------- | ------ |
| `- >` `< -` | → ← | | `" a` `" o` `" u` | ä ö ü |
| `= >` `= <` | ⇒ ⇐ | | `s s` | ß |
| `. .` | … | | `' e` `` ` e `` `^ e` | é è ê |
| `- - .` `- - -` | – — | | `' a` `` ` a `` | á à |
| `. -` | · | | `, c` `~ n` | ç ñ |
| `/ =` `< =` `> =` | ≠ ≤ ≥ | | `< <` `> >` | « » |
| `x x` `: -` `+ -` | × ÷ ± | | `, "` `< "` `> "` | „ “ ” |
| `o o` `^ 2` `^ 3` | ° ² ³ | | `, '` `< '` `> '` | ‚ ‘ ’ |
| `1 2` `m u` | ½ µ | | `o c` `o r` `t m` | © ® ™ |
| `C =` `s o` | € § | | | |

This is a selection; the full table is
`/usr/share/X11/locale/en_US.UTF-8/Compose`. The Windows setup (AutoHotkey)
implements the same selection.

## QWERTY (games)

![QWERTY layer](../images/keyboard/qwerty.svg)

Plain US QWERTY. No AltGr layer and no dead keys: right Alt is a normal Alt,
which is what games expect.

## Extend layers

Built by keyd on physical key positions, so they are the same in both groups.
The small labels are the **Colemak** letters. Design, setup and known limits:
[extend-layer.md](../setup/extend-layer.md).

### Extend1 (CapsLock held)

![Extend1 layer](../images/keyboard/extend1.svg)

### Extend2 (CapsLock + AltGr held)

![Extend2 layer](../images/keyboard/extend2.svg)

## Updating the diagrams

After changing the layout, run:

```shell
kbd-diagrams
```

It rebuilds all five SVGs in
[`docs/images/keyboard/`](../images/keyboard/) from the compiled XKB keymap
(`home/.config/xkb/symbols/custom`) and the keyd config
(`setup/files/keyd/extend.conf`), using
[keymap-drawer](https://github.com/caksoylar/keymap-drawer) (needs `uv`).
Never edit the SVGs by hand.

- The text and tables in the docs are **not** generated: check this note and
  [extend-layer.md](../setup/extend-layer.md).
- A new keyd action that the script has no label for is drawn verbatim and
  reported; add it to `KEYD_ACTIONS` in `bin/kbd-diagrams`.
- `physical-layout.json` (ISO board) and the visual style match the Windows
  docs in the AutoHotkey repo (`Docs/extend/`), which are rendered separately.
