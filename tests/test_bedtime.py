#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.10"
# dependencies = ["pytest"]
# ///
"""Tests for system-scripts/bedtime-shutdown: zones, PAM render, extensions, sleep state.

Runs the lib and the tick as the current (non-root) user against temp files: the
repo config plus overrides that point every state/PAM path into tmp_path, a fake
clock (BSS_TEST_EPOCH, honoured only for non-root runs) and stubbed
sudo/wall/notify-send. The tick runs with --dry-run, so it never suspends or
powers off; it only logs what it would do.

Run: tests/test_bedtime.py  (or: uv run --script tests/test_bedtime.py -k pam)
"""

from __future__ import annotations

import getpass
import os
import shutil
import subprocess
import sys
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path

import pytest

MODULE = Path(__file__).resolve().parent.parent / "system-scripts" / "bedtime-shutdown"
LIB = MODULE / "bedtime-lib.sh"
TICK = MODULE / "bedtime-shutdown.sh"
CONF = MODULE / "bedtime-shutdown.conf"
USER = getpass.getuser()

# Monday; local time, like the scripts.
DAY = datetime(2026, 12, 14)

pytestmark = pytest.mark.skipif(os.geteuid() == 0, reason="test clock overrides are ignored as root")


def epoch(hhmm: str, day_offset: int = 0) -> int:
    """Epoch seconds for HH:MM on the test day (+ day_offset days), local time."""
    h, m = (int(x) for x in hhmm.split(":"))
    return int(DAY.replace(hour=h, minute=m).timestamp()) + day_offset * 86400


@dataclass
class Bedtime:
    """A sandboxed bedtime setup in one temp dir."""

    tmp: Path

    def __post_init__(self) -> None:
        self.stub = self.tmp / "stub"
        self.stub.mkdir()
        for name in ("sudo", "wall", "notify-send"):
            stub = self.stub / name
            stub.write_text("#!/bin/sh\nexit 0\n")
            stub.chmod(0o755)
        (self.tmp / "common-account").write_text("account required pam_time.so\n")
        (self.tmp / "time.conf").write_text("# header\n")
        self.extra = ""

    @property
    def conf(self) -> Path:
        """The repo config with test overrides (and self.extra) appended."""
        t = self.tmp
        path = t / "test.conf"
        path.write_text(
            CONF.read_text()
            + f"""
BSS_USER_NAME={USER}
BSS_LOGFILE=""
BSS_PAM_TIME_CONF={t}/time.conf
BSS_PAM_COMMON_ACCOUNT={t}/common-account
BSS_ALLOWANCE_LEDGER={t}/ledger
BSS_STATUS_FILE={t}/status
BSS_ALLOWANCE_REQUEST_DIR={t}/req
BSS_SLEEP_STATE_FILE={t}/sleep.state
BSS_USAGE_STATE_FILE={t}/usage.state
BSS_SLEEP_GRACE=0
BSS_SLEEP_REGRACE=0
BSS_GRACE_PERIOD_USER=0
BSS_GRACE_PERIOD_SYSTEM=0
BSS_KILL_ROOT_SHELLS=list
{self.extra}
"""
        )
        return path

    def env(self, at: int, marker: str = "boot:0") -> dict[str, str]:
        return {
            "PATH": f"{self.stub}:/usr/bin:/bin",
            "HOME": str(self.tmp),
            "TMPDIR": str(self.tmp),
            "BSS_TEST_EPOCH": str(at),
            "BSS_TEST_MARKER": marker,
        }

    def lib(self, code: str, at: int, marker: str = "boot:0", dry: bool = False) -> str:
        """Source lib + config, run CODE, return stdout."""
        conf = self.conf
        script = f"""set -euo pipefail
DRY_RUN={str(dry).lower()} LOGFILE= SCRIPT_USER=test VERBOSITY=0 CONFIG_FILE={conf}
source {LIB}
source {conf}
{code}
"""
        result = subprocess.run(
            ["bash", "-c", script], env=self.env(at, marker), capture_output=True, text=True, check=False
        )
        assert result.returncode == 0, result.stderr + result.stdout
        return result.stdout

    def level(self, at: int) -> str:
        return self.lib('_allowance_load; _zones_load; _zone_level_now; _level_name "$ZONE_LVL"', at).strip()

    def tick(self, at: int, marker: str = "boot:0") -> str:
        """Run the tick (--dry-run), return its combined output."""
        result = subprocess.run(
            ["bash", str(TICK), "-c", str(self.conf), "--dry-run"],
            env=self.env(at, marker),
            capture_output=True,
            text=True,
            check=False,
        )
        assert result.returncode == 0, result.stderr + result.stdout
        return result.stdout + result.stderr

    def pam_rules(self) -> list[str]:
        lines = (self.tmp / "time.conf").read_text().splitlines()
        return [line for line in lines if line and not line.startswith("#")]

    def ledger(self, **values: str) -> None:
        (self.tmp / "ledger").write_text("".join(f"{k}={v}\n" for k, v in values.items()))


@pytest.fixture
def bt(tmp_path: Path) -> Bedtime:
    if shutil.which("bash") is None:
        pytest.skip("bash not found")
    return Bedtime(tmp_path)


# {{{ - Zones ----------------------------------------------------------------
@pytest.mark.parametrize(
    ("hhmm", "expected"),
    [
        ("10:30", "none"),
        ("12:00", "suspend"),
        ("13:59", "suspend"),
        ("14:00", "none"),
        ("16:45", "suspend"),  # suspend wins over the 17:00 locked zone
        ("18:30", "locked"),
        ("19:30", "nosudo"),
        ("21:30", "nologin"),
        ("22:05", "suspend"),
        ("22:20", "shutdown"),
        ("06:59", "shutdown"),
        ("07:00", "locked"),
        ("08:59", "locked"),
        ("09:00", "none"),  # failsafe
        ("09:59", "none"),
    ],
)
def test_repo_zones_levels(bt: Bedtime, hhmm: str, expected: str) -> None:
    assert bt.level(epoch(hhmm)) == expected


def test_bad_zone_lines_are_skipped(bt: Bedtime) -> None:
    bt.extra = """BSS_ZONES=(
  "25:00 11:00 suspend"
  "10:00 11:00 bogus"
  "10:00 10:00 suspend"
  "10:00 11:00 nosudo foo=1"
  "10:30 11:00 suspend"
)"""
    out = bt.lib('_zones_load; printf "%s\\n" "${ZONE_PROBLEMS[@]}"; echo "count=${#ZONE_LEVEL[@]}"', epoch("10:00"))
    assert "times must be" in out
    assert "level must be" in out
    assert "start equals end" in out
    assert "unknown option 'foo=1'" in out
    assert "count=2" in out
    assert bt.level(epoch("10:15")) == "nosudo"
    assert bt.level(epoch("10:45")) == "suspend"


def test_no_zones_enforces_nothing(bt: Bedtime) -> None:
    bt.extra = "BSS_ZONES=()"
    assert bt.level(epoch("23:00")) == "none"


def test_window_id_stable_within_zone_and_across_midnight(bt: Bedtime) -> None:
    code = '_allowance_load; _zones_load; _zone_level_now; _zone_window_id "$ZONE_IDX"'
    late = bt.lib(code, epoch("22:05")).strip()
    later = bt.lib(code, epoch("22:10")).strip()
    lunch = bt.lib(code, epoch("12:05")).strip()
    after_midnight = bt.lib(code, epoch("00:30", day_offset=1)).strip()
    assert late == later
    assert late != lunch
    assert late.startswith("2026-12-14T2200")
    # the shutdown zone governs after 22:15; its occurrence started the day before
    assert after_midnight.startswith("2026-12-14T2215")


# }}} - Zones ----------------------------------------------------------------


# {{{ - PAM ------------------------------------------------------------------
def test_pam_rules_from_zones(bt: Bedtime) -> None:
    bt.lib("_allowance_load; _zones_load; _reassert_pam >/dev/null", epoch("11:00"))
    assert bt.pam_rules() == [
        f"*; *; {USER}; !Al1200-1400",
        f"*; *; {USER}; !Al1630-1830",
        f"sudo; *; {USER}; !Al1900-0700",
        f"*; *; {USER}; !Al2100-0700",
        f"*; *; {USER}; !Al2200-0700",
        f"*; *; {USER}; !Al2215-0700",
    ]


def test_pam_render_is_idempotent(bt: Bedtime) -> None:
    code = "_allowance_load; _zones_load; _reassert_pam"
    first = bt.lib(code, epoch("11:00"))
    second = bt.lib(code, epoch("11:01"))
    assert "Updated PAM" in first
    assert "Updated PAM" not in second


def test_pam_failsafe_empties_block(bt: Bedtime) -> None:
    bt.lib("_allowance_load; _zones_load; _reassert_pam >/dev/null", epoch("11:00"))
    bt.lib("_allowance_load; _zones_load; _reassert_pam >/dev/null", epoch("09:30"))
    assert bt.pam_rules() == []
    bt.lib("_allowance_load; _zones_load; _reassert_pam >/dev/null", epoch("10:00"))
    assert len(bt.pam_rules()) == 6


def test_pam_midnight_end_and_extra_lines(bt: Bedtime) -> None:
    bt.extra = f"""BSS_ZONES=("22:00 00:00 nosudo" "12:00 13:00 locked")
BSS_PAM_BLOCK=("login; tty3; {USER}; !Wk2300-0600" "bad; line")"""
    out = bt.lib("_allowance_load; _zones_load; _reassert_pam", epoch("11:00"))
    assert "PAM rule skipped" in out
    assert bt.pam_rules() == [f"sudo; *; {USER}; !Al2200-0000", f"login; tty3; {USER}; !Wk2300-0600"]


# }}} - PAM ------------------------------------------------------------------


# {{{ - Extensions -----------------------------------------------------------
def test_bedtime_extension_postpones_tagged_zones(bt: Bedtime) -> None:
    bt.ledger(BEDTIME_LAST_DAY="2026-12-14", BEDTIME_WEEK_ANCHOR="2026-12-14", BEDTIME_WEEK_COUNT="1")
    assert bt.level(epoch("22:30")) == "nologin"  # untagged 21:00 nologin stays
    assert bt.level(epoch("23:35")) == "suspend"
    assert bt.level(epoch("23:50")) == "shutdown"


def test_sudo_extension_postpones_sudo_zone(bt: Bedtime) -> None:
    bt.ledger(SUDO_LAST_DAY="2026-12-14", SUDO_WEEK_ANCHOR="2026-12-14", SUDO_WEEK_COUNT="1")
    assert bt.level(epoch("19:30")) == "locked"
    assert bt.level(epoch("20:05")) == "nosudo"


def test_extension_past_zone_end_disables_zone(bt: Bedtime) -> None:
    bt.extra = 'BSS_ZONES=("22:00 22:15 suspend tag=night")'
    bt.ledger(BEDTIME_LAST_DAY="2026-12-14", BEDTIME_WEEK_ANCHOR="2026-12-14", BEDTIME_WEEK_COUNT="1")
    assert bt.level(epoch("22:05")) == "none"


def test_extension_grant_resets_at_day_reset(bt: Bedtime) -> None:
    bt.ledger(BEDTIME_LAST_DAY="2026-12-14", BEDTIME_WEEK_ANCHOR="2026-12-14", BEDTIME_WEEK_COUNT="1")
    assert bt.level(epoch("04:59", day_offset=1)) == "shutdown"  # still the granted day: 23:45 start
    assert bt.level(epoch("22:05", day_offset=1)) == "suspend"  # next day: no grant


def test_bedtime_request_denied_inside_tagged_zone(bt: Bedtime) -> None:
    (bt.tmp / "req").mkdir()
    (bt.tmp / "req" / "request.bedtime").write_text("x\n")
    out = bt.tick(epoch("22:05"))
    assert "Bedtime extension DENIED: too late" in out


# }}} - Extensions -----------------------------------------------------------


# {{{ - Tamper ---------------------------------------------------------------
@pytest.mark.parametrize(
    ("hhmm", "active"),
    [
        ("16:29", False),
        ("16:30", True),
        ("18:30", True),
        ("08:59", True),
        ("09:30", False),
        ("12:30", True),
        ("10:30", False),
    ],
)
def test_tamper_follows_zones(bt: Bedtime, hhmm: str, active: bool) -> None:
    out = bt.lib("if _tamper_active; then echo on; else echo off; fi", epoch(hhmm)).strip()
    assert out == ("on" if active else "off")


def test_tamper_refuse_names_end(bt: Bedtime) -> None:
    out = bt.lib('_tamper_refuse "unlock" 2>&1', epoch("17:30"))
    assert "until 09:00" in out  # locked through the night up to the failsafe
    out = bt.lib('_tamper_refuse "unlock" 2>&1', epoch("12:30"))
    assert "until 14:00" in out


# }}} - Tamper ---------------------------------------------------------------


# {{{ - Tick -----------------------------------------------------------------
@pytest.mark.parametrize(
    ("hhmm", "action"),
    [
        ("12:30", "systemctl suspend -i"),
        ("22:20", "systemctl poweroff --ignore-inhibitors"),
        ("10:30", None),
        ("09:30", None),
        ("19:30", None),
    ],
)
def test_tick_dispatch(bt: Bedtime, hhmm: str, action: str | None) -> None:
    out = bt.tick(epoch(hhmm))
    if action is None:
        assert "Would execute" not in out
    else:
        assert f"Would execute: {action}" in out


def test_tick_quiet_when_nothing_to_do(bt: Bedtime) -> None:
    bt.lib("_allowance_load; _zones_load; _reassert_pam >/dev/null", epoch("10:29"))  # PAM block already current
    out = bt.tick(epoch("10:30"))
    lines = [line for line in out.splitlines() if "DRY RUN MODE" not in line and "DRY-RUN" not in line]
    assert lines == [], lines


def test_tick_warns_about_obsolete_settings(bt: Bedtime) -> None:
    bt.extra = 'BSS_SHUTDOWN_START="22:15"'
    assert "BSS_SHUTDOWN_START is obsolete" in bt.tick(epoch("10:30"))


# }}} - Tick -----------------------------------------------------------------


# {{{ - Sleep state ----------------------------------------------------------
SLEEP_STATE = (
    '_allowance_load; _zones_load; _zone_level_now; _sleep_state_update "$(_zone_window_id "$ZONE_IDX")"; '
    'echo "reentry=$SLEEP_REENTRY wakes=${#SLEEP_WAKES[@]}"'
)


def test_wakes_counted_per_zone(bt: Bedtime) -> None:
    def run(hhmm: str, marker: str) -> str:
        return bt.lib(SLEEP_STATE, epoch(hhmm), marker).strip()

    assert run("12:00", "b:0") == "reentry=false wakes=0"
    assert run("12:01", "b:0") == "reentry=true wakes=0"  # suspend failed: no wake
    assert run("12:02", "b:1") == "reentry=true wakes=1"
    assert run("12:03", "c:0") == "reentry=true wakes=2"  # reboot counts too
    assert run("16:30", "c:1") == "reentry=false wakes=0"  # next zone starts fresh


# }}} - Sleep state ----------------------------------------------------------


# {{{ - bedtime-status -------------------------------------------------------
STATUS_CMD = Path(__file__).resolve().parent.parent / "bin" / "bedtime-status"


def run_status(bt: Bedtime, *args: str) -> subprocess.CompletedProcess[str]:
    env = {"PATH": "/usr/bin:/bin", "BSS_STATUS_FILE": str(bt.tmp / "status")}
    return subprocess.run(["bash", str(STATUS_CMD), *args], env=env, capture_output=True, text=True, check=False)


def test_status_lists_all_zones(bt: Bedtime) -> None:
    bt.lib("_allowance_load; _zones_load; _write_status", epoch("10:30"))
    result = run_status(bt, "-a")
    assert result.returncode == 0, result.stderr
    assert "Zones today:" in result.stdout
    for zone in ("12:00-14:00  suspend", "19:00-07:00  nosudo [sudo]", "22:15-07:00  shutdown [night]"):
        assert zone in result.stdout


def test_status_rejects_old_format(bt: Bedtime) -> None:
    (bt.tmp / "status").write_text("SUDO_ENABLE=true\nBEDTIME_BASE_SLEEP=2200\n")
    result = run_status(bt)
    assert result.returncode == 1
    assert "older bedtime-shutdown" in result.stderr


# }}} - bedtime-status -------------------------------------------------------


if __name__ == "__main__":
    sys.exit(pytest.main([__file__, *sys.argv[1:]]))
