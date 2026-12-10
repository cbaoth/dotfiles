If you find yourself doom-scrolling or debugging at 02:00 (2 AM), this script is your new best friend (or worst enemy). It forces a system shutdown at a set time every night to make sure you actually get some sleep.

# How it works

1.  **The Warning:** At 21:30 (or whenever you schedule it), the script triggers and sends a "critical" notification to your desktop.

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

# 💤 Sleep Phase (optional)

By default the script only ever **powers off**. You can optionally add a
**softer, earlier phase** that first puts the machine to *sleep* (suspend,
hibernate, …) and only escalates to the hard shutdown later in the night. It is
**opt-in and off unless configured** — with the `BSS_SLEEP_*` settings unset the
behaviour is exactly as described above.

**The staged model:**

1.  **Sleep window (soft):** during the earlier part of the night the machine is
    put to sleep. If you wake it — on purpose, or by a stray USB-mouse
    twitch — the next timer tick simply re-sleeps it. No in-script loop is
    needed; the timer *is* the loop. The first time in a window you get
    `BSS_SLEEP_GRACE`; after a wake only `BSS_SLEEP_REGRACE` (30 s). With
    `BSS_WAKE_LIMIT` set, that many wakes or reboots within
    `BSS_WAKE_LIMIT_MINUTES` power the machine off.

2.  **Shutdown window (hard):** later, the unchanged shutdown ladder above takes
    over (graceful → optional mount cleanup → forced poweroff). This is the
    guaranteed backstop.

**Key properties:**

- **Bedtime-first precedence.** At runtime the shutdown window is checked
  *first* and always wins where it is active, so a mis-set sleep window can never
  shadow (and thereby defeat) the hard shutdown.

- **No overlap, validated at startup.** The sleep window must sit strictly
  before the shutdown window: `sleep_start < sleep_end <= shutdown_start <
  shutdown_end`, the sleep grace must fit inside the sleep window, and the sleep
  window must be at least 15 minutes wide. An invalid setup **fails hard** — so
  you catch it during `--dry-run`, not at 3 AM.

- **Sleep has no force fallback.** There is no meaningful "force suspend"; a
  failed sleep just retries on the next tick and, once the shutdown window opens,
  self-escalates to a real shutdown *by time*. The force/cleanup ladder stays
  shutdown-only.

- **Separate, asymmetric grace periods.** `BSS_SLEEP_GRACE` (sleep) is meant to
  be generous; keep `BSS_GRACE_PERIOD_USER` (shutdown) short — by the time the
  hard window opens, repeated wakes are "hacking for extra time", so the short
  grace is the point.

**Sleep modes** (`BSS_SLEEP_MODE`): `suspend`, `hibernate`, `hybrid-sleep`,
`suspend-then-hibernate`. The script runs `systemctl <mode> -i` (the `-i` /
`--check-inhibitors=no` flag ignores inhibitors like Caffeine; requires a
systemd version that supports it — symmetric with the shutdown path's
`--ignore-inhibitors`).

> [!NOTE]
> `suspend` needs no special setup. `hibernate` and friends require working
> swap/resume (and, on Nvidia, VRAM-preservation) that **you** must set up first
> — that is out of scope here. The mode keyword is accepted; the prerequisites
> are your responsibility.

**Example** — sleep 21:30 → 01:00, then hard shutdown 01:00 → 05:00:

```ini
BSS_SLEEP_START="21:30"
BSS_SLEEP_END="01:00"
BSS_SLEEP_MODE="suspend"
BSS_SLEEP_GRACE=900          # 15 min, generous

BSS_SHUTDOWN_START="01:00"   # hard shutdown takes over here
BSS_SHUTDOWN_END="05:00"
BSS_GRACE_PERIOD_USER=60     # short: "your time is up"
```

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

- **`BSS_SHUTDOWN_START`**: When the hard-shutdown window opens (shipped: `22:15`)

- **`BSS_SHUTDOWN_END`**: When the safe zone begins (shipped: `07:00`)

- **`BSS_GRACE_PERIOD_USER`**: Time to save work before shutdown (shipped: `60` s — kept short because a sleep phase precedes it)

- **`BSS_GRACE_PERIOD_SYSTEM`**: Time to gracefully shutdown before forced power-off (shipped: `180` s / 3 min)

- **`BSS_SLEEP_START` / `BSS_SLEEP_END` / `BSS_SLEEP_MODE` / `BSS_SLEEP_GRACE`**: Sleep phase (shipped: suspend `22:00`→`22:15`). Opt-in — unset START/END/MODE to disable. See [Sleep Phase (optional)](#-sleep-phase-optional).

> [!IMPORTANT]
> Make sure that the time window between `BSS_SHUTDOWN_START` and `BSS_SHUTDOWN_END` is your preferred "Bedtime Zone", otherwise the script may lock you out of your system during unexpected times. Both HHMM (e.g., `2130`) and HH:MM (e.g., `21:30`) time formats are supported.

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
configured windows itself and exits in the safe zone, so changing a window never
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
by hand (`<window-date>T<sleep-start HHMM> <marker> [wake-epoch ...]`), and fake
time and marker with the non-root test overrides:

``` shell
echo "$(date +%F)T2200 old:1 $(( $(date +%s) - 60 ))" > /tmp/sleep.state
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

- `BSS_SLEEP_START` / `BSS_SLEEP_END`: Optional sleep window (HHMM or HH:MM). Must sit strictly before the shutdown window. Unset = sleep phase disabled.

- `BSS_SLEEP_MODE`: Sleep mode — `suspend` | `hibernate` | `hybrid-sleep` | `suspend-then-hibernate`. Required to enable the sleep phase.

- `BSS_SLEEP_GRACE`: Grace period in seconds before sleeping (default: 900 / 15 min). See [Sleep Phase (optional)](#-sleep-phase-optional).

- `BSS_SLEEP_REGRACE`: Grace period in seconds before sleeping **again** in the same window, after a wake or reboot (default: 30). Short on purpose, but long enough for WiFi/Bluetooth to come back up.

- `BSS_WAKE_LIMIT` / `BSS_WAKE_LIMIT_MINUTES`: That many wakes (any source, reboots included) within that many minutes of the same sleep window power the machine off without grace (defaults: `0` = off / 15). Wakes are detected via the kernel's suspend counter (`/sys/power/suspend_stats/success`) plus the boot id, so a failed suspend does not count. Verified with `suspend` only; plain `hibernate` may not update that counter, so wakes might not be counted there.

- `BSS_SHUTDOWN_START`: Time when "Bedtime Zone" begins, in HHMM or HH:MM format (default: 2130 or 21:30)

- `BSS_SHUTDOWN_END`: Time when "Safe Zone" begins, in HHMM or HH:MM format (default: 0500 or 05:00)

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

## Change the "Bedtime Zone"

- Edit `BSS_SHUTDOWN_START` and `BSS_SHUTDOWN_END` in `/etc/bedtime-shutdown.conf`. Both HHMM (e.g., `2130`) and HH:MM (e.g., `21:30`) formats are supported.

- Edit `OnCalendar` in `/etc/systemd/system/bedtime.timer` and reload/restart the timer as shown above.

- *Optional: If PAM time restriction is used, ensure the settings in `/etc/security/time.conf` are appropriate for your new "Bedtime Zone".*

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

If you’re worried you’ll e.g. just reboot the system after shutdown, or quickly tamper with the service/timer/script when the warning pops up, the following PAM (Pluggable Authentication Modules) configuration can help to lock you out of the system during the "Bedtime Zone" and prevent the use of `sudo` or other authentication-requiring actions in or even before that period.

### 1. Set the time restriction

Add a rule near the end of `/etc/security/time.conf` to block user (in this case `youruser`) between 21:00 and 05:00 (9:00 PM to 5:00 AM).

``` shell
sudo tee -a /etc/security/time.conf <<EOF

# -- BEDTIME --
# <service>: <tty>: <user>: <time>

# Prevent user `youruser` from authenticating between 21:00 (9:00 PM) and 05:00 (5:00 AM).
# 30 min before bedtime shutdown (default: 21:30), just in case.
   *; *; youruser; !Al2100-0500

# Prevent user `youruser` from using sudo between 17:00 (5:00 PM) and 05:00 (5:00 AM).
# 4 hours before bedtime shutdown (default: 21:30), to prevent tampering with the script/service/timer.
sudo; *; youruser; !Al1700-0500
EOF
```

In this example we try to prevent your user from authenticating starting 30 min before our 21:30 (9:30 PM) bedtime timer is triggered (see above).

### 2. Enable the PAM module

Edit `/etc/pam.d/common-account` and add the following line near the beginning to enforce these rules:

    account    required    pam_time.so

> [!WARNING]
> Be careful with this! If you are not already logged in, you won’t be able to get back in until 6 AM (or whatever time you set). In doubt keep a root terminal `sudo -i` open before testing this, so you can revert the changes if needed.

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

When `BSS_REARM_ENFORCE_PAM=true`, re-arm writes the `BSS_PAM_BLOCK` rules
**verbatim** into a **managed marker block** at the tail of
`/etc/security/time.conf`:

```
# >>> bedtime-rearm managed >>> DO NOT EDIT BELOW THIS LINE
...
*;    *; <user>; !Al2100-0500
sudo; *; <user>; !Al1900-0500
# <<< bedtime-rearm managed <<<
```

Everything from the begin-marker to EOF is overwritten on each run, so manual
edits below it are reverted. Because **pam_time enforces *all* matching rules
(logical AND)**, an appended deny can never be overridden by an earlier "allow"
line.

`BSS_PAM_BLOCK` is an **array of complete `time.conf` rule lines** — full control
(restrict by tty/service, use logic lists `& |`, add as many rules as you like),
one element per line. `${BSS_USER_NAME}` expands, so the username is not
hardcoded. Format is pam_time's own: `<services>; <ttys>; <users>; <times>`, and
the time range is **two 24-hour `HHMM` values with no colon** (`2100-0500`, *not*
`21:00-05:00`). Re-arm writes lines as-is but **warns and skips** a line that is
clearly malformed (wrong field count, or an `HH:MM` colon in the time) rather than
write a rule that could misparse and lock you out.

Re-arm **verifies** `account required pam_time.so` is active in
`/etc/pam.d/common-account` and refuses to write the block otherwise (it will not
edit `common-account` for you — that is `pam-auth-update` territory; add the line
by hand once, see *Advanced Lock-in (PAM)* above).

> [!WARNING]
> A bad `time.conf` rule can lock you out. Test with `--dry-run` first, and keep a
> `sudo -i` shell open on the first live run. **Recovery:** boot into a grub
> root/rescue shell and delete the managed block (or the offending line) from
> `/etc/security/time.conf`; `chattr -i` it first if immutable.

## 💀 Root-shell terminator (opt-in)

The weakest link is a **pre-opened root shell** (`sudo -s`, or a root shell in
tmux/TTY) left running before the auth cutoff: at bedtime it can `systemctl stop
bedtime.service` / disable the timer with near-zero effort. When
`BSS_KILL_ROOT_SHELLS` is enabled, **every 1-min tick** within
`[BSS_KILL_ROOT_SHELLS_START, BSS_SHUTDOWN_END)` terminates them, independent of
the sleep/shutdown phases:

- `BSS_KILL_ROOT_SHELLS_START="sudo"` (recommended) follows the **active** sudo
  rule: the start of `BSS_PAM_SUDO_DEFAULT`, or of `BSS_PAM_SUDO_EXTENDED` while a
  `bedtime-sudo-extra` grant is active, so root shells live exactly as long as
  sudo does. **Caveat:** only a `!AlHHMM-HHMM` times field is parsed; any other
  form (or `BSS_PAM_SUDO_ENABLE=false`) logs a `WARN` every tick and falls back
  to `BSS_SHUTDOWN_START`.
- A fixed `HHMM` / `HH:MM` ignores sudo grants; unset falls back to
  `BSS_SHUTDOWN_START`.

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
in the shutdown window with `--dry-run -vv` — confirm it lists that shell and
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
sudo still works, or from a rescue shell). Configured by the `BSS_TAMPER_*`
settings; unset = off, and an invalid setting counts as off (it never locks you
out). Skipped on the server hosts above.

| Action | Inside the window | Outside the window |
| ------ | ----------------- | ------------------ |
| `uninstall.sh` | refused (rescue/emergency mode too) | cooling-off, then typing challenge |
| `bedtime-unlock` | refused | typing challenge |
| `install.sh` redeploy | refused | allowed |
| lock / re-arm | never gated — they only strengthen | |

- **Cooling-off:** the first `uninstall.sh` run only files a request
  (`/var/lib/bedtime-shutdown/uninstall-request`). A later run between
  `BSS_TAMPER_UNINSTALL_DELAY_H` (24) and `BSS_TAMPER_REQUEST_EXPIRY_H` (72)
  hours after it may proceed. `uninstall.sh --cancel` withdraws it.
- **Typing challenge:** random text (`words` or `chars`, up to 1000 chars),
  typed over a dim reference: green = right, red = wrong. Backspace fixes typos,
  Enter only works once everything is correct, Ctrl-C aborts. Pasting is ignored
  (bracketed paste, or a burst of queued keys). Optionally,
  `BSS_TAMPER_CHALLENGE_MAX_ERRORS_PCT` swaps in a new text after too many typos.
- **Validation:** the window must leave at least 60 min/day unprotected, and the
  expiry must be ≥ delay + 24 h, so an uninstall slot always exists. `install.sh`
  asks for a typed confirmation before deploying a config that breaks this.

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
allowances — **one grant per day, N grants per week** — not minute budgets. The
shared week is defined by `BSS_ALLOWANCE_RESET_DOW` + `BSS_ALLOWANCE_RESET_TIME`
(a morning reset, so a late-night grant counts for that evening).

How a grant flows: you run a user command (**no sudo** — you ask when sudo may
already be blocked), it previews the effect + remaining budget and, on
confirmation, drops a request marker in `~/.local/state/bedtime/`. The root
bedtime tick (every minute) validates it against the **root-owned ledger**
(`/var/lib/bedtime-shutdown/allowance.ledger`, so the limits can't be faked),
applies it, and publishes a status snapshot (`/run/bedtime-shutdown/status`) the
command reads. So a grant takes effect **within ~1 min**, not instantly.

## Sudo extension — `bedtime-sudo-extra`

Pushes the sudo cutoff later for the rest of **today** by swapping the managed
sudo rule from `BSS_PAM_SUDO_DEFAULT` to `BSS_PAM_SUDO_EXTENDED` (no time math —
just which verbatim line is written). Config:

```bash
BSS_PAM_SUDO_ENABLE=true
BSS_PAM_SUDO_DEFAULT="sudo; *; ${BSS_USER_NAME}; !Al1900-0500"   # normal cutoff 19:00
BSS_PAM_SUDO_EXTENDED="sudo; *; ${BSS_USER_NAME}; !Al2000-0500"  # granted cutoff 20:00
BSS_PAM_SUDO_WEEKLY_MAX=3
```

```shell
bedtime-sudo-extra        # preview (extended rule + local time + budget), confirm, request
bedtime-sudo-extra -s     # show status only
bedtime-sudo-extra -y     # skip the confirmation prompt
```

The preview shows the extended rule and the current time so you can sanity-check
the window before confirming (e.g. if it's already past the extended start,
there's nothing to gain). The grant reverts to `DEFAULT` automatically at the
next allowance-day. With `BSS_KILL_ROOT_SHELLS_START="sudo"` the root-shell
terminator moves with the grant (see above); with a fixed start it still kills
pre-opened root shells at the default cutoff. `bedtime-sudo-extra` is a user command deployed by
`dotfiles-link` (it needs no root); the rest deploys with `install.sh`.

## Bedtime extension — `bedtime-extra`

Postpones tonight's **sleep + hard-shutdown** by a **fixed delta** (no per-night
fiddling — you decide whether a whole extra hour is worth it). `BSS_SHUTDOWN_END`
(the safe-zone start) is unchanged. Config:

```bash
BSS_EXTEND_ENABLE=true
BSS_EXTEND_DELTA="1:00"     # fixed postponement (H:MM or minutes), 30-min multiple
BSS_EXTEND_WEEKLY_MAX=3
```

```shell
bedtime-extra        # preview base->projected windows + budget, confirm, request
bedtime-extra -s     # status only
```

Rules: it must be requested **before** the window opens — the tick rejects it
once you're already in the sleep/shutdown window (a static postponement, not a
mid-shutdown reprieve), so there's no "reboot and extend to keep going". It does
**not** touch PAM — the 21:00 auth block stays put, so a late idle-lock still
locks you out (by design). The shift reverts at the next allowance-day. The shift
is validated first; a delta that would collapse a window is refused (base windows
stand). `bedtime-extra` deploys via `dotfiles-link`.

# ❓ FAQ

**Q: What about DST (Daylight Saving Time) changes?**

**A:** Both the script and the systemd timer uses local time, so DST changes are handled automatically. This is unless the system time zone is correctly set (e.g. `CET` and **not** `UTC`). You can use `timedatectl` to check or change the time zone. But in the end this is not a critical application, so a one-hour shift in shutdown time during DST transitions should not be a big deal. The important part is, that the script will still be executed and not skipped.

**Q: Can I run the script in dry-run mode without sudo?**

**A:** Yes! As long as the configuration file is readable by your user, you can run the script in `--dry-run` mode without sudo. This is helpful for testing and development. Some features like `wall` broadcasts and GUI notifications to other users may fail, but this is expected and safe for testing.

**Q: How do I debug issues with the script?**

**A:** Use the verbosity options: - `-v` for verbose mode (shows commands before expansion) - `-v -v` for debug mode (shows full command execution with expansions and debug log messages) - Add `--logfile /tmp/bedtime-debug.log` to save output to a file for review
