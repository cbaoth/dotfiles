If you find yourself doom-scrolling or debugging at 02:00 (2 AM), this script is your new best friend (or worst enemy). It forces a system shutdown at a set time every night to make sure you actually get some sleep, and can add softer zones during the day (sleep, no sudo, no login).

# How it works

1.  **The Warning:** When a `shutdown` zone starts (see *Zones* below), the script triggers and sends a "critical" notification to your desktop.

2.  **The Countdown:** It gives you a 180-second grace period (customizable via `BSS_GRACE_PERIOD_USER`, default: 3 min) to save your work and close your tabs.

3.  **The End:** Once the timer hits zero, it executes a hard `systemctl poweroff --ignore-inhibitors`. No "just 5 more minutes …" allowed.

    - *The `--ignore-inhibitors` ensures that inhibitors (e.g. "stay awake" tools like Caffeine) are ignored.*

    - *This bares the risk of data loss, but if you haven’t saved your work in time, that’s on you.*

4.  **The Nuclear Option:** If for some reason the poweroff command gets stuck, the script will, after another grace period (customizable via `BSS_GRACE_PERIOD_SYSTEM`, default: 3 min), enforce an immediate "wait for nothing" poweroff by executing `systemctl poweroff --force --force`.

    - **This is basically the software equivalent of pulling the power plug!**

    - *This bares an even higher risk of data loss since services won’t have time to gracefully stop and unmount filesystems properly. But ideally this stage should never be reached (just a safety net), and if it does, we trust that the system is able to recover from it.*

    - *If you think the risk is too high, this fallback step can easily be disabled by setting `BSS_GRACE_PERIOD_SYSTEM=0`.*

    - **An optional "Mount Cleanup" step can be enabled** *before the forced shutdown to help mitigate potential filesystem issues (especially for ntfs/exFAT). When all features are enabled, the script will perform the following steps:*

      1.  Stopping automount units if systemd-automount is used to prevent new mounts during the shutdown process.

      2.  Terminate processes using the filesystems to be unmounted, to ensure they can be safely unmounted.

      3.  Sync the disks to flush all pending writes.

      4.  Unmount the filesystems to prevent potential corruption.

      5.  Final buffer flush with another sync before the forced shutdown.

# 🗓️ Zones

Every enforced time window is one line in `BSS_ZONES`: `START END LEVEL
[tag=NAME] [fallback=suspend|shutdown]`. Times are `HH:MM` or `HHMM`; a window
may wrap past midnight.

```bash
BSS_ZONES=(
  "12:00 13:00 lockscreen"             # lunch break (services stay up)
  "17:00 18:00 lockscreen"             # off the PC between work and evening
  "17:00 09:00 locked"                 # no redeploy/unlock in the evening + morning
  "19:00 07:00 nosudo   tag=sudo"      # bedtime-sudo-extra: +BSS_PAM_SUDO_DELTA
  "21:00 07:00 nologin"
  "22:00 07:00 suspend  tag=night"     # bedtime-extra: +BSS_EXTEND_DELTA
  "22:15 07:00 shutdown tag=night"
)
BSS_DAY_RESET="05:00"   # day boundary for the allowance ledger (and daily usage)
```

**Levels are cumulative**; where zones overlap, the strictest one wins:

| Level | Adds |
| ----- | ---- |
| `locked` | Tamper protection: no `bedtime-unlock`, `install.sh` redeploy or `uninstall.sh` (see [Tamper protection](#-tamper-protection)). |
| `nosudo` | `sudo` denied via pam_time; interactive root shells are killed (if `BSS_KILL_ROOT_SHELLS` is on). |
| `nologin` | Every new login denied (TTY, ssh). Unlocking the screen is unaffected: `/etc/pam.d/swaylock` has no account stack. |
| `lockscreen` | The session is locked once and must stay locked; every other session of the user (TTY, ssh) is ended. Unlocked, or not lockable at all → `BSS_LOCKSCREEN_FALLBACK`. The machine stays on, so services keep running (see [Lockscreen zones](#lockscreen-zones)). |
| `suspend` | The machine is put to sleep (`BSS_SLEEP_MODE`), and re-slept after every wake. |
| `shutdown` | The machine is powered off (the ladder in *How it works*). |

- **Bad lines are skipped, never fatal.** A line with an unknown level, a bad
  time or `START == END` is logged and ignored; `install.sh` shows the problems
  before it deploys the config. The remaining zones still apply, and the
  [failsafe window](#failsafe-window-0900-1000) always does.
- **`fallback=`** (lockscreen zones only) overrides `BSS_LOCKSCREEN_FALLBACK`
  for that zone: e.g. the night powers off on a violation, a daytime block
  only suspends.
- **Tags** name zones that an allowance grant shifts: `bedtime-extra` moves the
  start of every `tag=night` zone, `bedtime-sudo-extra` every `tag=sudo` zone
  (see [Allowance](#-allowance-bounded-extra-time)). A shift that reaches the
  zone's end disables that zone for the day.
- **`bedtime-status`** (user command, no sudo) shows the active level, the next
  lock/suspend/shutdown, the usage counters and today's zones with grants
  applied; `-a` also lists the zones already over. It warns when a lockscreen
  zone is configured but the [screen gate](#screen-gate-optional-manual) is not.

## Suspend zones

The first time in a suspend zone you get `BSS_SLEEP_GRACE`; after a wake or
reboot inside the same zone only `BSS_SLEEP_REGRACE` (30 s, long enough for
WiFi/Bluetooth to come back). No in-script loop is needed: the timer runs every
minute and simply re-sleeps the machine. With `BSS_WAKE_LIMIT` set, that many
wakes or reboots within `BSS_WAKE_LIMIT_MINUTES` of the same zone power the
machine off without grace.

- **No force fallback.** There is no meaningful "force suspend"; a failed sleep
  retries on the next tick. The force/cleanup ladder is shutdown-only.
- **Asymmetric grace.** Keep `BSS_GRACE_PERIOD_USER` (shutdown) short: by the
  time a shutdown zone opens, repeated wakes are "hacking for extra time".

**Sleep modes** (`BSS_SLEEP_MODE`): `suspend`, `hibernate`, `hybrid-sleep`,
`suspend-then-hibernate`. The script runs `systemctl <mode> -i` (the `-i` /
`--check-inhibitors=no` flag ignores inhibitors like Caffeine; requires a
systemd version that supports it, symmetric with the shutdown path's
`--ignore-inhibitors`).

> [!NOTE]
> `suspend` needs no special setup. `hibernate` and friends require working
> swap/resume (and, on Nvidia, VRAM-preservation) that **you** must set up first
> — that is out of scope here. The mode keyword is accepted; the prerequisites
> are your responsibility.

## Lockscreen zones

For blocks during the day in which the machine should stay up (GPU services
such as an LLM or TTS server used from another device) but the desk should not
be used. Per occurrence of the zone:

1. **Lock once.** After the `BSS_WARN_BEFORE` warnings, the zone's first tick
   notifies, waits `BSS_LOCK_GRACE` seconds and locks the session through logind
   (`loginctl lock-session`). swayidle runs the lock screen on that signal (its
   `lock` hook in `home/.config/sway/config.d/90-launch-apps.conf`). A session
   that is already locked (idle lock, woken from a suspend) counts as locked.
2. **Stay locked.** Every tick checks that seat0's active session is the user's
   wayland session and that the `BSS_LOCK_SCREEN_EXE` process runs inside that
   session. Any other session of the user (TTY logins, ssh) is ended; the
   systemd user manager and background sessions are left alone. New logins
   are denied anyway (the level includes `nologin`).
   **Pure ssh tunnels stay** (`ssh -N`, nothing but sshd in the session), since
   services may depend on them. Once a shell, a command, tmux or a remote editor
   runs over the same connection, the next tick ends it. A new tunnel, or the
   reconnect of a broken one, is a new login and waits until the zone is over
   (PAM cannot tell it from a shell): run permanent ones as a service with
   `Restart=always` on the client.
3. **Fallback.** Once the zone has locked (or tried to), a tick that finds the
   session unlocked runs `BSS_LOCKSCREEN_FALLBACK` (`suspend`, or `shutdown`).
   This covers every way out of the lock screen, not just the password: a VT
   switch to a getty, a reboot into a TTY, a session without a compositor or
   without swayidle (the lock never engages). There is no second first lock;
   the state is kept in `/var/lib/bedtime-shutdown/lockscreen.state`, so a
   reboot does not reset it. The suspend fallback uses the short
   `BSS_SLEEP_REGRACE` and the wake limit, and since the screen is locked
   before sleeping, a wake into the lock screen keeps the machine up.
4. **Nobody there: stay up.** With nobody logged in at the machine itself (e.g.
   woken and unlocked over ssh, no desktop yet) there is nothing to lock: no
   fallback, services keep running, ssh sessions are ended as above. It means no
   session of any user on seat0, and only remote, non-graphical sessions of
   `BSS_USER_NAME`. Any local login ends this state, and if the login state
   cannot be read, somebody is assumed to be there.

- **The lock screen tells you.** `bin/sway-lock` uses a background rendered by
  `bin/bedtime-lock-notice` from the status file. While a block is active, or
  starts within the hour, it shows a notice: when the block ends, and whether
  unlocking is disabled (gate) or ends in the fallback (no gate). On every lock
  it also shows the `bedtime-status` output (bottom left) and the hotkeys that
  work on the lock screen (bottom right). The image is fixed at lock time; the
  status block shows that time. Layout: a 1920x1080 panel scaled to the output
  and centred, so it fits any resolution from full HD up.
- **Suspending or shutting down from the lock screen** needs no unlock: a short
  press on the power button (logind `HandlePowerKey=suspend`,
  `setup/modules/50-power.sh`), or `mod+Escape`, then `Shift+s` (suspend,
  `bin/sway-suspend`) or `Shift+d` and `d` again (shut down); all bound
  `--locked`. A wake lands on the lock screen again, and the zone carries on.
- **Locked time is a break** for the usage limits, like before.
- **Not covered:** streaming the desktop (e.g. Sunshine) streams the lock
  screen; see `docs/TODO.md`.

### Screen gate (optional, manual)

Without it, the right password unlocks the screen in a lockscreen zone, and
the next tick (within a minute) runs the fallback: the services are gone until
you wake the machine again. With the gate, the lock screen refuses the
password while the status says `lockscreen` or higher, so a habitual unlock
attempt is harmless.

`install.sh script` (and `all`) deploys `/opt/bin/bedtime-screen-gate`. Adding it
to the lock screen's PAM file is a manual step on purpose (pam.d is never
edited by a script here). In `/etc/pam.d/swaylock`, add as the first line:

    auth requisite pam_exec.so quiet /opt/bin/bedtime-screen-gate

- **Fails open:** a missing, unreadable or stale status file (older than 3 min,
  i.e. the tick is not running) allows the unlock, and the failsafe window
  writes `none`. The gate never keeps you out of your session for good.
- **Check:** `bedtime-status` (warning line) or `SCREEN_GATE=on|off` in
  `/run/bedtime-shutdown/status`. Test it outside a zone first: lock, unlock.
- **Before removing the gate binary,** remove that PAM line: a PAM stack that
  calls a missing program fails, and the screen would no longer unlock.
  `uninstall.sh` keeps the binary while the line is there.

## Usage limits (session break + daily cap)

Clock zones alone do not stop a six-hour stretch at the PC. A usage counter,
updated by the same 1-minute tick, adds two limits:

```bash
BSS_SESSION_MAX=120          # minutes of use, then a forced break (0 = off)
BSS_SESSION_BREAK=30         # length of the forced break
BSS_SESSION_LEVEL="suspend"  # level of the forced break
BSS_DAILY_MAX=360            # minutes of use per day (from BSS_DAY_RESET), 0 = off
BSS_DAILY_LEVEL="suspend"    # level from the daily limit until BSS_DAY_RESET
BSS_LIMIT_NOSUDO_BEFORE=15   # sudo denied in the last 15 min before a limit
BSS_WARN_BEFORE="10 3 1"     # notify N minutes before anything locks or suspends
```

- **What counts:** all time between two ticks, idle time included. A pause is
  time asleep or powered off, time behind the lock screen, and time with nobody
  logged in at the machine itself (ssh only, see *Lockscreen zones*, 4). Any
  local login counts, with or without a desktop. Asleep: the boot
  id changed, or the slept time since boot (`CLOCK_BOOTTIME` minus
  `CLOCK_MONOTONIC`, read via `python3`) grew; without python3 the kernel's
  suspend counter decides, which can lag behind the first tick after a resume.
  The last two need two ticks in a row that both saw it. Locked: a
  `BSS_LOCK_SCREEN_EXE` process (default `/usr/bin/swaylock`, matched by its
  `/proc` exe) of `BSS_USER_NAME`, running in the session that is on screen
  (seat0's active wayland session). A stopped timer is not a pause: the next
  tick counts the whole gap.
- **New session:** after the forced break, or after being away (asleep, off,
  locked and not logged in add up) for `BSS_SESSION_BREAK` minutes or more (a suspend or
  lockscreen zone like the lunch break counts). A reboot alone keeps the session and a running
  break.
- **Reached limits become zones** (`break`, `daily`, and `limit` for the
  nosudo lead-in), so PAM, the root-shell kill, tamper protection, suspend and
  the wake limit treat them like configured zones. `bedtime-status` lists them.
- **Warnings** go out `BSS_WARN_BEFORE` minutes before a zone at level suspend
  or higher starts, and before the session or daily limit is reached.
- The counter keeps running in the failsafe window; only enforcement is lifted.
  State: `/var/lib/bedtime-shutdown/usage.state` (root only).

## Countdown overlay (`bedtime-overlay`)

A notification in a corner is easy to miss on a wide screen, or to forget
under hyperfocus. `bin/bedtime-overlay` (user daemon, deployed by
`dotfiles-link`, started by sway with `exec_always bedtime-overlay --replace`)
shows a banner at the top centre of every monitor:

- from 10 minutes before a suspend or shutdown (zone, session limit or daily
  limit): small, e.g. `Suspend in 9:12` with the reason;
- in the last minute and during the grace period: large and red, with
  "Save your work.", counting down to the second.

It takes no keyboard or pointer input, so it never blocks work. It reads the
status file: `NEXT_*` (next suspend/shutdown within the hour) is written every
tick, `ACTION_*` when a grace period starts. `bedtime-overlay --check` prints
the current banner text. Needs `python3-gi python3-gi-cairo
gir1.2-gtk4layershell-1.0` (system Python, not uv).

# 🛠️ Installation & Setup

Since this script handles system power, we need to set it up with root permissions and a systemd timer.

## Quick Install

``` shell
cd bedtime-shutdown
sudo ./install.sh
```

This repo is the **single source of truth**: edit the files here, then deploy
them with `install.sh`. The default (no arguments) is safe and non-destructive —
it updates the script and installs the config + systemd units *only if missing*.

`install.sh` takes an optional **target** plus options:

| Target | Action |
| ------ | ------ |
| *(none)* | Update the script; install config/units **only if missing**. |
| `script` | Deploy the script to `/opt/bin/bedtime-shutdown.sh`. |
| `config` | Deploy the config to `/etc/bedtime-shutdown.conf` (diff + confirm). |
| `units`  | Deploy `bedtime.service` + `bedtime.timer`, then `daemon-reload`, enable and restart the timer. |
| `all`    | Deploy script + config + units. |

| Option | Effect |
| ------ | ------ |
| `-f`, `--force` | Overwrite existing files without prompting. |
| `-n`, `--dry-run` | Show what would change; write nothing (no root needed). |
| `--diff` | Show diffs between repo and system; write nothing. |
| `-h`, `--help` | Show help. |

``` shell
sudo ./install.sh                # first install / safe update
./install.sh --diff all          # preview every change (no root, no writes)
sudo ./install.sh config         # push config changes (diff, then confirm)
sudo ./install.sh units --force  # replace units, reload + restart the timer
```

Existing `/etc` files are never clobbered silently: `install.sh` shows a diff and
asks first (unless `--force`), and backs up the previous version to `<file>.bak`.
Because the repo is authoritative, **edit here and redeploy** rather than editing
`/etc` directly.

## Configuration

Edit the config **in this repo** (`bedtime-shutdown.conf`), then deploy it with
`sudo ./install.sh config`. You *can* still edit `/etc/bedtime-shutdown.conf`
directly, but the next deploy will offer to overwrite it — the repo wins.

Key settings to customize:

- **`BSS_USER_NAME`**: Set to your actual username (default: first non-root user)

- **`BSS_ZONES`**: All enforced windows, one line each (see *Zones* above)

- **`BSS_DAY_RESET`**: Day boundary for allowance grants and the daily usage limit (shipped: `05:00`)

- **`BSS_SESSION_MAX` / `BSS_DAILY_MAX`**: Usage limits in minutes (shipped: 120 with a 30-minute break, 360 per day)

- **`BSS_GRACE_PERIOD_USER`**: Time to save work before shutdown (shipped: `60` s — kept short because a suspend zone precedes it)

- **`BSS_GRACE_PERIOD_SYSTEM`**: Time to gracefully shutdown before forced power-off (shipped: `180` s / 3 min)

- **`BSS_SLEEP_MODE` / `BSS_SLEEP_GRACE`**: How and after which grace suspend zones sleep (shipped: `suspend`, 180 s)

- **`BSS_LOCK_GRACE` / `BSS_LOCKSCREEN_FALLBACK`**: Grace before a lockscreen zone locks, and what an unlocked session gets there (shipped: 60 s, `suspend`)

> [!IMPORTANT]
> Check every zone at level `nologin` or higher before deploying: it locks you out of new logins at that time. Run `bedtime-status -a` after a deploy to see the effective zones.

## Systemd Units

The `bedtime.service` and `bedtime.timer` units are tracked in this repo. Deploy
them with:

``` shell
sudo ./install.sh units
```

This copies both units to `/etc/systemd/system/`, runs `daemon-reload`, and
enables + restarts the timer. Edit the unit files **in the repo**, never in
`/etc`, then redeploy.

The timer fires every minute around the clock. The script checks the
configured zones itself and exits outside them, so changing a window never
requires touching the timer.

Verify after deploying:

``` shell
systemd-analyze verify /etc/systemd/system/bedtime.timer
systemctl list-timers bedtime.timer
# Preview the next 5 fire times for a calendar spec:
systemd-analyze calendar --iterations=5 "*-*-* *:*:00"
```

**Manual alternative** (without `install.sh`): copy `bedtime.service` and
`bedtime.timer` to `/etc/systemd/system/`, then `sudo systemctl daemon-reload &&
sudo systemctl enable --now bedtime.timer`.

## Failsafe window (09:00-10:00)

Every day from 09:00 to 10:00 nothing is enforced, whatever the config says: no
sleep, no shutdown, no root-shell kill, no tamper protection, and the managed
PAM block is emptied (restored by the first tick after 10:00). This guarantees a
way back in if a config blocks around the clock. The times are constants in
`bedtime-lib.sh`.

- The PAM block is emptied **before** the config is loaded, so this also works
  when the config is broken (syntax error, empty `BSS_USER_NAME`, …) and the
  tick or re-arm exits early.
- With `BSS_REARM_ENFORCE_PAM=false` nothing re-asserts the block after 10:00,
  so it stays empty.
- The failsafe writes (emptying at 09:00, restoring at 10:00) never touch
  `time.conf.bedtime.bak`, so it never ends up holding the emptied block.

## Fallback: Cron Job

For additional resilience, you can also create a cron job as a fallback in case systemd timers fail:

``` shell
sudo crontab -e
```

Add the following line:

``` cron
# Bedtime Backup: Run every 15 minutes from hour 21 through 05
# (cron hour ranges cannot wrap past midnight, so list both sides explicitly)
*/15 21-23,0-5 * * * /opt/bin/bedtime-shutdown.sh
```

## Testing Before Live Deployment

Before enabling the timer, test the script with a dry run:

``` shell
# Test with the live config:
sudo /opt/bin/bedtime-shutdown.sh --dry-run -vv

# Or test with a temporary config:
cp /etc/bedtime-shutdown.conf /tmp/test-bedtime.conf
editor /tmp/test-bedtime.conf
/opt/bin/bedtime-shutdown.sh --config /tmp/test-bedtime.conf --dry-run -vv
```

A dry run never writes the sleep state, so consecutive dry runs cannot reach
the re-sleep grace or the wake limit. To test those as a normal user, point
`BSS_SLEEP_STATE_FILE` in the test config at a scratch file, write a state line
by hand (`<zone-start-date>T<zone-start HHMM>-static <marker> [wake-epoch ...]`), and fake
time and marker with the non-root test overrides:

``` shell
echo "$(date +%F)T2200-static old:1 $(( $(date +%s) - 60 ))" > /tmp/sleep.state
BSS_TEST_NOW=2205 BSS_TEST_MARKER=new:2 \
  /opt/bin/bedtime-shutdown.sh --config /tmp/test-bedtime.conf --dry-run -vv
```

## Updating

Pull the repo, then redeploy what changed:

``` shell
cd bedtime-shutdown
git pull
./install.sh --diff all      # see what changed vs. the system (no writes)
sudo ./install.sh script     # update just the script, or:
sudo ./install.sh all        # script + config + units (config/units diff + confirm)
```

The default `sudo ./install.sh` updates the script and leaves an existing config
and units untouched — use the explicit `config` / `units` targets to push those.

# ⚙️ Configuration

## Configuration File

The script uses a configuration file (default: `/etc/bedtime-shutdown.conf`) with the following key settings:

- `BSS_USER_NAME`: User to notify before shutdown (default: first non-root user)

- `BSS_GRACE_PERIOD_USER`: Grace period in seconds between user notification and shutdown (default: 180)

- `BSS_GRACE_PERIOD_SYSTEM`: Grace period in seconds between graceful and forced poweroff (default: 180, set to 0 to disable forced fallback)

- `BSS_ZONES`: Enforced windows, one `"START END LEVEL [tag=NAME] [fallback=suspend|shutdown]"` line each. Levels: `locked`, `nosudo`, `nologin`, `lockscreen`, `suspend`, `shutdown` (cumulative, strictest wins). See *Zones* at the top.

- `BSS_DAY_RESET`: Day boundary (HH:MM) for allowance grants and the daily usage limit (default: `05:00`).

- `BSS_SLEEP_MODE`: Sleep mode of suspend zones — `suspend` | `hibernate` | `hybrid-sleep` | `suspend-then-hibernate` (default and fallback for an unknown value: `suspend`).

- `BSS_SLEEP_GRACE`: Grace period in seconds before sleeping (default: 180).

- `BSS_SLEEP_REGRACE`: Grace period in seconds before sleeping **again** in the same zone, after a wake or reboot (default: 30). Short on purpose, but long enough for WiFi/Bluetooth to come back up.

- `BSS_LOCK_GRACE`: Seconds between the notification and the lock in a lockscreen zone (default: 60).

- `BSS_LOCKSCREEN_FALLBACK`: What an unlocked (or unlockable) session in a lockscreen zone gets — `suspend` | `shutdown` (default and fallback for an unknown value: `suspend`).

- `BSS_WAKE_LIMIT` / `BSS_WAKE_LIMIT_MINUTES`: That many wakes (any source, reboots included) within that many minutes of the same suspend zone power the machine off without grace (defaults: `0` = off / 15). Wakes are detected via the kernel's suspend counter (`/sys/power/suspend_stats/success`) plus the boot id, so a failed suspend does not count. Verified with `suspend` only; plain `hibernate` may not update that counter, so wakes might not be counted there.

- `BSS_SESSION_MAX` / `BSS_SESSION_BREAK` / `BSS_SESSION_LEVEL`: Session limit in minutes of use (0 = off), the forced break after it, and the break's level (defaults: 0 / 30 / `suspend`). See *Usage limits* at the top.
- `BSS_LOCK_SCREEN_EXE`: Lock screen binary; time behind it is not use, and it is what lockscreen zones check for (default: `/usr/bin/swaylock`, `""` = locked time counts, and lockscreen zones always fall back).

- `BSS_DAILY_MAX` / `BSS_DAILY_LEVEL`: Daily limit in minutes of use (0 = off) and the level until the next `BSS_DAY_RESET` (defaults: 0 / `suspend`).

- `BSS_LIMIT_NOSUDO_BEFORE`: Deny sudo this many minutes before a usage limit (default: 0 = off).

- `BSS_WARN_BEFORE`: Minutes before a lock/suspend/shutdown to notify, space separated (default: `"10 3 1"`, `""` = off).

- `BSS_PAM_BLOCK`: Optional extra `time.conf` lines, written verbatim after the zone rules (default: empty).

- `BSS_LOGFILE`: Optional log file path for persistent logging (can be overridden via `--logfile` CLI option)

- Emergency override settings (see [Enable Hardware Key Override](#enable-hardware-key-override))

## CLI Options

``` shell
Usage: bedtime-shutdown.sh [OPTIONS]

Options:
  -c, --config FILE        Specify an alternative configuration file (default: /etc/bedtime-shutdown.conf).
  -l, --logfile FILE       Write log output to specified file (overrides BSS_LOGFILE from config).
  -n, --no-act, --dry-run  Log shutdown command instead of executing it; all other logic executes normally.
  -v, --verbose            Increase verbosity level (can be specified multiple times, in short: -vvvv for full trace)
  -q, --quiet              Suppress debug output.
  -h, --help               Show this help message.

Verbosity Levels:
  0 (default)  Standard output
  1            Info output
  2            Debug output
  3            Debug output with set -v (shows commands before expansion)
  4            Debug output with set -x (shows command execution with expansions)
```

# ⚙️ Customization

## Applying Changes to Systemd Units

First of all, whenever either of the `/etc/systemd/system/bedtime.*` files are changed, ensure to reload the systemd daemon and restart the relevant unit(s):

``` shell
sudo systemctl daemon-reload

# for changes to the timer
sudo systemctl restart bedtime.timer
sudo systemctl status bedtime.timer

# for changes to the service
sudo systemctl restart bedtime.service
sudo systemctl status bedtime.service
```

## Change the Zones

- Edit `BSS_ZONES` in the repo's `bedtime-shutdown.conf` and deploy it with `sudo ./install.sh config` (outside a `locked` zone). The timer runs every minute and needs no change.

- With `BSS_REARM_ENFORCE_PAM=true` the PAM rules follow the zones automatically (next tick).

## Change the Grace Periods

- Edit `BSS_GRACE_PERIOD_USER` and `BSS_GRACE_PERIOD_SYSTEM` in `/etc/bedtime-shutdown.conf`.

## Enable Log File

To enable persistent logging to a file:

- Edit `BSS_LOGFILE` in `/etc/bedtime-shutdown.conf` (e.g., `BSS_LOGFILE="/var/log/bedtime-shutdown.log"`)

  - Or use the `--logfile` CLI option (overrides config file setting)

- Ensure the file/directory is writable by root (or by your user for dry-run testing)

## Enable Hardware Key Override

There are three options to prevent the shutdown on a given night using a "hardware key" like a USB stick or other removable media.

### A. Using a Removable Media File

You can optionally use a USB stick (or other removable media) as a "hardware key" to prevent the shutdown on a given night while it is plugged in. To do so:

- Uncomment `BSS_EMERGENCY_OVERRIDE_FILE_MEDIA_DIR` in `/etc/bedtime-shutdown.conf` and ensure that it points to the correct mount location for your system (default: `/media/$BSS_USER_NAME` for Ubuntu).

- Uncomment `BSS_EMERGENCY_OVERRIDE_FILE_NAME` in `/etc/bedtime-shutdown.conf` and set it to your desired filename (default: `.bedtime-shutdown.emergency-override.$BSS_USER_NAME`).

- Create an empty file with that name on a USB stick or removable media (dir and file name as defined above): `touch /media/$(whoami)/my-usb-stick/.bedtime-shutdown.emergency-override.$(whoami)`

When the script runs, it will check if the specified file exists on any mounted media. If found, it aborts the shutdown process for that night.

### B. Using a Flash Drive Label

The script can optionally check if a USB flash drive (or any other block device) with a specific LABEL is present. To do so:

- Uncomment `BSS_EMERGENCY_OVERRIDE_BLOCK_DEVICE_LABEL` in `/etc/bedtime-shutdown.conf` to your desired label (e.g., `BEDTIME-OVERRIDE`).

- Ensure that your USB stick or removable media is labeled accordingly.

  - *To check the label you can use `eject -l /dev/sdX` or `lsblk -f` (or `lsblk -fno LABEL | grep -v '^$'` for labels only).*

  - *To set/change the label you can use e.g. `mlabel` (from `mtools`) or `gparted`*

When the script runs, it will check if any mounted media has that label. If found, it aborts the shutdown process for that night.

### C. Using a USB Device ID

You can optionally use a specific USB device ID as a hardware key to prevent shutdown. This can be any USB device like a flash drive, a YubiKey, an old WiFi/BT stick, or any other USB peripheral. To do so:

- Uncomment `BSS_EMERGENCY_OVERRIDE_USB_ID` in `/etc/bedtime-shutdown.conf` and set it to the desired USB device ID (format: "1234:abcd").

  - *To find the device ID, use `lsusb` (e.g. `lsusb | grep -i realtek`).*

When the script runs, it will check if a USB device with that ID is connected. If found, it aborts the shutdown process for that night.

# 💪 Hardening Tips

## 🔒 Lock down the Script

In addition the file access limitations we already discussed above, you can make the script immutable to prevent any changes (even by root, unless the immutable flag is removed again):

``` shell
sudo chattr +i /opt/bin/bedtime-shutdown.sh
# Use `chattr -i` to remove the immutable flag again.
```

## 🔒 Advanced Lock-in (PAM)

Zones at level `nosudo` and higher are enforced through pam_time
(`/etc/security/time.conf`). Re-arm and the tick write those rules for you (see
[PAM re-assert](#-pam-re-assert-managed-block)); the one manual step is enabling
the PAM module. The optional [screen gate](#screen-gate-optional-manual) for
lockscreen zones is a second, separate PAM line.

Edit `/etc/pam.d/common-account` and add the following line near the beginning:

    account    required    pam_time.so

> [!WARNING]
> Be careful with this! A `nologin` zone keeps you from logging in until it ends. In doubt keep a root terminal `sudo -i` open before the first live test, so you can revert the changes if needed.

> [!NOTE]
> Depending on your distribution, the relevant PAM file may differ. There are usually also individual service configuration and `@include` files (e.g. `/etc/pam.d/sudo`, `/etc/pam.d/login`, etc.) in case you want to apply the time restriction only to specific services instead of globally via `common-account`. By running `grep -r common-account /etc/pam.d/` you can find out which files include the global configuration we edited above.

# 🛡️ Self-Defense / Self-Healing

The hardening tips above are manual and static. The pieces below make the system
**bias toward *on*** — it recovers from any disable/reboot on its own, re-asserts
its own file state and PAM rules, and can neutralise the easiest bypass (a
pre-opened root shell). Everything ships **off/conservative by default**; you opt
in via `/etc/bedtime-shutdown.conf`. Deploy it all with:

``` shell
sudo ./install.sh rearm      # or 'all' (script + config + units + rearm)
```

## 🔁 Auto re-arm (`bedtime-rearm.timer`)

The problem: a disabled `bedtime.timer` stays off for days (and across reboots),
and re-enabling it needs remembering *and* doing it right (`enable` **and**
`start`; unmask if masked).

`bedtime-rearm.timer` fires at **08:00, 12:00, 16:00 and ~2 min after boot** and
runs `bedtime-rearm.sh`, which is **enable-only** — it never stops or disables
anything. Each run:

1. Unmasks / enables / starts `bedtime.timer` (and itself), so any evening disable
   is undone well before the next night; the daytime schedule means *this* timer
   is unlikely to be disabled in a low-introspection moment.
2. `BSS_REARM_ENFORCE_PERMS=true` (default): restores `root:root` + expected modes
   (script `0700`, config `0600`, units `0644`) if they drifted.
3. `BSS_REARM_ENFORCE_IMMUTABLE=true` (default off): re-applies `chattr +i` to the
   script/config/unit files.
4. `BSS_REARM_ENFORCE_PAM=true` (default off): re-asserts the PAM rules (below).

Test it without touching anything:

``` shell
sudo /opt/bin/bedtime-rearm.sh --dry-run -vv
```

## 🔒 Lock / unlock the files

`bedtime-lock` / `bedtime-unlock` toggle `chattr +i` on all bedtime files
(script, config, units, rearm units, the lock helpers themselves), so editing
them is a deliberate act:

``` shell
sudo /opt/bin/bedtime-unlock   # clear immutability to edit / redeploy
sudo /opt/bin/bedtime-lock     # re-lock (the next re-arm also re-locks if ENFORCE_IMMUTABLE=true)
```

Use the full path: sudo's `secure_path` does not include `/opt/bin`, and the
files are root-only (0700), so neither `sudo bedtime-unlock` nor tab completion
finds them. The same applies to `/opt/bin/bedtime-rearm.sh`.

`install.sh` is immutability-aware: it warns and skips a target that is still
`+i`, so run `bedtime-unlock` before redeploying locked files.

## 🔐 PAM re-assert (managed block)

When `BSS_REARM_ENFORCE_PAM=true`, re-arm and every tick render the zones into
a **managed marker block** at the tail of `/etc/security/time.conf`, one line
per zone at level `nosudo` or higher:

```
# >>> bedtime-rearm managed >>> DO NOT EDIT BELOW THIS LINE
...
*;    *; <user>; !Al1200-1300     # lockscreen zone 12:00-13:00 (implies nologin)
sudo; *; <user>; !Al1900-0700     # nosudo zone 19:00-07:00
*;    *; <user>; !Al2100-0700     # nologin zone 21:00-07:00
# <<< bedtime-rearm managed <<<
```

`nosudo` zones become a `sudo` rule, `nologin` and higher a `*` rule. Grant
shifts are applied, so a `bedtime-sudo-extra` grant moves the sudo rule within a
minute. Everything from the begin-marker to EOF is overwritten on each run, so
manual edits below it are reverted. Because **pam_time enforces *all* matching
rules (logical AND)**, an appended deny can never be overridden by an earlier
"allow" line.

`BSS_PAM_BLOCK` adds optional **complete `time.conf` rule lines**, written
verbatim after the zone rules (restrict by tty/service, logic lists `& |`).
`${BSS_USER_NAME}` expands, so the username is not hardcoded. Format is
pam_time's own: `<services>; <ttys>; <users>; <times>`, and the time range is
**two 24-hour `HHMM` values with no colon** (`2100-0500`, *not* `21:00-05:00`).
A clearly malformed line (wrong field count, or an `HH:MM` colon in the time) is
**warned and skipped** rather than written.

Re-arm **verifies** `account required pam_time.so` is active in
`/etc/pam.d/common-account` and refuses to write the block otherwise (it will not
edit `common-account` for you — that is `pam-auth-update` territory; add the line
by hand once, see *Advanced Lock-in (PAM)* above).

> [!WARNING]
> A bad `time.conf` rule can lock you out. Test with `--dry-run` first, and keep a
> `sudo -i` shell open on the first live run. **Recovery:** the
> [failsafe window](#failsafe-window-0900-1000) empties the managed block every
> day at 09:00; fix the config then.

## 💀 Root-shell terminator (opt-in)

The weakest link is a **pre-opened root shell** (`sudo -s`, or a root shell in
tmux/TTY) left running before the auth cutoff: at bedtime it can `systemctl stop
bedtime.service` / disable the timer with near-zero effort. When
`BSS_KILL_ROOT_SHELLS` is enabled, **every 1-min tick** at level `nosudo` or
higher terminates them. The level includes grant shifts, so root shells live
exactly as long as sudo does.

Selection and kill:

- Selects `EUID 0` processes that **own a controlling tty** *and* are a shell
  (`BSS_KILL_ROOT_SHELLS_COMMS`, default `bash zsh sh dash fish`) *or* a direct
  child of `sudo`/`su`/`login`; **excludes** this script's own process tree and
  PID 1.
- `SIGTERM` → wait → `SIGKILL`, then drops cached `sudo` timestamps
  (`/run/sudo/ts/*`) so a fresh `sudo` must re-auth (which PAM then blocks).

Values: `false` (default) · `list` (log the PIDs it *would* kill, kill nothing —
safe observation) · `true` (actually terminate). It cannot stop a grub/rescue
shell or install-media bypass — those are accepted as out of scope.

**Test the selection safely** before enabling for real: set
`BSS_KILL_ROOT_SHELLS=list`, open a `sudo -s` in another pane, and run the script
inside a `nosudo` zone with `--dry-run -vv` — confirm it lists that shell and
**not** the bedtime process tree, PID 1, or your normal (non-root) shells.

## Rollout order (recommended)

1. `rearm` with perms/immutability — pure safety, no behaviour change.
2. Root-shell terminator — first `list`, then `true`.
3. PAM re-assert — last, `sudo -i` held open on the first live test.

## 🖥️ Server guard

Installing this on a server by accident (e.g. from a VS Code / SSH session you
did not realise was remote) turns into a nightly outage — and a box that powers
off ~60 s after every boot inside the window. Two layers prevent that:

- **Runtime:** `bedtime-shutdown.sh` and `bedtime-rearm.sh` refuse to act on
  hosts in `BSS_SERVER_HOSTS` (a constant in `bedtime-lib.sh`, matched against
  the full and short hostname). They log an error and exit 0: no poweroff, no
  sleep, no PAM edit.
- **Install:** `install.sh` shows a red banner when the host is listed, has no
  graphical hint (default target, display manager, x11/wayland session), or the
  session is remote (sshd in the process tree). A real deploy then asks you to
  **type the hostname** — it makes you check *which* machine this is.

## 🧱 Tamper protection

Friction against the impulsive way out (uninstall / unlock / redeploy while
sudo still works, or from a rescue shell). Active while **any zone** is active
(level `locked` or higher), never in the failsafe window. Configured by the
`BSS_TAMPER_*` settings; an invalid setting counts as off (it never locks you
out). Skipped on the server hosts above.

| Action | While a zone is active | Otherwise |
| ------ | ---------------------- | --------- |
| `uninstall.sh` | refused (rescue/emergency mode too) | cooling-off, then typing challenge |
| `bedtime-unlock` | refused | typing challenge |
| `install.sh` redeploy | refused | allowed |
| lock / re-arm | never gated — they only strengthen | |

A refusal names the time the blocking zones end.

- **Cooling-off:** the first `uninstall.sh` run only files a request
  (`/var/lib/bedtime-shutdown/uninstall-request`). A later run between
  `BSS_TAMPER_UNINSTALL_DELAY_H` (24) and `BSS_TAMPER_REQUEST_EXPIRY_H` (72)
  hours after it may proceed. `uninstall.sh --cancel` withdraws it.
- **Typing challenge:** random text (`words` or `chars`, up to 1000 chars),
  typed over a dim reference: green = right, red = wrong. Backspace fixes typos,
  Enter only works once everything is correct, Ctrl-C aborts. Pasting is ignored
  (bracketed paste, or a burst of queued keys). Optionally,
  `BSS_TAMPER_CHALLENGE_MAX_ERRORS_PCT` swaps in a new text after too many typos.
- **Validation:** the expiry must be ≥ delay + 24 h, so an uninstall slot
  always exists (the failsafe window always qualifies). `install.sh` asks for a
  typed confirmation before deploying a config that breaks this.

None of this stops a determined root user — it buys the impulse time to pass.

## 🗑️ Uninstall

``` shell
./uninstall.sh --dry-run     # preview (no root needed)
sudo ./uninstall.sh          # stop/disable units, clear chattr +i, remove files,
                             # PAM managed block, root cron entry, lock + log
```

`/etc/pam.d/common-account` is never edited; a `pam_time.so` line there is only
reported. Tamper protection applies (see above).

# ⏳ Allowance (bounded "extra time")

A sanctioned, bounded way to buy a little extra time so the finish-this-one-thing
urge doesn't force an all-or-nothing disable. Two **independent**, count-based
allowances — **one grant per day, N grants per week** — not minute budgets. A
grant shifts the **start** of every zone with the configured tag by a fixed
delta, for the rest of the day. The day starts at `BSS_DAY_RESET` (05:00, so a
late-night grant counts for that evening); the week at `BSS_ALLOWANCE_RESET_DOW`
plus `BSS_DAY_RESET`.

How a grant flows: you run a user command (**no sudo** — you ask when sudo may
already be blocked), it previews the shifted zones + remaining budget and, on
confirmation, drops a request marker in `~/.local/state/bedtime/`. The root
bedtime tick (every minute) validates it against the **root-owned ledger**
(`/var/lib/bedtime-shutdown/allowance.ledger`, so the limits can't be faked),
applies it, and publishes a status snapshot (`/run/bedtime-shutdown/status`) the
command reads. So a grant takes effect **within ~1 min**, not instantly. Both
commands deploy with `dotfiles-link` (they need no root); the rest deploys with
`install.sh`.

## Sudo extension — `bedtime-sudo-extra`

Shifts every `tag=sudo` zone (shipped: the 19:00 `nosudo` zone) by
`BSS_PAM_SUDO_DELTA`. Config:

```bash
BSS_PAM_SUDO_ENABLE=true
BSS_PAM_SUDO_TAG="sudo"
BSS_PAM_SUDO_DELTA="1:00"     # 19:00 -> 20:00
BSS_PAM_SUDO_WEEKLY_MAX=3
```

```shell
bedtime-sudo-extra        # preview (shifted zones + local time + budget), confirm, request
bedtime-sudo-extra -s     # show status only
bedtime-sudo-extra -y     # skip the confirmation prompt
```

The PAM rule and the root-shell terminator move with the grant.

## Bedtime extension — `bedtime-extra`

Postpones tonight's `tag=night` zones (shipped: suspend 22:00, shutdown 22:15)
by a **fixed delta** (no per-night fiddling — you decide whether a whole extra
hour and a half is worth it). The zone ends are unchanged. Config:

```bash
BSS_EXTEND_ENABLE=true
BSS_EXTEND_TAG="night"
BSS_EXTEND_DELTA="1:30"     # fixed postponement (H:MM or minutes)
BSS_EXTEND_WEEKLY_MAX=3
```

```shell
bedtime-extra        # preview base->shifted zones + budget, confirm, request
bedtime-extra -s     # status only
```

Rules: it must be requested **before** a tagged zone opens — the tick rejects it
once you're already inside one (a static postponement, not a mid-shutdown
reprieve), so there's no "reboot and extend to keep going". Untagged zones stay
put: the 21:00 `nologin` zone still locks you out after an idle-lock (by
design). A shift that reaches a zone's end disables that zone for the day.

# ❓ FAQ

**Q: What about DST (Daylight Saving Time) changes?**

**A:** Both the script and the systemd timer uses local time, so DST changes are handled automatically. This is unless the system time zone is correctly set (e.g. `CET` and **not** `UTC`). You can use `timedatectl` to check or change the time zone. But in the end this is not a critical application, so a one-hour shift in shutdown time during DST transitions should not be a big deal. The important part is, that the script will still be executed and not skipped.

**Q: Can I run the script in dry-run mode without sudo?**

**A:** Yes! As long as the configuration file is readable by your user, you can run the script in `--dry-run` mode without sudo. This is helpful for testing and development. Some features like `wall` broadcasts and GUI notifications to other users may fail, but this is expected and safe for testing.

**Q: How do I debug issues with the script?**

**A:** Use the verbosity options: - `-v` for verbose mode (shows commands before expansion) - `-v -v` for debug mode (shows full command execution with expansions and debug log messages) - Add `--logfile /tmp/bedtime-debug.log` to save output to a file for review
