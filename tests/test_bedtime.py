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
from types import ModuleType

import pytest

MODULE = Path(__file__).resolve().parent.parent / "system-scripts" / "bedtime-shutdown"
LIB = MODULE / "bedtime-lib.sh"
TICK = MODULE / "bedtime-shutdown.sh"
CONF = MODULE / "bedtime-shutdown.conf"
USER = getpass.getuser()

# Monday; local time, like the scripts.
DAY = datetime(2026, 12, 14)

pytestmark = pytest.mark.skipif(os.geteuid() == 0, reason="test clock overrides are ignored as root")

# Zones and limit levels the tests run against, pinned so that tuning the repo
# config does not break them (test_repo_config_is_valid checks the real one).
PINNED = """BSS_ZONES=(
  "12:00 13:00 lockscreen"
  "17:00 18:00 lockscreen"
  "17:00 09:00 locked"
  "19:00 07:00 nosudo   tag=sudo"
  "21:00 07:00 nologin"
  "22:00 07:00 suspend  tag=night"
  "22:15 07:00 shutdown tag=night"
)
BSS_SESSION_LEVEL="suspend"
BSS_DAILY_LEVEL="suspend"
"""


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
        self.pinned = True  # False: the repo's own zones and limit levels

    @property
    def conf(self) -> Path:
        """The repo config with test overrides, PINNED (unless off) and self.extra appended."""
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
BSS_LOCKSCREEN_STATE_FILE={t}/lockscreen.state
BSS_SCREEN_GATE_PAM={t}/swaylock.pam
BSS_LOCK_GRACE=0
BSS_USAGE_STATE_FILE={t}/usage.state
BSS_SLEEP_GRACE=0
BSS_SLEEP_REGRACE=0
BSS_GRACE_PERIOD_USER=0
BSS_GRACE_PERIOD_SYSTEM=0
BSS_KILL_ROOT_SHELLS=list
BSS_SESSION_MAX=120
BSS_SESSION_BREAK=30
BSS_DAILY_MAX=360
{PINNED if self.pinned else ""}
{self.extra}
"""
        )
        return path

    def env(self, at: int, marker: str = "boot:0", **extra: str) -> dict[str, str]:
        """Test environment; EXTRA overrides it (e.g. BSS_TEST_LOCKED="1")."""
        return {
            "PATH": f"{self.stub}:/usr/bin:/bin",
            "HOME": str(self.tmp),
            "TMPDIR": str(self.tmp),
            "BSS_TEST_EPOCH": str(at),
            "BSS_TEST_MARKER": marker,
            "BSS_TEST_LOCKED": "0",
            # one sway session (id 1) on screen; no real loginctl
            "BSS_TEST_SESSIONS": "1:wayland:user:no",
            "BSS_TEST_ACTIVE_SESSION": "1",
            "BSS_TEST_LOCK_WAIT": "0",
            **extra,
        }

    def lib(self, code: str, at: int, marker: str = "boot:0", dry: bool = False, **extra: str) -> str:
        """Source lib + config, run CODE, return stdout."""
        conf = self.conf
        script = f"""set -euo pipefail
DRY_RUN={str(dry).lower()} LOGFILE= SCRIPT_USER=test VERBOSITY=0 CONFIG_FILE={conf}
source {LIB}
source {conf}
{code}
"""
        result = subprocess.run(
            ["bash", "-c", script], env=self.env(at, marker, **extra), capture_output=True, text=True, check=False
        )
        assert result.returncode == 0, result.stderr + result.stdout
        return result.stdout

    def level(self, at: int) -> str:
        return self.lib('_allowance_load; _zones_load; _zone_level_now; _level_name "$ZONE_LVL"', at).strip()

    def tick(self, at: int, marker: str = "boot:0", **extra: str) -> str:
        """Run the tick (--dry-run), return its combined output."""
        result = subprocess.run(
            ["bash", str(TICK), "-c", str(self.conf), "--dry-run"],
            env=self.env(at, marker, **extra),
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
        ("12:00", "lockscreen"),
        ("12:59", "lockscreen"),
        ("13:00", "none"),
        ("16:59", "none"),
        ("17:30", "lockscreen"),  # lockscreen wins over the 17:00 locked zone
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


def test_repo_config_is_valid(bt: Bedtime) -> None:
    """The real zones and limit levels load without a skipped line or problem."""
    bt.pinned = False
    code = '_allowance_load; _zones_load; printf "%s\\n" "${ZONE_PROBLEMS[@]}"; echo "count=${#ZONE_LEVEL[@]}"'
    out = bt.lib(code, epoch("10:30"))
    *problems, count = out.splitlines()
    assert count != "count=0"
    assert [line for line in problems if line] == []


def test_lockscreen_break_level(bt: Bedtime) -> None:
    bt.extra = 'BSS_SESSION_LEVEL="lockscreen"'
    set_usage(bt, epoch("14:30"), session_min=119, day_min=0)
    bt.lib(USAGE_TICK, epoch("14:31"), "a:0")
    assert bt.level(epoch("14:40")) == "lockscreen"
    out = bt.tick(epoch("14:40"), "a:0", BSS_TEST_LOCKED="1")
    assert "is locked" in out
    assert "Would execute" not in out  # locked break: the machine stays on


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
        f"*; *; {USER}; !Al1200-1300",  # lockscreen includes nologin
        f"*; *; {USER}; !Al1700-1800",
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
        ("16:59", False),
        ("17:00", True),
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
    assert "until 13:00" in out


# }}} - Tamper ---------------------------------------------------------------


# {{{ - Tick -----------------------------------------------------------------
@pytest.mark.parametrize(
    ("hhmm", "action"),
    [
        ("12:30", "systemctl suspend -i"),  # lockscreen: the stubbed lock never engages -> fallback
        ("22:05", "systemctl suspend -i"),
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


# {{{ - Usage limits ---------------------------------------------------------
USAGE_TICK = "_allowance_load; _usage_tick >/dev/null; _zones_load"


def usage_state(bt: Bedtime) -> list[str]:
    """DAY DAY_USED SESSION_USED LAST MARKER BREAK_START BREAK_UNTIL DAILY_HIT LOCK_SINCE"""
    return (bt.tmp / "usage.state").read_text().split()


def set_usage(bt: Bedtime, at: int, session_min: int, day_min: int, marker: str = "a:0", brk: int = 0) -> None:
    """Write a usage state as if the last tick ran at AT."""
    until = at + 30 * 60 if brk else 0
    (bt.tmp / "usage.state").write_text(
        f"{DAY:%Y-%m-%d} {day_min * 60} {session_min * 60} {at} {marker} {brk and at} {until} 0\n"
    )


def test_usage_counts_awake_time(bt: Bedtime) -> None:
    bt.lib(USAGE_TICK, epoch("14:30"), "a:0")  # first tick only starts the clock
    assert usage_state(bt)[1:3] == ["0", "0"]
    bt.lib(USAGE_TICK, epoch("14:31"), "a:0")
    bt.lib(USAGE_TICK, epoch("15:31"), "a:0")  # timer stopped for an hour: still counts
    assert usage_state(bt)[1:3] == ["3660", "3660"]


def test_usage_sleep_is_a_pause(bt: Bedtime) -> None:
    set_usage(bt, epoch("14:30"), session_min=60, day_min=60)
    bt.lib(USAGE_TICK, epoch("14:50"), "a:1")  # suspended 20 min: not counted, session kept
    assert usage_state(bt)[1:3] == ["3600", "3600"]
    bt.lib(USAGE_TICK, epoch("15:30"), "b:0")  # off for 40 min >= break: new session
    assert usage_state(bt)[1:3] == ["3600", "0"]


@pytest.mark.parametrize(
    ("old", "new", "slept"),
    [
        ("a:5:100", "a:5:100", False),
        ("a:5:100", "a:5:101", False),  # clock read jitter
        ("a:5:100", "a:6:100", False),  # late COUNT bump after resume: no second wake
        ("a:5:100", "a:5:3000", True),  # SLEPT already up, COUNT not yet (the resume race)
        ("a:5:100", "b:0:0", True),  # reboot
        ("a:5", "a:6", True),  # no SLEPT (old state / no python3): COUNT decides
        ("a:5", "a:5:100", False),  # upgrade from the 2-field marker
    ],
)
def test_marker_slept(bt: Bedtime, old: str, new: str, slept: bool) -> None:
    out = bt.lib(f'if _marker_slept "{old}" "{new}"; then echo y; else echo n; fi', epoch("14:30")).strip()
    assert out == ("y" if slept else "n")


def test_usage_resume_race_is_a_pause(bt: Bedtime) -> None:
    # motoko 2026-12-15: the tick right on resume still saw the old COUNT.
    set_usage(bt, epoch("19:47"), session_min=76, day_min=76, marker="a:5:100")
    bt.lib(USAGE_TICK, epoch("15:47", 1), "a:5:72100")
    assert usage_state(bt)[1:3] == ["0", "0"]  # new day, new session, sleep not counted
    bt.lib(USAGE_TICK, epoch("15:48", 1), "a:6:72100")  # COUNT catches up: one awake minute
    assert usage_state(bt)[1:3] == ["60", "60"]


LOCKED = "BSS_TEST_LOCKED=1; "


def test_usage_locked_screen_is_a_pause(bt: Bedtime) -> None:
    set_usage(bt, epoch("14:30"), session_min=60, day_min=60)
    bt.lib(LOCKED + USAGE_TICK, epoch("14:31"), "a:0")  # first locked tick still counts
    assert usage_state(bt)[1:3] == ["3660", "3660"]
    assert usage_state(bt)[8] == str(epoch("14:31"))
    bt.lib(LOCKED + USAGE_TICK, epoch("14:50"), "a:0")  # locked at both ends: not counted
    assert usage_state(bt)[1:3] == ["3660", "3660"]
    bt.lib(USAGE_TICK, epoch("14:51"), "a:0")  # unlocked: counts again, away period over
    assert usage_state(bt)[1:3] == ["3720", "3720"]
    assert usage_state(bt)[8] == "0"


def test_usage_locked_for_break_starts_new_session(bt: Bedtime) -> None:
    set_usage(bt, epoch("14:30"), session_min=100, day_min=100)
    for hhmm in ("14:31", "15:00"):
        bt.lib(LOCKED + USAGE_TICK, epoch(hhmm), "a:0")
    assert usage_state(bt)[2] == str(101 * 60)  # 29 min away: session kept
    bt.lib(LOCKED + USAGE_TICK, epoch("15:01"), "a:0")
    assert usage_state(bt)[1:3] == [str(101 * 60), "0"]


def test_usage_sleep_and_lock_add_up(bt: Bedtime) -> None:
    set_usage(bt, epoch("14:30"), session_min=100, day_min=100)
    bt.lib(LOCKED + USAGE_TICK, epoch("14:50"), "a:1")  # slept 20 min, woke into the lock
    assert usage_state(bt)[2] == str(100 * 60)
    bt.lib(LOCKED + USAGE_TICK, epoch("15:00"), "a:1")  # 30 min away since 14:30
    assert usage_state(bt)[2] == "0"


SSH_ONLY = {"BSS_TEST_ACTIVE_SESSION": "", "BSS_TEST_SESSIONS": "5:tty:user:yes 7:unspecified:manager:no"}


@pytest.mark.parametrize(
    ("seat", "sessions", "unattended"),
    [
        ("", "7:unspecified:manager:no", True),  # cold boot, only the lingering user manager
        ("", "5:tty:user:yes 9:tty:background:no", True),  # ssh + cron
        ("1", "1:wayland:user:no", False),
        ("3", "3:tty:user:no", False),  # TTY login, no desktop
        ("1", "7:unspecified:manager:no", False),  # another user at the seat
        ("", "1:wayland:user:no", False),  # local session, not on the seat list
        ("", "5:wayland:user:yes", False),  # remote desktop
        ("", "5:tty:user:?", False),  # unknown: in doubt attended
        ("fail", "7:unspecified:manager:no", False),  # logind not answering
    ],
)
def test_desk_unattended(bt: Bedtime, seat: str, sessions: str, unattended: bool) -> None:
    out = bt.lib(
        "if _desk_unattended; then echo y; else echo n; fi",
        epoch("14:30"),
        BSS_TEST_SEAT_SESSIONS=seat,
        BSS_TEST_SESSIONS=sessions,
    )
    assert out.strip() == ("y" if unattended else "n")


@pytest.mark.parametrize(
    ("seat", "rc", "unattended"),
    [("", 0, True), ("17", 0, False), ("", 1, False)],  # as on motoko after a remote cold boot / login / no logind
)
def test_desk_unattended_reads_logind(bt: Bedtime, seat: str, rc: int, unattended: bool) -> None:
    stub = bt.stub / "loginctl"
    stub.write_text(f"""#!/bin/sh
case "$1 $2" in
  "show-seat seat0") echo "{seat}"; exit {rc} ;;
  "list-sessions --no-legend") echo "12 1000 {USER} - 1 user - no -"; echo "13 1000 {USER} - 2 manager - no -" ;;
  "show-session 12") printf 'Name={USER}\\nRemote=yes\\nType=tty\\nClass=user\\n' ;;
  "show-session 13") printf 'Name={USER}\\nRemote=no\\nType=unspecified\\nClass=manager\\n' ;;
esac
""")
    stub.chmod(0o755)
    code = "if _desk_unattended; then echo y; else echo n; fi"
    out = bt.lib(code, epoch("14:30"), BSS_TEST_SESSIONS="")  # empty: the real query
    assert out.strip() == ("y" if unattended else "n")


def test_usage_ssh_only_is_a_pause(bt: Bedtime) -> None:
    set_usage(bt, epoch("14:30"), session_min=100, day_min=100)
    bt.lib(USAGE_TICK, epoch("14:45"), "b:0", **SSH_ONLY)  # cold boot, 15 min off
    assert usage_state(bt)[1:3] == ["6000", "6000"]
    assert usage_state(bt)[8] == str(epoch("14:30"))
    bt.lib(USAGE_TICK, epoch("15:00"), "b:0", **SSH_ONLY)  # off + unattended add up to the break
    assert usage_state(bt)[1:3] == ["6000", "0"]
    bt.lib(USAGE_TICK, epoch("15:01"), "b:0")  # local login: counts again
    assert usage_state(bt)[1:3] == ["6060", "60"]


def test_usage_day_rolls_at_day_reset(bt: Bedtime) -> None:
    set_usage(bt, epoch("04:58", 1), session_min=10, day_min=300)
    bt.lib(USAGE_TICK, epoch("05:01", 1), "a:0")
    state = usage_state(bt)
    assert state[0] == "2026-12-15"
    assert state[1] == "180"  # the gap counts for the new day


def test_session_limit_forces_break(bt: Bedtime) -> None:
    set_usage(bt, epoch("14:30"), session_min=119, day_min=119)
    code = USAGE_TICK + '; _zone_level_now; echo "$(_level_name "$ZONE_LVL") $(_zone_window_id "$ZONE_IDX")"'
    out = bt.lib(code, epoch("14:31"), "a:0").splitlines()[-1]
    assert out == f"suspend {DAY:%Y-%m-%d}T1431-break"
    assert "systemctl suspend -i" in bt.tick(epoch("14:45"), "a:0")
    bt.lib(USAGE_TICK, epoch("14:50"), "b:0")  # reboot inside the break: break stays
    assert bt.level(epoch("14:50")) == "suspend"
    bt.lib(USAGE_TICK, epoch("15:01"), "b:0")
    assert usage_state(bt)[2] == "0"
    assert bt.level(epoch("15:01")) == "none"


def test_session_break_renders_pam_rule(bt: Bedtime) -> None:
    set_usage(bt, epoch("14:30"), session_min=119, day_min=0)
    bt.lib(USAGE_TICK + "; _reassert_pam >/dev/null", epoch("14:31"), "a:0")
    assert f"*; *; {USER}; !Al1431-1501" in bt.pam_rules()


def test_daily_limit_blocks_until_day_reset(bt: Bedtime) -> None:
    set_usage(bt, epoch("14:30"), session_min=0, day_min=359)
    bt.lib(USAGE_TICK + "; _reassert_pam >/dev/null", epoch("14:31"), "a:0")
    assert f"*; *; {USER}; !Al1431-0500" in bt.pam_rules()
    assert bt.level(epoch("15:00")) == "suspend"
    bt.lib(USAGE_TICK, epoch("05:00", 1), "b:0")  # next day: counter and zone reset
    assert usage_state(bt)[1] == "0"
    assert bt.level(epoch("14:30", 1)) == "none"


def test_nosudo_before_limit_is_stable(bt: Bedtime) -> None:
    set_usage(bt, epoch("14:30"), session_min=104, day_min=0)
    bt.lib(USAGE_TICK + "; _reassert_pam >/dev/null", epoch("14:31"), "a:0")  # 15 min left
    rule = f"sudo; *; {USER}; !Al1431-1516"  # limit at 14:46: from 15 min before, through the break
    assert rule in bt.pam_rules()
    bt.lib(USAGE_TICK + "; _reassert_pam >/dev/null", epoch("14:32"), "a:0")
    assert rule in bt.pam_rules()
    assert bt.level(epoch("14:32")) == "nosudo"


@pytest.mark.parametrize(
    ("hhmm", "session_min", "at", "expected"),
    [
        ("11:50", 0, "12:00", "10 lockscreen zone 12:00-13:00"),
        ("11:57", 0, "12:00", "3 lockscreen zone 12:00-13:00"),
        ("14:30", 110, "14:40", "10 suspend session limit, then a 30 min break"),
        ("16:55", 110, "17:00", "5 lockscreen zone 17:00-18:00"),  # the earlier one wins
    ],
)
def test_next_rise(bt: Bedtime, hhmm: str, session_min: int, at: str, expected: str) -> None:
    set_usage(bt, epoch(hhmm), session_min=session_min, day_min=0)
    out = bt.lib("_allowance_load; _zones_load; _usage_next_rise", epoch(hhmm), "a:0").strip()
    assert out == f"{epoch(at)} {expected}"


def test_status_publishes_next_and_action(bt: Bedtime) -> None:
    bt.lib("_allowance_load; _zones_load; _write_status", epoch("11:20"))
    status = (bt.tmp / "status").read_text()
    assert f"NEXT_AT={epoch('12:00')}\nNEXT_LEVEL=lockscreen\nNEXT_REASON=zone 12:00-13:00\n" in status
    assert "ACTION=\nACTION_AT=\n" in status
    bt.lib(
        "_allowance_load; _zones_load; STATUS_ACTION=lockscreen "
        'STATUS_ACTION_AT=123 STATUS_ACTION_REASON="zone 12:00-13:00"; _write_status',
        epoch("12:00"),
    )
    status = (bt.tmp / "status").read_text()
    assert "NEXT_AT=\n" in status  # already inside a lockscreen zone
    assert "ACTION=lockscreen\nACTION_AT=123\nACTION_REASON=zone 12:00-13:00\n" in status


def test_tick_warns_before_suspend(bt: Bedtime) -> None:
    assert "Warning: lockscreen in 10 min (zone 12:00-13:00)" in bt.tick(epoch("11:50"))
    assert "Warning:" not in bt.tick(epoch("11:51"))
    assert "Warning: suspend in 1 min (zone 22:00-07:00)" in bt.tick(epoch("21:59"))
    assert "Warning:" not in bt.tick(epoch("22:05"))  # already suspending: no countdown


def test_usage_config_problems_are_reported(bt: Bedtime) -> None:
    bt.extra = 'BSS_SESSION_LEVEL="bogus"\nBSS_WARN_BEFORE="10 x"'
    out = bt.lib('_allowance_load; _zones_load; printf "%s\\n" "${ZONE_PROBLEMS[@]}"', epoch("14:30"))
    assert "BSS_SESSION_LEVEL ['bogus']" in out
    assert "BSS_WARN_BEFORE: 'x' ignored" in out


def test_usage_off_when_limits_zero(bt: Bedtime) -> None:
    bt.extra = "BSS_SESSION_MAX=0\nBSS_DAILY_MAX=0"
    bt.lib(USAGE_TICK, epoch("14:30"), "a:0")
    assert not (bt.tmp / "usage.state").exists()


# }}} - Usage limits ---------------------------------------------------------


# {{{ - Lockscreen zones -----------------------------------------------------
LOCK_WINDOW = f"{DAY:%Y-%m-%d}T1200-static"  # _zone_window_id of the 12:00 zone
GATE_LINE = "auth requisite pam_exec.so quiet /opt/bin/bedtime-screen-gate\n"


def test_lockscreen_first_tick_locks_then_falls_back_if_it_does_not_engage(bt: Bedtime) -> None:
    out = bt.tick(epoch("12:00"))
    assert "would: loginctl lock-session 1" in out
    assert "did not lock within" in out
    assert "Would execute: systemctl suspend -i" in out


def test_lockscreen_already_locked_ends_other_sessions(bt: Bedtime) -> None:
    sessions = "1:wayland:user:no 3:tty:user:no 5:tty:user:yes 7:unspecified:manager:no 9:tty:background:no"
    out = bt.tick(epoch("12:20"), BSS_TEST_LOCKED="1", BSS_TEST_SESSIONS=sessions)
    assert "session 1 is locked" in out
    assert "would: loginctl terminate-session 3" in out
    assert "would: loginctl terminate-session 5" in out
    for kept in ("1", "7", "9"):
        assert f"terminate-session {kept}\n" not in out
    assert "lock-session" not in out
    assert "Would execute" not in out  # machine stays on
    assert "Screen gate is not in" in out  # gate missing: warned once per window


def test_lockscreen_keeps_ssh_tunnels(bt: Bedtime) -> None:
    sessions = "1:wayland:user:no 3:tty:user:no 5:tty:user:yes 6:tty:user:yes"
    # 3 is local: never a tunnel, whatever the check says
    out = bt.tick(epoch("12:20"), BSS_TEST_LOCKED="1", BSS_TEST_SESSIONS=sessions, BSS_TEST_TUNNELS="3 6")
    assert "would: loginctl terminate-session 3" in out
    assert "would: loginctl terminate-session 5" in out
    assert "terminate-session 6" not in out


@pytest.mark.parametrize(
    ("commands", "tunnel"),
    [
        (["sleep"], True),  # "sleep" stands in for sshd-session
        (["sleep", "sleep"], True),  # privileged + user process
        (["sleep", "tail"], False),  # something else runs in the session
        (["tail"], False),
        ([], False),  # empty scope
    ],
)
def test_session_is_tunnel(bt: Bedtime, commands: list[str], tunnel: bool) -> None:
    args = {"sleep": ["sleep", "60"], "tail": ["tail", "-f", "/dev/null"]}
    procs = [subprocess.Popen(args[c]) for c in commands]
    try:
        scope = bt.tmp / "cg" / "user.slice" / "session-5.scope"
        scope.mkdir(parents=True)
        (scope / "cgroup.procs").write_text("".join(f"{p.pid}\n" for p in procs))
        for name, answer in (("loginctl", "session-5.scope"), ("systemctl", "/user.slice/session-5.scope")):
            (bt.stub / name).write_text(f"#!/bin/sh\necho {answer}\n")
            (bt.stub / name).chmod(0o755)
        exe = str(Path(shutil.which("sleep") or "").resolve())
        out = bt.lib(
            "if _session_is_tunnel 5; then echo y; else echo n; fi",
            epoch("12:20"),
            BSS_TEST_CGROUP_ROOT=str(bt.tmp / "cg"),
            BSS_TEST_SSHD_EXE=exe,
        )
        assert out.strip() == ("y" if tunnel else "n")
    finally:
        for p in procs:
            p.kill()
            p.wait()


def test_lockscreen_gate_present_no_warning(bt: Bedtime) -> None:
    (bt.tmp / "swaylock.pam").write_text(GATE_LINE + "auth sufficient pam_unix.so\n")
    out = bt.tick(epoch("12:20"), BSS_TEST_LOCKED="1")
    assert "Screen gate is not in" not in out


@pytest.mark.parametrize("state", ["established", "requested"])
def test_lockscreen_unlocked_after_first_lock_falls_back(bt: Bedtime, state: str) -> None:
    (bt.tmp / "lockscreen.state").write_text(f"{LOCK_WINDOW} {state}\n")
    out = bt.tick(epoch("12:20"))
    assert f"session not locked (state: {state})" in out
    assert "lock-session" not in out  # no second first lock
    assert "Would execute: systemctl suspend -i" in out


def test_lockscreen_state_of_another_window_is_ignored(bt: Bedtime) -> None:
    (bt.tmp / "lockscreen.state").write_text("2026-12-13T1200-static established\n")
    assert "would: loginctl lock-session 1" in bt.tick(epoch("12:20"))


def test_lockscreen_fallback_shutdown(bt: Bedtime) -> None:
    bt.extra = 'BSS_LOCKSCREEN_FALLBACK="shutdown"'
    (bt.tmp / "lockscreen.state").write_text(f"{LOCK_WINDOW} established\n")
    out = bt.tick(epoch("12:20"))
    assert "Would execute: systemctl poweroff --ignore-inhibitors" in out
    assert "systemctl suspend" not in out


def test_lockscreen_invalid_fallback_means_suspend(bt: Bedtime) -> None:
    bt.extra = 'BSS_LOCKSCREEN_FALLBACK="off"'
    (bt.tmp / "lockscreen.state").write_text(f"{LOCK_WINDOW} established\n")
    out = bt.tick(epoch("12:20"))
    assert "Invalid BSS_LOCKSCREEN_FALLBACK" in out
    assert "Would execute: systemctl suspend -i" in out


NIGHT_LOCK = """BSS_ZONES=(
  "12:00 13:00 lockscreen"
  "22:00 07:00 lockscreen tag=night fallback=shutdown"
)"""


def test_lockscreen_zone_fallback_option(bt: Bedtime) -> None:
    bt.extra = NIGHT_LOCK
    (bt.tmp / "lockscreen.state").write_text(f"{DAY:%Y-%m-%d}T2200-static established\n")
    out = bt.tick(epoch("23:00"))
    assert "Would execute: systemctl poweroff --ignore-inhibitors" in out  # night: fallback=shutdown
    assert "systemctl suspend" not in out
    (bt.tmp / "lockscreen.state").write_text(f"{LOCK_WINDOW} established\n")
    assert "Would execute: systemctl suspend -i" in bt.tick(epoch("12:20"))  # day: the global suspend


def test_lockscreen_zone_fallback_in_status(bt: Bedtime) -> None:
    bt.extra = NIGHT_LOCK
    bt.lib("_allowance_load; _zones_load; _write_status", epoch("23:00"))
    assert "NOW_LEVEL=lockscreen\nNOW_UNTIL=07:00\n" in (bt.tmp / "status").read_text()
    assert "LOCKSCREEN_FALLBACK=shutdown\n" in (bt.tmp / "status").read_text()
    bt.lib("_allowance_load; _zones_load; _write_status", epoch("12:30"))
    assert "LOCKSCREEN_FALLBACK=suspend\n" in (bt.tmp / "status").read_text()
    # Per zone, as its own key (ZONE_<n> itself is read positionally).
    text = (bt.tmp / "status").read_text()
    assert "_FALLBACK=shutdown\n" in text
    assert "_FALLBACK=suspend\n" in text
    result = run_status(bt, "-a")  # -a: bedtime-status uses the real clock
    assert result.returncode == 0, result.stderr
    assert "22:00-07:00  lockscreen [night] (fallback: shutdown)" in result.stdout
    assert "12:00-13:00  lockscreen (fallback: suspend)" in result.stdout


def test_lockscreen_unattended_stays_up(bt: Bedtime) -> None:
    bt.extra = NIGHT_LOCK  # night: fallback=shutdown
    out = bt.tick(epoch("23:00"), **SSH_ONLY)
    assert "nobody is logged in at this machine" in out
    assert "would: loginctl terminate-session 5" in out  # ssh ends, as behind the lock screen
    assert "terminate-session 7" not in out
    assert "lock-session" not in out
    assert "Would execute" not in out


def test_lockscreen_login_after_unattended_falls_back(bt: Bedtime) -> None:
    (bt.tmp / "lockscreen.state").write_text(f"{LOCK_WINDOW} established\n")
    assert "Would execute" not in bt.tick(epoch("12:20"), **SSH_ONLY)
    assert "Would execute: systemctl suspend -i" in bt.tick(epoch("12:21"))  # local, unlocked


def test_unattended_does_not_lift_suspend_and_shutdown_zones(bt: Bedtime) -> None:
    assert "Would execute: systemctl suspend -i" in bt.tick(epoch("22:05"), **SSH_ONLY)
    assert "Would execute: systemctl poweroff" in bt.tick(epoch("22:20"), **SSH_ONLY)


def test_lockscreen_zone_fallback_bad_options(bt: Bedtime) -> None:
    bt.extra = """BSS_ZONES=(
  "12:00 13:00 lockscreen fallback=off"
  "22:00 07:00 suspend fallback=shutdown"
)"""
    out = bt.lib('_zones_load; printf "%s\\n" "${ZONE_PROBLEMS[@]}"; _zone_fallback 0', epoch("10:00"))
    assert "'fallback=off' ignored (suspend or shutdown)" in out
    assert "'fallback=shutdown' ignored (only for level lockscreen)" in out
    assert out.splitlines()[-1] == "suspend"  # the bad option falls back to the global setting


def test_night_lockscreen_with_bedtime_extension(bt: Bedtime) -> None:
    bt.extra = NIGHT_LOCK
    bt.ledger(BEDTIME_LAST_DAY="2026-12-14", BEDTIME_WEEK_ANCHOR="2026-12-14", BEDTIME_WEEK_COUNT="1")
    assert bt.level(epoch("22:30")) == "none"  # start postponed by BSS_EXTEND_DELTA (1:30)
    assert bt.level(epoch("23:30")) == "lockscreen"


@pytest.mark.parametrize(
    ("active", "sessions"),
    [
        ("", "1:wayland:user:no"),  # nothing on screen (e.g. a getty)
        ("2", "1:wayland:user:no 2:tty:user:no"),  # a TTY login in front
    ],
)
def test_lockscreen_nothing_lockable_falls_back(bt: Bedtime, active: str, sessions: str) -> None:
    out = bt.tick(epoch("12:00"), BSS_TEST_ACTIVE_SESSION=active, BSS_TEST_SESSIONS=sessions)
    assert "nothing to lock" in out
    assert "lock-session" not in out
    assert "Would execute: systemctl suspend -i" in out


@pytest.mark.parametrize(
    ("active", "sessions", "expected"),
    [
        ("1", "1:wayland:user:no", "1"),
        ("2", "1:wayland:user:no 2:tty:user:no", "no"),  # lock screen runs, but a TTY is in front
        ("", "1:wayland:user:no", "no"),
        ("4", "1:wayland:user:no", "no"),  # someone else's session in front
    ],
)
def test_locked_session_must_be_on_screen(bt: Bedtime, active: str, sessions: str, expected: str) -> None:
    out = bt.lib(
        "_locked_session || echo no",
        epoch("12:00"),
        BSS_TEST_LOCKED="1",
        BSS_TEST_ACTIVE_SESSION=active,
        BSS_TEST_SESSIONS=sessions,
    )
    assert out.strip() == expected


def test_status_now_level_until_and_gate(bt: Bedtime) -> None:
    bt.lib("_allowance_load; _zones_load; _write_status", epoch("12:30"))
    status = (bt.tmp / "status").read_text()
    assert "NOW_LEVEL=lockscreen\nNOW_UNTIL=13:00\nSCREEN_GATE=off\nLOCKSCREEN_FALLBACK=suspend\n" in status
    (bt.tmp / "swaylock.pam").write_text(GATE_LINE)
    bt.lib("_allowance_load; _zones_load; _write_status", epoch("09:30"))
    status = (bt.tmp / "status").read_text()
    assert "NOW_LEVEL=none\nNOW_UNTIL=\nSCREEN_GATE=on\n" in status  # failsafe: nothing enforced


def test_status_until_spans_adjacent_zones(bt: Bedtime) -> None:
    bt.extra = 'BSS_ZONES=("12:00 13:00 lockscreen" "13:00 13:30 suspend" "13:30 14:00 nologin")'
    bt.lib("_allowance_load; _zones_load; _write_status", epoch("12:10"))
    assert "NOW_UNTIL=13:30\n" in (bt.tmp / "status").read_text()


# }}} - Lockscreen zones -----------------------------------------------------


# {{{ - Screen gate + lock notice --------------------------------------------
GATE = MODULE / "bedtime-screen-gate"
NOTICE = Path(__file__).resolve().parent.parent / "bin" / "bedtime-lock-notice"


def gate(path: Path, now: int) -> int:
    return subprocess.run(
        ["bash", str(GATE), str(path), str(now)], env={"PATH": "/usr/bin:/bin"}, check=False
    ).returncode


@pytest.mark.parametrize(
    ("content", "age", "rc"),
    [
        ("NOW_LEVEL=lockscreen", 30, 1),
        ("NOW_LEVEL=suspend", 30, 1),
        ("NOW_LEVEL=shutdown", 30, 1),
        ("NOW_LEVEL=nologin", 30, 0),
        ("NOW_LEVEL=none", 30, 0),
        ("NOW_LEVEL=lockscreen", 181, 0),  # stale: the tick is not running -> fail open
        ("", 30, 0),  # older status without NOW_LEVEL
    ],
)
def test_screen_gate(tmp_path: Path, content: str, age: int, rc: int) -> None:
    status = tmp_path / "status"
    status.write_text(f"UPDATED={NOW - age}\n{content}\n")
    assert gate(status, NOW) == rc


def test_screen_gate_missing_status_allows(tmp_path: Path) -> None:
    assert gate(tmp_path / "missing", NOW) == 0


def test_screen_gate_reads_real_status(bt: Bedtime) -> None:
    bt.lib("_allowance_load; _zones_load; _write_status", epoch("12:30"))
    assert gate(bt.tmp / "status", epoch("12:30")) == 1
    bt.lib("_allowance_load; _zones_load; _write_status", epoch("13:00"))
    assert gate(bt.tmp / "status", epoch("13:00")) == 0


def notice(status: Path, now: int) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["bash", str(NOTICE), "--text", "--status", str(status), "--now", str(now)],
        env={"PATH": "/usr/bin:/bin"},
        capture_output=True,
        text=True,
        check=False,
    )


@pytest.mark.parametrize(
    ("hhmm", "gate_on", "expected"),
    [
        ("12:30", True, "Blocked until 13:00\nUnlocking is disabled during the block. Services keep running.\n"),
        ("12:30", False, "Blocked until 13:00\nUnlocking during the block ends in suspend. Services keep running.\n"),
        (
            "11:30",
            True,
            "Block at 12:00 (lockscreen)\nZone 12:00-13:00. Unlocking is disabled during the block. Services keep running.\n",
        ),
        ("21:30", True, "Block at 22:00 (suspend)\nZone 22:00-07:00. The PC goes to sleep during the block.\n"),
        ("22:05", True, "Blocked until 07:00\nThe PC goes to sleep during the block.\n"),
        ("10:30", True, None),  # next block more than an hour away
    ],
)
def test_lock_notice_text(bt: Bedtime, hhmm: str, gate_on: bool, expected: str | None) -> None:
    if gate_on:
        (bt.tmp / "swaylock.pam").write_text(GATE_LINE)
    bt.lib("_allowance_load; _zones_load; _write_status", epoch(hhmm))
    result = notice(bt.tmp / "status", epoch(hhmm))
    if expected is None:
        assert result.returncode == 1
        assert result.stdout == ""
    else:
        assert result.returncode == 0
        assert result.stdout == expected


def test_lock_notice_silent_on_stale_or_missing_status(bt: Bedtime) -> None:
    bt.lib("_allowance_load; _zones_load; _write_status", epoch("12:30"))
    assert notice(bt.tmp / "status", epoch("12:35")).returncode == 1  # 5 min old
    assert notice(bt.tmp / "missing", epoch("12:30")).returncode == 1


@pytest.mark.skipif(shutil.which("magick") is None, reason="ImageMagick 7 (magick) not installed")
@pytest.mark.parametrize("size", ["1920x1080", "3840x1600", "3840x2160"])
@pytest.mark.parametrize("with_status", [True, False])
def test_lock_notice_renders_any_size(bt: Bedtime, size: str, with_status: bool) -> None:
    """An image is made with and without a status (block notice, status, hotkeys)."""
    if with_status:
        bt.lib("_allowance_load; _zones_load; _write_status", epoch("12:30"))
    status = bt.tmp / ("status" if with_status else "missing")
    runtime = bt.tmp / "runtime"
    runtime.mkdir(exist_ok=True)
    env = {"PATH": f"{NOTICE.parent}:/usr/bin:/bin", "XDG_RUNTIME_DIR": str(runtime)}
    result = subprocess.run(
        ["bash", str(NOTICE), "--status", str(status), "--now", str(epoch("12:30")), "--size", size],
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )
    assert result.returncode == 0, result.stderr
    image = Path(result.stdout.strip())
    assert image == runtime / "bedtime" / "lock-screen.png"
    dims = subprocess.run(
        ["magick", "identify", "-format", "%wx%h", str(image)], capture_output=True, text=True, check=True
    ).stdout
    assert dims == size


# }}} - Screen gate + lock notice --------------------------------------------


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
    for zone in ("12:00-13:00  lockscreen", "19:00-07:00  nosudo [sudo]", "22:15-07:00  shutdown [night]"):
        assert zone in result.stdout


def test_status_shows_usage(bt: Bedtime) -> None:
    set_usage(bt, epoch("14:30"), session_min=60, day_min=90)
    bt.lib("_allowance_load; _zones_load; _write_status", epoch("14:30"))
    out = run_status(bt).stdout
    assert "session: 1h00 used, 1h00 left (limit 2h00, then a 30m break)" in out
    assert "day:     1h30 used, 4h30 left (limit 6h00)" in out


@pytest.mark.parametrize(
    ("extra", "reason"),
    [(SSH_ONLY, "nobody logged in at the machine"), ({"BSS_TEST_LOCKED": "1"}, "screen locked")],
)
def test_status_shows_away(bt: Bedtime, extra: dict[str, str], reason: str) -> None:
    bt.lib("_allowance_load; _usage_tick; _zones_load; _write_status", epoch("14:30"), **extra)
    assert f"away:  since 14:30 ({reason}), not counted as use" in run_status(bt).stdout
    bt.lib("_allowance_load; _usage_tick; _zones_load; _write_status", epoch("14:31"))
    assert "away:" not in run_status(bt).stdout


def test_status_shows_forced_break(bt: Bedtime) -> None:
    set_usage(bt, epoch("14:30"), session_min=119, day_min=0)
    bt.lib(USAGE_TICK + "; _write_status", epoch("14:31"), "a:0")
    out = run_status(bt, "-a").stdout
    assert "session: forced break until 15:01" in out
    assert "14:31-15:01  suspend (break)" in out


def test_status_warns_without_screen_gate(bt: Bedtime) -> None:
    bt.lib("_allowance_load; _zones_load; _write_status", epoch("10:30"))
    assert "screen gate not set up" in run_status(bt).stdout
    (bt.tmp / "swaylock.pam").write_text(GATE_LINE)
    bt.lib("_allowance_load; _zones_load; _write_status", epoch("10:30"))
    assert "screen gate not set up" not in run_status(bt).stdout


def test_status_rejects_old_format(bt: Bedtime) -> None:
    (bt.tmp / "status").write_text("SUDO_ENABLE=true\nBEDTIME_BASE_SLEEP=2200\n")
    result = run_status(bt)
    assert result.returncode == 1
    assert "older bedtime-shutdown" in result.stderr


# }}} - bedtime-status -------------------------------------------------------


# {{{ - bedtime-overlay ------------------------------------------------------
def load_overlay() -> ModuleType:
    import importlib.machinery
    import importlib.util

    path = Path(__file__).resolve().parent.parent / "bin" / "bedtime-overlay"
    loader = importlib.machinery.SourceFileLoader("bedtime_overlay", str(path))
    spec = importlib.util.spec_from_loader("bedtime_overlay", loader)
    assert spec is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules["bedtime_overlay"] = module  # dataclasses look it up
    loader.exec_module(module)
    return module


OVERLAY = load_overlay()
NOW = 1_800_000_000


def ov_status(**values: object) -> dict[str, str]:
    base = {"UPDATED": str(NOW - 30)}
    base.update({k: str(v) for k, v in values.items()})
    return base


@pytest.mark.parametrize(
    ("status", "expected"),
    [
        (ov_status(NEXT_AT=NOW + 601, NEXT_LEVEL="suspend"), None),  # too early
        (
            ov_status(NEXT_AT=NOW + 552, NEXT_LEVEL="suspend", NEXT_REASON="session limit"),
            ("Suspend in 9:12", "session limit", False),
        ),
        (ov_status(NEXT_AT=NOW + 60, NEXT_LEVEL="shutdown"), ("Shutdown in 1:00", "Save your work.", True)),
        (
            ov_status(ACTION="suspend", ACTION_AT=NOW + 150, ACTION_REASON="zone 12:00-13:30"),
            ("Suspend in 2:30", "Save your work.  (zone 12:00-13:30)", True),
        ),  # grace: urgent at once
        (ov_status(ACTION="suspend", ACTION_AT=NOW - 3), ("Suspend now", "Save your work.", True)),
        (ov_status(ACTION="suspend", ACTION_AT=NOW - 60), None),  # resumed, old grace
        ({"UPDATED": str(NOW - 400), "NEXT_AT": str(NOW + 60), "NEXT_LEVEL": "suspend"}, None),  # stale
        ({}, None),
    ],
)
def test_overlay_banner(status: dict[str, str], expected: tuple[str, str, bool] | None) -> None:
    cd = OVERLAY.countdown(status, NOW)
    assert (None if cd is None else OVERLAY.banner(cd, NOW)) == expected


def test_overlay_reads_status_file(bt: Bedtime) -> None:
    bt.lib("_allowance_load; _zones_load; _write_status", epoch("11:55"))
    cd = OVERLAY.countdown(OVERLAY.read_status(bt.tmp / "status"), epoch("11:55"))
    assert cd is not None
    assert OVERLAY.banner(cd, epoch("11:55")) == ("Lockscreen in 5:00", "zone 12:00-13:00", False)


# }}} - bedtime-overlay ------------------------------------------------------


if __name__ == "__main__":
    sys.exit(pytest.main([__file__, *sys.argv[1:]]))
