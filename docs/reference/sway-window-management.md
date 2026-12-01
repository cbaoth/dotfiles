---
title: Sway containers, focus and moving windows by keyboard
hosts: [all]
status: resolved
tags: [sway, keybindings, tiling]
updated: 2026-11-29
---

# Sway window management by keyboard

Keys refer to `home/.config/sway/config.d/40-keybindings.conf`. `mod` is Super,
"direction" is `q`/`w`/`f`/`p` (left/right/up/down) or the arrow keys. The
layout results below were observed on sway 1.12 in a headless instance by
sending the bound sway commands over IPC. See also
[sway-window-placement.md](sway-window-placement.md) for floating windows.

## Terms

- **Tiling** and **floating** are the two layers of a workspace.
- A tiled **container** has one layout: `splith` (side by side), `splitv` (on
  top of each other), `tabbed` or `stacking`. Containers nest, and a single
  window is a container too.

Notation: `T[a b]` tabbed, `h[a b]` splith, `v[a b]` splitv.

## Focus and selection

| Keys | Effect |
| ---- | ------ |
| `mod+Alt+<direction>` | Focus in that direction, no wrap |
| `mod+[Shift]+Tab` | Rotate through all windows of the workspace |
| `mod+Alt+[Shift]+Tab` | Rotate in the floating layer, or in the nearest tabbed/stacked ancestor |
| `mod+p` | Switch between the tiled and the floating layer |
| `mod+a` | Select the parent container, one level per press, up to the workspace |
| `mod+Shift+a` | Go back down along the focus history |

With a parent selected, commands act on that whole container, including
everything nested in it. That is how a group of windows is moved as one.

`mod+Alt+Tab` looks for a tabbed/stacked ancestor, not for the direct parent.
In `T[web h[T[t1 t4] v[t2 t3]]]` it rotates `t1 t4` from inside that inner
tabbed pane, but all five windows from `t2` or `t3`.

## Splitting and layouts

| Keys | Effect |
| ---- | ------ |
| `mod+h` / `mod+v` | Change the layout to splith / splitv |
| `mod+Shift+h` / `mod+Shift+v` | Wrap the selection in a new splith / splitv; the next window opens inside |
| `mod+t` | Tabbed |
| `mod+Shift+s` | Stacking |
| `mod+s` | Toggle split direction |

## Moving windows (`mod+Alt+Shift+<direction>`)

Starting from two tabbed columns, `h[T[a b c] T[d e f]]`:

| Goal | How |
| ---- | --- |
| Reorder tabs | Move left/right inside the tabs |
| Into the neighbour column | Move once more at the inner edge of the column. No new column appears in between |
| New outer column | Move once more at the outer edge of the workspace (both sides) |
| Dissolve that column | Move its only window back towards the neighbour |
| Row across the **whole** width | Move down from a tab. Restructures the workspace; move up brings the window back |
| Row **inside one** column | Focus a window, `mod+a`, `mod+Shift+v`, `mod+Shift+a`, move down |

Pitfall: `mod+Shift+v` on a tab without `mod+a` first splits only the inside of
that tab, so no new tile shows up yet.

Not found: a plain-move way to create a new column **between** two columns.
Popping a column out at the edge, then `mod+a` and move left, nests it inside
the neighbour. Sway's `swap` command is not bound and was not tested here.

## Recipe: a terminal block inside one column

Goal: editor on the left; on the right a tabbed column with the browser in one
tab and a group of terminal panes in another.

Start with `h[T[code] T[web]]`, focus the browser. `mod+Return` opens a
terminal.

| Step | Keys | Right column afterwards |
| ---- | ---- | ----------------------- |
| 1 | `mod+Return` | `T[web t1]` |
| 2 | `mod+Shift+h`, `mod+Return` | `T[web h[t1 t2]]` |
| 3 | `mod+Shift+v` (on t2), `mod+Return` | `T[web h[t1 v[t2 t3]]]` |
| 4 | focus t1, `mod+Shift+v`, `mod+t` | `T[web h[T[t1] v[t2 t3]]]` |
| 5 | `mod+Return` | `T[web h[T[t1 t4] v[t2 t3]]]` |

## Moving the whole block to another workspace

1. Select it: press `mod+a` until the whole group is selected. From a window in
   an inner tabbed or split pane that is two presses; one more selects the whole
   column.
2. `mod+Shift+<number>`.

The result depends on the target:

| Target workspace | Result |
| ---------------- | ------ |
| Has a window | The block stays intact (added as a tab in the tested tabbed target) and stays selected. Moving it straight back restored the layout |
| Empty | The block's **outer container is dissolved**: its panes become direct columns of the workspace, and only the first one stays selected. Moving back takes only that part |

So keep at least one window on the target workspace to carry a block around.

`mod+Shift+<direction left/right>` (`sway-ws`, neighbour workspace) was not
tested with a selected container.
