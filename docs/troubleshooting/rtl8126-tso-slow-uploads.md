---
title: Slow uploads over the direct 2.5 GbE link (RTL8126 TSO, motoko)
hosts: [motoko, saito]
status: workaround
tags: [network, ethernet, r8169, rtl8126, tso, offload, nfs, ufw, kernel, xnview]
updated: 2026-12-27
automated_by: setup/modules/59-ethernet-tso.sh
revisit: 2027-02-28
---

# Slow uploads over the direct 2.5 GbE link

**Verdict: workaround.** With TCP segmentation offload (TSO) turned off on
motoko's `enp7s0`, uploads are fast again. Why TSO produced oversized frames
is unconfirmed (driver or kernel regression, either host).

## Setup

- motoko `enp7s0` (10.0.24.10): Realtek RTL8126 (`10ec:8126`), `r8169`,
  kernel `7.3.0-15` (installed 2026-12-08).
- saito `enp1s0` (10.0.24.2): `r8169`, kernel `7.0.0-48` (booted 2026-12-11),
  UFW, NFS v4.2 exports (`async`).
- 2500 Mb/s full duplex and MTU 1500 on both ends.

## Symptom (noticed 2026-12-27)

- XnView MP froze for seconds on every rating (it rewrites JPEG/PNG over
  NFS); bigger files froze longer.
- Over NFS, writes took 1.68 s on average and reads 3.6 ms. A `dd` of
  2 MiB with fsync took 5.7 s; the same write locally on saito took 0.21 s.
- Over ssh, 64 MiB saito→motoko took 0.84 s, while motoko→saito timed out
  at 60 s. 1 MiB motoko→saito took 3.0–5.3 s.

## Evidence

- saito's kernel log has `[UFW BLOCK]` lines for packets from 10.0.24.10
  with `LEN=` 1724–5844, all above the MTU. Most go to DPT=2049 (NFS); some
  go to 22 and 32400.
- None appear before 2026-12-11 and about 1200 after it (per day:
  Dec 14 85, Dec 15 429, Dec 16 595, Dec 19 130).
- motoko NFS stats: 8 TCP retransmits; `ip -s link`: 1 TX drop.

## Tried

| Change | Result |
| ------ | ------ |
| `ethtool -K enp1s0 gro off` on saito (receiver merging?) | no change: oversized packets still logged, 1 MiB still 3–5 s; reverted |
| `ethtool -K enp7s0 tso off` on motoko | **fixed**: 1 MiB in 0.54 s, XnView ratings fast |

GRO off on the receiver changed nothing, so the frames left motoko
oversized. TSO off fixed it, so TSO on the RTL8126 is the trigger.

Both kernels changed in the same week, so which one regressed is open. It
could be the sender's driver, or saito now passes (and UFW drops) frames it
used to discard earlier.

## Workaround

`setup/modules/59-ethernet-tso.sh` finds every RTL8126 NIC bound to
`r8169`. For each one it:

- sets `ethtool.feature-tso off` in the NetworkManager profiles for that
  interface, so it survives reboots and link flaps;
- turns TSO off on the running link.

Check:

```sh
nmcli -g ethtool.feature-tso connection show enp7s0   # off
ethtool -k enp7s0 | grep tcp-segmentation-offload     # off
```

## Revisit (after a kernel update on either host)

1. On motoko: `sudo ethtool -K enp7s0 tso on`.
2. Run `time (head -c 1M /dev/zero | ssh saito 'cat >/dev/null')`. Well
   under 1 s means fixed.
3. On saito: `sudo journalctl -k --since -10min -g 'UFW BLOCK.*SRC=10.0.24.10'`
   should show nothing.
4. If either check fails: `sudo ethtool -K enp7s0 tso off`. If both pass,
   remove the module and its NM setting
   (`sudo nmcli connection modify enp7s0 ethtool.feature-tso ignore`).
