---
title: Unattended upgrades — boot-time updates, held GPU driver and kernel
hosts: [motoko, saito]
status: workaround
tags: [apt, upgrades, systemd, boot, nvidia, kernel]
updated: 2027-01-01
automated_by: setup/modules/06-unattended-upgrades.sh
---

# Unattended upgrades

**Automated:** only the NVIDIA/kernel hold below (`system-setup
06-unattended-upgrades`, desktops with an NVIDIA driver). Whether upgrades run
at all stays manual: it is a preference, and the right answer differs per
machine.

## NVIDIA driver and kernel are held back (desktops)

An NVIDIA update replaces the user-space libraries at once, but the old kernel
module stays loaded until a reboot. Until then no new process can use the GPU
(`Driver/library version mismatch`): CUDA fails, and so does starting sway.
Motoko is rarely rebooted, so an unattended driver update on 2027-01-01 broke
it unnoticed.

`/etc/apt/apt.conf.d/51unattended-upgrades-hold-gpu` therefore adds these to
`Unattended-Upgrade::Package-Blacklist`:

- **NVIDIA packages**, the cause.
- **Kernel packages**, because `linux-modules-nvidia-*` needs the matching driver
  version. With only the driver held, a new kernel could arrive without its
  NVIDIA module and boot without the GPU. A kernel does nothing before a reboot
  anyway, so holding it costs little.

Decisions:

- **Blacklist, not `apt-mark hold`**: `pkgu` still upgrades everything.
- **No forced upgrade after N days**: without a reboot it would cause exactly this
  failure, and desktops cannot reboot unattended (LUKS). The login message
  escalates instead.
- **Cost**: NVIDIA driver security fixes wait for a manual `pkgu` and reboot.

The startup message (`_cb_motd_*` in `home/.zshrc`) shows, in every interactive
shell:

| Message | Level |
| ------- | ----- |
| Loaded NVIDIA module differs from the installed libraries | red |
| Held updates, with the days since first seen | yellow, red after 7 days |
| Other pending security updates | red |
| Reboot required | yellow, red after 3 days |

The NVIDIA check is separate because the driver packages do not set
`/run/reboot-required`. Held packages are found by applying the blacklist to a
simulated upgrade, cached in `~/.cache/cb-motd/` until apt's state changes.
Turn the alerts off with `CB_MOTD_ALERTS=0`.

## The problem

By default, apt applies certain updates *on boot* (offline, pre-downloaded).
That delays boot **and then shuts the machine down again**, which is
infuriating when you sat down to use it.

## Options

**1. Disable entirely** — simplest, and defensible on a desktop you update by hand:

```shell
sudo systemctl disable --now unattended-upgrades
```

```shell
# /etc/apt/apt.conf.d/20auto-upgrades  (defaults: both "1")
APT::Periodic::Enable "0";
APT::Periodic::Unattended-Upgrade "0";
```

**2. Restrict to security only** — edit `/etc/apt/apt.conf.d/50unattended-upgrades`
and trim `Unattended-Upgrade::Allowed-Origins` to just:

```
"${distro_id}:${distro_codename}";
"${distro_id}:${distro_codename}-security";
```

Test whether this actually changes anything for you — in practice it may not.

**3. Delegate to GNOME Software** — needed anyway for snap and flatpak, since
`unattended-upgrades` only handles apt. But apt is the one that carries the
security updates that matter most, so this trades away the important half.

**4. Manual** — with a cached "updates available" hint in the zsh prompt. Still
requires handling snap/flatpak separately.

Currently (verified 2026-11-08): **enabled on all hosts**, motoko included;
the boot-time nuisance is no longer the deciding factor. The per-source policy
is in [TODO §7](../TODO.md).

## Idea: fold upgrades into bedtime-shutdown

The [bedtime-shutdown](../../system-scripts/bedtime-shutdown/) script force-shuts
the machine anyway — an obvious place to run pending upgrades first:

```shell
command -v unattended-upgrade >/dev/null && sudo unattended-upgrade
```

Two constraints if this is ever built: it must not *interrupt* an in-flight
upgrade, and it must not become a loophole that keeps the machine usable past
bedtime (which would defeat the script's entire purpose). Not implemented.

## needrestart

After a library upgrade, services keep running against the old, deleted `.so`.
`needrestart` finds them:

```shell
sudo apt-get install -y needrestart
sudo needrestart -m u -r i     # not yet fully verified
```

In [`setup/packages/server.list`](../../setup/packages/server.list) — it matters
far more on a long-uptime server than on a desktop that reboots weekly.

## GNOME Software knobs

```shell
gsettings list-recursively org.gnome.software

# defaults are true
gsettings set org.gnome.software download-updates false
gsettings set org.gnome.software download-updates-notify false
```
