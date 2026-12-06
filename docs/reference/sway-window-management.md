---
title: Sway containers, focus and moving windows by keyboard
hosts: [all]
status: resolved
tags: [sway, keybindings, tiling]
updated: 2026-12-05
---

# Sway window management by keyboard

Keys refer to `home/.config/sway/config.d/40-keybindings.conf`. `mod` is Super.
Keys are Colemak letters; on QWERTY keycaps the left hand reads:

| Colemak | `a` | `w` | `r` | `s` | `f` | `p` | `t` | `d` | `g` | `q` |
| ------- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| keycap  | A   | W   | S   | D   | E   | R   | F   | G   | T   | Q   |

"Direction" is `a`/`w`/`r`/`s` (left/up/down/right, the WASD positions). The
arrow keys, also Extend `n`/`e`/`i`/`u`, create split levels instead. The
letter bindings are `--to-code`, so they stay on the same keys in the QWERTY
layout group. This set is a trial since 2026-12-05.

The layout results below were observed on sway 1.12 in a headless instance by
sending the bound sway commands over IPC. See also
[sway-window-placement.md](sway-window-placement.md) for floating windows.

## The key map

| Key | `mod` | `mod+Shift` | `mod+Alt` | `mod+Alt+Shift` |
| --- | ----- | ----------- | --------- | --------------- |
| `a` / `s` | workspace left / right | take the window along | focus left / right | move left / right |
| `w` / `r` | (free) | (free) | focus up / down | move up / down |
| `f` | level up | level down | float | |
| `q` | | | tiled ⇄ floating layer | |
| `p` | new tab level | remove a level | sticky ("pin") | |
| `t` | tabbed ⇄ stacked | | | |
| `d` | toggle split direction | | | |
| `g` | | | fullscreen | |
| `b` | bar | | border style | |
| `z` | to scratchpad | show scratchpad | | |
| `x` | window mode (close, kill, resize, floating geometry) | | arrange mode | |
| arrows | new split level | | | |
| `Tab` | next window | previous window | next, local | previous, local |

Rules of thumb behind it: `mod` = selection and structure, `mod+Alt` = the
window, `Shift` = move or the inverse.

With Extend held, `r` is Super, `a` Alt, `s` Shift and `t` Ctrl. So
Extend+`r`+`n` is `mod+Left`, and the whole left home row works as the
modifier row for the Extend arrows.

## Terms

- **Tiling** and **floating** are the two layers of a workspace.
- A tiled **container** has one layout: `splith` (side by side), `splitv` (on
  top of each other), `tabbed` or `stacking`. Containers nest, and a single
  window is a container too.

Notation: `T[a b]` tabbed, `S[a b]` stacked, `h[a b]` splith, `v[a b]` splitv.

## Focus and selection

| Keys | Effect |
| ---- | ------ |
| `mod+Alt+<direction>` | Focus in that direction, no wrap |
| `mod+[Shift]+Tab` | Rotate through all windows of the workspace |
| `mod+Alt+[Shift]+Tab` | Rotate in the floating layer, or in the nearest tabbed/stacked ancestor |
| `mod+Alt+q` | Switch between the tiled and the floating layer |
| `mod+f` | Select the parent container, one level per press, up to the workspace |
| `mod+Shift+f` | One level down, to the most recently focused child (`bin/sway-focus-child`) |

With a parent selected, commands act on that whole container, including
everything nested in it. That is how a group of windows is moved as one.

Sway's own `focus child` is not the reverse of `mod+f`: from the workspace it
only follows the tiling layer, so a selection that came out of a floating group
could not get back. Hence the script.
gG
A selected workspace has no highlight of its own. Everything on it looks
selected, so it is hard to tell apart from the topmost container. The bar shows
which level it is.

### Where am I? The path in the bar

`bin/sway-focus-path` (waybar module, centre) shows every level from the
workspace down to the focused window and highlights a selected one:
`3 › S › [T·2] › title`.

| Part | Meaning |
| ---- | ------- |
| number | workspace |
| `H` `V` `T` `S` | splith, splitv, tabbed, stacked |
| `·2` | windows inside the selected container, i.e. what a command acts on |
| window-restore glyph | topmost floating container: floating from this level down |
| pin | that floating level is sticky, groups included |

A selected window is not highlighted. Below a selected level the path follows
the focus history, which is also where `mod+Shift+f` goes. The tooltip lists
the levels with their window counts. Each bar shows its own output.

**Mouse:** clicking the tab of a nested group first activates the group's last
active window. A second click on the same tab selects the whole group, a third
one goes back to the window.

`mod+Alt+Tab` looks for a tabbed/stacked ancestor, not for the direct parent.
In `T[web h[T[t1 t4] v[t2 t3]]]` it rotates `t1 t4` from inside that inner
tabbed pane, but all five windows from `t2` or `t3`.

## Splitting and layouts

The four layout keys form a square: tabs `p` (new level) and `t` (change),
split arrows (new level) and `d` (change).

| Keys | Effect |
| ---- | ------ |
| `mod+Left` / `mod+Right` | Wrap the selection in a new splith; the next window opens beside it |
| `mod+Up` / `mod+Down` | Wrap the selection in a new splitv; the next window opens below it |
| `mod+p` | Wrap the selection in a new tabbed level (`split v, layout tabbed`) |
| `mod+t` | Toggle the level around the selection between tabbed and stacked (from a split: tabbed first) |
| `mod+d` | Toggle split direction of the level around the selection (from tabbed/stacked: split) |
| `mod+Shift+p` | `split none`: remove a redundant level, see below |

Sway only knows the orientation of a split, so both arrows of an axis do the
same: the new window always opens right of or below the selection.

Repeating a split on a window that is alone in a **split** wrapper only
changes that wrapper's layout. In a **tabbed** wrapper, `split h` adds another
level (`T[a T[b]]` becomes `T[a T[h[b]]]`). Repeating `mod+p` did not pile up
levels.

## Floating groups

A group of windows can float as one unit.

### Building one

`layout` commands such as `mod+t` change the level **around** the selection.
If only the workspace is around it, sway adds a new level. Starting in a
window of `T[t1 t2]`: `mod+f`, then `mod+t` gives `T[T[t1 t2]]`, and `mod+t`
once more `S[T[t1 t2]]`.

From a window in that structure:

| `mod+f` | Selected | `mod+Alt+f` floats |
| ------- | -------- | ------------------ |
| 1x | tabbed | the tab group, without an extra title bar |
| 2x | stacked | `S[T[...]]`: the stack's title bar serves as a handle for the group |
| 3x | workspace | **all tiled windows**, wrapped in an extra `splith` that has no visible trace while floating |

### Acting on a floating group

| Keys | Effect, from any window or level inside the group |
| ---- | ------------------------------------------------- |
| `mod+Alt+f` | Tile the **whole group**; its float position and size are remembered for 30 min |
| `mod+Alt+p` | Toggle sticky on the **whole group** |

Both are `bin/sway-wstate`, which always picks the topmost floating container.

- Sway honours sticky only on that topmost level. A flag on a window inside a
  group is stored, but the group does not follow.
- **A sticky group has no indicator.** Only windows can have a border (`Only
  views can have borders`), and the topmost container has no title bar of its
  own. Thick border and pin appear on single floating windows only.
- A single window keeps its sticky flag while tiled, without indicator;
  floating it again restores both. `mod+Alt+p` on it floats it and makes it
  sticky in one step.
- Where a tiled-again group lands depends on the tiled window focused last. On
  a workspace with the default tabbed layout it arrived wrapped in a tabbed
  container.

A thick border works like the pin: it belongs to windows. Giving every member
one would have to be redone whenever a window joins or leaves, so groups have
none; the bar shows their sticky state.

### Opening a tiled window next to a floating group

New windows join the focused floating group. To open a tiled one instead,
press `mod+f` until the **workspace** is selected, then `mod+Return`. Extra
presses do no harm. `mod+Alt+q` does not help while the workspace has no tiled
window (`Failed to find a tiling container in workspace`).

## Removing a redundant parent container

Floating and tiling again leaves levels with a single child, e.g.
`T[S[T[a b]]]`. `split none` (`mod+Shift+p`) removes such a level. Select the
**only child** first:

| Selected | Result of `split none` |
| -------- | ---------------------- |
| a window that has siblings | error `Can only flatten a child container with no siblings` |
| the inner tab group (1x `mod+f`) | `T[a b]`: just the tabs |
| the stack (2x) | `S[T[a b]]`: only the outer wrapper is gone |
| a single window alone in a split (`T[a v[b]]`) | `T[a b]` |

From `T[S[T[a b]]]`, `mod+f` then `mod+Shift+p` leaves just the tabs. Right
after wrapping a single window, `mod+Shift+p` undoes it without `mod+f`.

It is not a general "ungroup": a group with siblings, as in `T[a T[b c]]`,
cannot be dissolved this way.

Sway keeps such levels on purpose and never merges tab groups by itself, so a
group moved into another one stays a sub-group. Floating only the inner group
of `S[T[...]]` leaves the stack empty, and sway removes it.

## Moving windows (`mod+Alt+Shift+<direction>`)

Starting from two tabbed columns, `h[T[a b c] T[d e f]]`:

| Goal | How |
| ---- | --- |
| Reorder tabs | Move left/right inside the tabs |
| Into the neighbour column | Move once more at the inner edge of the column. No new column appears in between |
| New outer column | Move once more at the outer edge of the workspace (both sides) |
| Dissolve that column | Move its only window back towards the neighbour |
| Row across the **whole** width | Move down from a tab. Restructures the workspace; move up brings the window back |
| Row **inside one** column | Focus a window, `mod+f`, `mod+Down`, `mod+Shift+f`, move down |

Pitfall: `mod+Down` on a tab without `mod+f` first splits only the inside of
that tab, so no new tile shows up yet.

Not found: a plain-move way to create a new column **between** two columns.
Popping a column out at the edge, then `mod+f` and move left, nests it inside
the neighbour. Sway's `swap` command is not bound and was not tested here.

## Recipe: a terminal block inside one column

Goal: editor on the left; on the right a tabbed column with the browser in one
tab and a group of terminal panes in another.

Start with `h[T[code] T[web]]`, focus the browser. `mod+Return` opens a
terminal.

| Step | Keys | Right column afterwards |
| ---- | ---- | ----------------------- |
| 1 | `mod+Return` | `T[web t1]` |
| 2 | `mod+Right`, `mod+Return` | `T[web h[t1 t2]]` |
| 3 | `mod+Down` (on t2), `mod+Return` | `T[web h[t1 v[t2 t3]]]` |
| 4 | focus t1, `mod+p` | `T[web h[T[t1] v[t2 t3]]]` |
| 5 | `mod+Return` | `T[web h[T[t1 t4] v[t2 t3]]]` |

## Moving the whole block to another workspace

1. Select it: press `mod+f` until the whole group is selected. From a window in
   an inner tabbed or split pane that is two presses; one more selects the whole
   column.
2. `mod+Shift+<number>`.

The result depends on the target:

| Target workspace | Result |
| ---------------- | ------ |
| Has a window | The block stays intact (added as a tab in the tested tabbed target) and stays selected. Moving it straight back restored the layout |
| Empty | The block's **outer container is dissolved**: its panes become direct columns of the workspace, and only the first one stays selected. Moving back takes only that part |

So keep at least one window on the target workspace to carry a block around.

`mod+Shift+a`/`s` (`sway-ws`, neighbour workspace) was not tested with a
selected container.

`mod+Shift+<number>` (`sway-wstate move`) disables sticky first, because the
move is meant to leave the window on the target workspace, and removes the
sticky border and pin from a single window.

## For scripts

Measured on sway 1.12: **selecting a container or workspace emits no `window`
or `workspace` IPC event**, neither through `focus parent` nor through the
second click on a group's tab. Selecting a window does. Anything that displays
the current selection has to hook the key bindings or poll `get_tree`.
`sway-focus-path` polls every 250 ms over the IPC socket (measured on motoko:
0.17 % of one core for the module; sway's own load barely changed).

`[con_id=N] focus` and `[con_id=N] floating enable` work on containers, not on
workspaces.
