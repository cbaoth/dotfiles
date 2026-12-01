#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["pytest"]
# ///
"""Tests for bin/sway-focus-path: sway tree -> waybar line.

Run: tests/test_sway_focus_path.py  (or: uv run --script tests/test_sway_focus_path.py -k sticky)
"""

from __future__ import annotations

import importlib.machinery
import importlib.util
import re
import sys
from pathlib import Path
from typing import Any

import pytest

BIN = Path(__file__).resolve().parent.parent / "bin" / "sway-focus-path"
_loader = importlib.machinery.SourceFileLoader("sway_focus_path", str(BIN))
_spec = importlib.util.spec_from_loader("sway_focus_path", _loader)
assert _spec is not None
sfp = importlib.util.module_from_spec(_spec)
sys.modules["sway_focus_path"] = sfp
_loader.exec_module(sfp)

Node = dict[str, Any]


def node(
    ident: int, kind: str = "con", layout: str = "none", name: str = "", nodes: list[Node] | None = None, **extra: Any
) -> Node:
    """Build a tree node; `focus` lists the children in the given order."""
    kids = nodes or []
    floating = extra.pop("floating_nodes", [])
    result = {"id": ident, "type": kind, "layout": layout, "name": name, "nodes": kids, "floating_nodes": floating}
    result["focus"] = [child["id"] for child in [*kids, *floating]]
    result.update(extra)
    return result


def win(ident: int, name: str, kind: str = "con", **extra: Any) -> Node:
    return node(ident, kind, name=name, **extra)


def tree(*workspaces: Node, current: str = "3:Devel", output: str = "DP-1") -> Node:
    return node(1, "root", nodes=[node(2, "output", name=output, nodes=list(workspaces), current_workspace=current)])


def workspace(nodes: list[Node] | None = None, **extra: Any) -> Node:
    return node(3, "workspace", "splith", "3:Devel", nodes, num=3, **extra)


def plain(text: str) -> str:
    """Strip the pango markup, marking the highlighted level with [ ]."""
    text = re.sub(r"<span background[^>]*> (.*?) </span>", r"[\1]", text)
    return re.sub(r"<[^>]+>", "", text)


def shown(root: Node, output: str | None = None) -> tuple[str, str]:
    result = sfp.render(*sfp.visible_chain(root, output))
    return plain(result["text"]), result["class"]


def stack_with_tabs(**focused: int) -> list[Node]:
    """S[T[one two]] with `focused=<id>` marking the selected node."""
    one, two = win(6, "one"), win(7, "two")
    tabs = node(5, layout="tabbed", nodes=[one, two])
    stack = node(4, layout="stacked", nodes=[tabs])
    for item in (stack, tabs, one, two):
        item["focused"] = item["id"] == focused.get("focused")
    return [stack]


@pytest.mark.parametrize(
    ("selected", "text", "css_class"),
    [
        (6, "3 › S › T › one", "window"),
        (5, "3 › S › [T·2] › one", "container"),
        (4, "3 › [S·2] › T › one", "container"),
    ],
)
def test_selection_levels(selected: int, text: str, css_class: str) -> None:
    assert shown(tree(workspace(stack_with_tabs(focused=selected)))) == (text, css_class)


def test_workspace_selected() -> None:
    assert shown(tree(workspace(stack_with_tabs(), focused=True))) == ("[3] › S › T › one", "workspace")


def test_focus_order_picks_the_branch_below_the_selection() -> None:
    tabs = node(4, layout="tabbed", nodes=[win(5, "one"), win(6, "two")], focused=True)
    tabs["focus"] = [6, 5]
    assert shown(tree(workspace([tabs])))[0] == "3 › [T·2] › two"


def test_window_without_containers() -> None:
    assert shown(tree(workspace([win(4, "solo", focused=True)]))) == ("3 › solo", "window")


@pytest.mark.parametrize("root", [tree(workspace(focused=True)), tree(workspace()), node(1, "root")])
def test_nothing_to_show(root: Node) -> None:
    assert shown(root) == ("", "empty")


@pytest.mark.parametrize(
    ("sticky", "marks"),
    [(False, sfp.FLOAT_GLYPH), (True, f"{sfp.FLOAT_GLYPH} {sfp.STICKY_GLYPH}")],
)
def test_floating_group_marks_its_topmost_level(sticky: bool, marks: str) -> None:
    child = win(6, "one", focused=True)
    group = node(4, "floating_con", "stacked", nodes=[node(5, layout="tabbed", nodes=[child])], sticky=sticky)
    assert shown(tree(workspace(floating_nodes=[group])))[0] == f"3 › {marks} S › T › one"


def test_sticky_flag_without_effect_is_not_shown() -> None:
    tiled = win(4, "tiled", sticky=True, focused=True)
    assert shown(tree(workspace([tiled])))[0] == "3 › tiled"
    member = win(5, "member", sticky=True, focused=True)
    group = node(4, "floating_con", "tabbed", nodes=[member])
    assert sfp.STICKY_GLYPH not in shown(tree(workspace(floating_nodes=[group])))[0]


def test_other_output_shows_its_path_without_highlight() -> None:
    left = node(2, "output", name="DP-1", current_workspace="3:Devel", nodes=[workspace(stack_with_tabs(focused=5))])
    away = node(9, "workspace", "splith", "7:Misc", [win(10, "elsewhere")], num=7)
    right = node(8, "output", name="DP-2", current_workspace="7:Misc", nodes=[away])
    root = node(1, "root", nodes=[left, right])
    assert shown(root, "DP-2") == ("7 › elsewhere", "unfocused")
    assert shown(root, "DP-1") == ("3 › S › [T·2] › one", "container")
    # without an output name: whichever output has the focus
    assert shown(root)[0] == "3 › S › [T·2] › one"


def test_hidden_workspace_of_an_output_is_not_shown() -> None:
    hidden = node(9, "workspace", "splith", "7:Misc", [win(10, "hidden")], num=7)
    root = tree(hidden, workspace([win(4, "visible")]))
    assert shown(root, "DP-1") == ("3 › visible", "unfocused")


def test_titles_are_escaped_and_shortened() -> None:
    result = sfp.render(*sfp.visible_chain(tree(workspace([win(4, "<b> & co", focused=True)])), None))
    assert "&lt;b&gt; &amp; co" in result["text"]
    assert "&lt;b&gt; &amp; co" in result["tooltip"]
    long = shown(tree(workspace([win(4, "x" * 200, focused=True)])))[0]
    assert long == "3 › " + "x" * (sfp.TITLE_MAX - 1) + "…"


if __name__ == "__main__":
    sys.exit(pytest.main([__file__, "-q", *sys.argv[1:]]))
