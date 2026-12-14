#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["pytest"]
# ///
"""Tests for bin/murlivo-import: Murlivo drop folder -> quicknote inbox.

Run: tests/test_murlivo_import.py  (or: uv run --script tests/test_murlivo_import.py -k recent)
"""

from __future__ import annotations

import os
import subprocess
import sys
import time
from pathlib import Path

import pytest

BIN = Path(__file__).resolve().parent.parent / "bin" / "murlivo-import"

NOTE = """\
---
id: "{id}"
created: "{created}"
duration: "0:19"
language: "de"
source: "watch"
audio: "{stem}.ogg"
---

# {title}…

[Audio](<{stem}.ogg>)

{text}
"""


class Env:
    def __init__(self, tmp: Path) -> None:
        self.src = tmp / "Murlivo"
        self.inbox = tmp / "inbox"
        self.state = tmp / "state"
        self.src.mkdir()

    def note(self, day: str, stem: str, text: str, *, id: str, created: str, age: int = 120) -> Path:
        d = self.src / day
        d.mkdir(exist_ok=True)
        p = d / f"{stem}.md"
        p.write_text(NOTE.format(id=id, created=created, stem=stem, title=stem.split(" ", 1)[-1], text=text))
        t = time.time() - age
        os.utime(p, (t, t))
        return p

    def run(self, *args: str, audio_base: str | None = "host:~/Murlivo") -> subprocess.CompletedProcess[str]:
        env = {k: v for k, v in os.environ.items() if not k.startswith(("MURLIVO_", "QN_"))}
        env["XDG_STATE_HOME"] = str(self.state)
        if audio_base is not None:
            env["MURLIVO_AUDIO_BASE"] = audio_base
        return subprocess.run(
            [str(BIN), "-s", str(self.src), "-d", str(self.inbox), *args],
            capture_output=True,
            text=True,
            env=env,
            check=False,
        )

    def inbox_text(self) -> str:
        return "".join(p.read_text() for p in sorted(self.inbox.glob("*.md")))


@pytest.fixture
def env(tmp_path: Path) -> Env:
    return Env(tmp_path)


def test_import_format_and_idempotence(env: Env) -> None:
    env.note(
        "2026-12-13", "195903 Erster Test", "Erster Test.\nZweite Zeile.", id="a1", created="2026-12-13T19:59:03+01:00"
    )
    assert env.run().returncode == 0
    out = (env.inbox / "2026-12-13-mobile.md").read_text()
    assert out == (
        "\n## 2026-12-13T19:59:03+01:00\n\n"
        "Erster Test.\nZweite Zeile.\n\n"
        "source: murlivo/watch · de · 0:19 · audio: `host:~/Murlivo/2026-12-13/195903 Erster Test.ogg`\n"
    )
    assert env.run().returncode == 0
    assert (env.inbox / "2026-12-13-mobile.md").read_text() == out


def test_audio_reference_without_base(env: Env) -> None:
    env.note("2026-12-13", "120000 Ohne Basis", "Text.", id="a9", created="2026-12-13T12:00:00+01:00")
    assert env.run(audio_base=None).returncode == 0
    assert "audio: `2026-12-13/120000 Ohne Basis.ogg`" in env.inbox_text()


def test_night_note_goes_to_previous_logical_day(env: Env) -> None:
    env.note("2026-12-14", "030000 Nacht", "Nachts.", id="a2", created="2026-12-14T03:00:00+01:00")
    assert env.run().returncode == 0
    assert (env.inbox / "2026-12-13-mobile.md").exists()


def test_empty_transcript_is_kept(env: Env) -> None:
    env.note("2026-12-13", "120000 Leer", "", id="a3", created="2026-12-13T12:00:00+01:00")
    assert env.run().returncode == 0
    assert "(no transcript)" in env.inbox_text()


def test_note_text_is_never_executed(env: Env, tmp_path: Path) -> None:
    marker = tmp_path / "pwned"
    env.note(
        "2026-12-13", "120000 Inj", f"$(touch {marker}) `touch {marker}`", id="a4", created="2026-12-13T12:00:00+01:00"
    )
    assert env.run().returncode == 0
    assert not marker.exists()
    assert f"$(touch {marker})" in env.inbox_text()


def test_recent_file_waits_for_next_run(env: Env) -> None:
    env.note("2026-12-13", "120000 Neu", "Noch im Upload.", id="a5", created="2026-12-13T12:00:00+01:00", age=0)
    assert env.run().returncode == 0
    assert not env.inbox.exists() or env.inbox_text() == ""


def test_mark_imported_skips_existing(env: Env) -> None:
    env.note("2026-12-13", "120000 Alt", "Testaufnahme.", id="a6", created="2026-12-13T12:00:00+01:00")
    assert env.run("--mark-imported").returncode == 0
    env.note("2026-12-13", "130000 Neu", "Echte Notiz.", id="a7", created="2026-12-13T13:00:00+01:00")
    assert env.run().returncode == 0
    text = env.inbox_text()
    assert "Echte Notiz." in text and "Testaufnahme." not in text


def test_file_without_frontmatter_is_imported_whole(env: Env) -> None:
    p = env.src / "plain.md"
    p.write_text("kein Kopf\n")
    t = time.time() - 120
    os.utime(p, (t, t))
    assert env.run().returncode == 0
    assert "kein Kopf\n\nsource: murlivo/unknown" in env.inbox_text()


def test_dry_run_changes_nothing(env: Env) -> None:
    env.note("2026-12-13", "120000 Dry", "Nur schauen.", id="a8", created="2026-12-13T12:00:00+01:00")
    r = env.run("--dry-run")
    assert r.returncode == 0 and "Nur schauen." in r.stdout
    assert not env.inbox.exists()
    assert not (env.state / "murlivo-import" / "imported").exists()


if __name__ == "__main__":
    sys.exit(pytest.main([__file__, *sys.argv[1:]]))
