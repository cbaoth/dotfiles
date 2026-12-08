#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["pytest"]
# ///
"""Tests for home/.claude/hooks/mount-guard: Bash command -> ask or no opinion.

Runs the hook as Claude Code does (hook JSON on stdin), with HOME pointed at
an empty temp dir so the built-in guarded roots apply (/srv /mnt /media
/run/media), not this host's ~/.claude/mount-guard.conf.

Run: tests/test_mount_guard.py  (or: uv run --script tests/test_mount_guard.py -k comment)
"""

from __future__ import annotations

import json
import shutil
import subprocess
import sys
from pathlib import Path

import pytest

HOOK = Path(__file__).resolve().parent.parent / "home" / ".claude" / "hooks" / "mount-guard"

pytestmark = pytest.mark.skipif(shutil.which("jq") is None, reason="the hook needs jq")


def reason(command: str, home: Path) -> str | None:
    """The hook's ask reason, or None when it has no opinion."""
    payload = {"tool_name": "Bash", "cwd": str(home), "tool_input": {"command": command}}
    result = subprocess.run(
        [str(HOOK)],
        input=json.dumps(payload),
        capture_output=True,
        text=True,
        check=True,
        env={"HOME": str(home), "PATH": "/usr/bin:/bin", "IS_PROOT": "false"},
    )
    if not result.stdout.strip():
        return None
    return json.loads(result.stdout)["hookSpecificOutput"]["permissionDecisionReason"]


SWAY_HEREDOC = """cat > bin/x <<'EOF'
#!/usr/bin/env bash
# Order: tiled windows in tree order (left to right / top to bottom, tabs in tab
usage() { echo "${0##*/}"; }
EOF"""

APOSTROPHE_HEREDOC = """cat > f <<EOF
it's a heredoc, and the quote above must not leak into the next line
# walk the tree from / down
EOF"""


@pytest.mark.parametrize(
    "command",
    [
        pytest.param(SWAY_HEREDOC, id="heredoc-comment-tree-slash"),
        pytest.param(APOSTROPHE_HEREDOC, id="apostrophe-does-not-leak"),
        pytest.param("ls  # then: find / -name x", id="trailing-comment"),
        pytest.param("# du -sh /srv/saito", id="comment-line-guarded-root"),
        pytest.param("git diff;# tree /", id="comment-after-semicolon"),
        pytest.param('echo "${0##*/}" $#', id="hash-inside-words"),
    ],
)
def test_comments_are_ignored(command: str, tmp_path: Path) -> None:
    assert reason(command, tmp_path) is None


@pytest.mark.parametrize(
    ("command", "expected"),
    [
        pytest.param("find / -name x", "find on '/'", id="baseline-crawl"),
        pytest.param("find / -name x  # comment", "find on '/'", id="code-before-comment"),
        pytest.param("grep -r '#include' /srv/x", "under /srv", id="single-quoted-hash"),
        pytest.param('grep -r "#include" /srv/x', "under /srv", id="double-quoted-hash"),
        pytest.param('grep -r "a\\"#b" /srv/x', "under /srv", id="escaped-quote-in-string"),
        pytest.param("echo a\\#b /srv/x", "under /srv", id="escaped-hash"),
        pytest.param("echo a#b /srv/x", "under /srv", id="hash-mid-word"),
        pytest.param("# note\ndu -sh /mnt/c", "under /mnt", id="code-after-comment-line"),
    ],
)
def test_code_is_still_checked(command: str, expected: str, tmp_path: Path) -> None:
    got = reason(command, tmp_path)
    assert got is not None and expected in got, got


if __name__ == "__main__":
    sys.exit(pytest.main([__file__, *sys.argv[1:]]))
