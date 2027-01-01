---
title: Tailscale — tailnet client and Trayscale applet
hosts: [motoko, puppet, saito, 11001001]
status: resolved
tags: [tailscale, vpn, wireguard, nordvpn, firewall, flatpak, desktop]
updated: 2027-01-01
automated_by: setup/modules/35-tailscale.sh
---

# Tailscale

**Automated:** `system-setup 35-tailscale` (client) and `system-setup 20-flatpak`
(the Trayscale tray applet, `dev.deedles.Trayscale` in
`setup/packages/flatpak-desktop.list`).

## Install

The module runs the official installer
(<https://tailscale.com/docs/install/linux>):

```bash
curl -fsSL https://tailscale.com/install.sh | sh
```

It adds Tailscale's own apt repo and installs the `tailscale` package, so from
then on apt handles updates. The module skips the installer if the `tailscale`
command already exists. Profiles: `desktop` and `server` (the Netdata streaming
in [monitoring.md](monitoring.md) runs over the tailnet).

## Trayscale needs an operator (manual, single-user desktops only)

```bash
sudo tailscale set --operator="$USER"
tailscale get operator    # verify (needs a recent client; older ones lack `get`)
```

Without it, Trayscale can show status but any toggle fails with "access
denied": tailscaled only takes changes from root or the operator user.
Trayscale itself shows a popup with this exact command.

**Deliberately not automated.** The operator can change the host's network
settings (routes, exit node, `tailscale down`) without sudo. On a single-user
desktop or notebook that user can sudo anyway, so nothing is lost. On a server
it is a needless privilege.

| Host | Operator |
| ---- | -------- |
| puppet, motoko (desktop/notebook) | set |
| saito (local server) | not set, leave it so |
| 11001001 (vserver) | not set, never |

On desktop hosts where no operator is set, the module prints the command as a
hint.

Sway starts the applet via `sway-run-after-waybar` (see [sway.md](sway.md)).

## Manual: joining the tailnet

Stays manual — it needs a browser login:

```bash
sudo tailscale up
```

The module prints a warning until the host has joined.

## NordVPN and Tailscale in parallel

Both work at the same time as long as NordVPN's own firewall is off:

```bash
nordvpn set firewall disabled
nordvpn settings | grep -i firewall    # verify
```

**It is on by default** (checked in the 6.2.1 source), so expect the problem on
a fresh install, and probably after `nordvpn set defaults`.

| Host | NordVPN | NordVPN firewall |
| ---- | ------- | ---------------- |
| puppet | installed | off since 2027-01-01 |
| motoko | installed | off (since long before that) |
| saito | uninstalled 2026-11-21, for a different reason (see below) | n/a |

### Symptoms with the firewall on (puppet, NordVPN 6.2.1)

- HTTPS and ping to tailnet addresses time out; MagicDNS names don't resolve.
- `tailscale status` lists the local host as `offline`, with the health warning
  "hasn't received a network map from the coordination server".
- Misleading: peers on the same LAN still look online, and `tailscale ping`
  answers. That only proves the WireGuard transport, which NordVPN's LAN
  discovery lets through.

### Cause: filtering, not routing

`ip route get <tailnet-ip>` correctly says `tailscale0` even while it is broken:
Tailscale's rule (5270, table 52) comes before NordVPN's (32765, table 205).
But NordVPN's nftables table has a default-drop policy and only accepts its own
tunnel, its own fwmark, loopback and the allowlist. That drops the traffic on
`tailscale0` as well as tailscaled's own connections to the internet.
(Read from the source and consistent with the tests; the live ruleset was not
dumped.)

### What turning it off costs

- The kill switch is unavailable; it requires the NordVPN firewall.
- Programs that bind to the physical interface are no longer blocked.
- ufw is separate and keeps filtering, including on `nordlynx`. It does **not**
  filter the tailnet: by default Tailscale accepts everything on `tailscale0`
  ahead of ufw. Restrict that in the tailnet's access rules.

### If the firewall must stay on (untested)

Allowlist the tailnet, tailscaled's port and Tailscale's
[published ranges](https://tailscale.com/docs/reference/faq/firewall-ports)
(coordination and log servers):

```bash
nordvpn allowlist add subnet 100.64.0.0/10
nordvpn allowlist add port 41641 protocol UDP
nordvpn allowlist add subnet 192.200.0.0/24
nordvpn allowlist add subnet 199.165.136.0/24
```

The DERP relays stay blocked, so peers without a direct path may remain
unreachable. Allowlisting port 443 does not help: NordVPN matches the *source*
port of outgoing traffic.

### Not the same problem: inbound connections on saito

There, replies to port-forwarded connections left through the VPN tunnel. That
one *is* routing; see [vserver-migration.md](vserver-migration.md).

**Manual on purpose:** whether to give up the kill switch is a per-host choice,
so no `setup/` module changes this setting.
