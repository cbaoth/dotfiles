---
title: Reboot hangs in POST at code 10 (motoko)
hosts: [motoko]
status: open
tags: [am5, bios, memory, ddr5, expo, boot, reboot, msi, wifi]
updated: 2026-12-09
---

# Reboot hangs in POST at code 10

**Open.** A full power drain recovers it. Cause unknown.

Different from [POST 0d after a BIOS change](am5-boot-hang-memory-training.md):
this one happens on an ordinary `reboot`, with no setting changed.

## Symptom (from memory, before 2026-12-05)

- Happens regularly after the `reboot` command, possibly every time. The
  segment display stays at `10`.
- Forcing power off usually leads to "BIOS has been reset to default": load the
  saved profile, adjust some settings by hand, sometimes over several attempts.
- Linux then very likely lacks the Wi-Fi card. Another reboot or reset rarely or
  never helps; only cutting standby power does.
- `poweroff`, holding the power button or switching off the PSU seem to trigger
  it less or not at all. `reboot` is also used more often, so this is a weak
  comparison.
- Memory Context Restore: disabled (boot can take minutes), cached for many days
  and Auto were all tried about a month earlier. None made a clear difference.
  Auto since then, as far as remembered.

## What the code means

In the AMI code tables of other MSI and ASRock boards, `10` is "PEI core
started", the early stage that leads into memory init. The table for this board
has not been checked.

## Episodes

### Late November 2026 (on or before 2026-11-23, from memory)

- Several reboots needed, including "BIOS reset to default".
- Several attempts at reloading a saved profile, with EXPO on and off and
  different memory training settings, until it booted.
- EXPO and memory training cache ended up, very likely, as they were before.
  What finally made it boot is unknown (another power cycle, or a successful
  boot on other values before restoring them).
- BIOS settings may have been changed while recovering.

**Odd profile behaviour:** after loading a profile, the change list on "save and
exit" showed only a fraction of the settings originally changed. Profiles had
restored custom fan curves in the past. Unchecked or not remembered: whether
unlisted settings still held non-default values.

Possible explanations, none verified:

- The list compares against the values currently stored, so a setting that
  already matches the profile is not listed. Then the "reset" was only partial,
  for example limited to memory and overclocking settings.
- The profile stores only part of the settings.

### 2026-12-05

- 12 days uptime with nightly suspend, then `reboot`.
- Stuck at `10` for 10 minutes or more.
- Recovery on the first try: PSU off, power button held ~10 s, waited at least
  60 s, power on. Booted normally into Linux.
- Wi-Fi present afterwards (`lspci -nn | grep -i 17cb`), see
  [ath12k](ath12k-resume-failure.md).
- BIOS 1.AA7 (last inventory). Logs of the shutdown not examined.

The drain was done **before** any forced restart without it. That may be why
this episode went without the usual BIOS reset and missing Wi-Fi (one sample).

### 2026-12-09: BIOS 1.AAA

- Flashed 7E49v1AAA (1.AAA, 2026-11-16) with the BIOS flash tool, reading
  the image from the Linux ESP (`/boot/efi`). Sequence: one `reboot` from
  Linux (fine) → BIOS → flash tool (reboots into it, long black screen) →
  flash → boots Windows (first boot after every update picks the Windows SSD;
  FullScreen Logo hides POST, reset button) → configure, save → training →
  GRUB, reset → BIOS again (RAM at 6000, then MCR/Power Down changed), save →
  training → Linux. So only **one** OS `reboot`; the rest were BIOS restarts
  and resets. No hang.
- F12 screenshots (BMP) can only be written to FAT32 partitions (the flash
  tool could read more). Only the first one landed on the Linux ESP (1 GB);
  later ones went to the default target, the Windows ESP (100 MB, nearly
  full), and are 0 bytes. The F12-Enter-Enter dialogs look the same whether
  the save worked or not (error not confirmed). Next time: pick the Linux ESP
  in every dialog, or use a FAT32 stick.
- Settings after the update (screenshots and memory; the full list is in
  `~/notes/systems/motoko/hardware.md`, *BIOS settings*):
  - EXPO Enabled (6000 MT/s, default Auto = 4800).
  - **Memory Context Restore Enabled** (default Auto), with the training
    prompt (5 s timeout before a retrain, max days 30). A deliberate retry,
    against the advice in [am5-boot-hang-memory-training.md](am5-boot-hang-memory-training.md).
  - DRAM Power Down Enable: Auto (default). Briefly set to Disabled, then
    back: an MSI forum comment reported hangs on the second reboot with
    Power Down Disabled plus MCR Enabled.
  - Memory Change Detection: Enabled in an old screenshot; unknown whether
    that was changed or is the default. Left as is.

**If it hangs again on 1.AAA:** MCR Enabled is the first suspect; set it back
to Auto or Disabled before trying EXPO off.

1.AAA changelog (MSI, AGESA PI 1.3.0.1f Patch A): "additional POST codes have
been added to improve visibility into memory training progress". A hang that
still sits on one code (`10`) is then less likely to be slow training; a
changing code is training. Note which.

Web research 2026-12-09 (forum reports, not verified):

- Never MCR Enabled with Power Down **Disabled**: reported as memory
  corruption on reboot, said to be confirmed by AMD on Reddit. Power Down Auto
  as set here is fine; one user on 1.3.0.1f set both explicitly to Enabled, in
  OC settings *and* AMD CBS › UMC Common Options.
- MSI X870E thread (overclock.net): training with MCR enabled often failed on
  **reboot** while sleep and running were fine. Matches this hang.
- One MSI X870E user found 1.3.0.1f Patch A unstable and went back to 1.3.0.1b.
- Level1Techs: MCR amplifies existing training problems rather than causing
  them; test EXPO off and memtest.

Plan (user, 2026-12-09): keep the settings and watch. On a hang also note the
uptime before the reboot: `journalctl --list-boots` (first and last entry of
the previous boot) shows it afterwards, so only method and outcome need
writing down. A repeated-reboot test session is not planned: the hang came
about every other week, mostly after long uptimes with nightly suspend, which a
session of fresh reboots does not reproduce.

Sources: [TechPowerUp, AGESA 1.3.0.1f](https://www.techpowerup.com/forums/threads/agesa-pi-1-3-0-1f-patch-a-updated.355493/),
[TechPowerUp, MCR](https://www.techpowerup.com/forums/threads/am5-boot-times-improve-radically-with-memory-context-restore-enabled.322285/),
[overclock.net MSI X870E](https://www.overclock.net/threads/msi-x870e-x870-meg-mpg-mag-overclocking-discussion-thread.1812293/page-39),
[Level1Techs](https://forum.level1techs.com/t/9950x3d-and-tomahawk-x870e-with-ddr56000-restart-hang-ups-sometimes/228029).

## Recovery

1. PSU rocker off, or smartplug off with the board LEDs dark.
2. Hold the case power button ~10 s, wait at least 60 s.
3. Power on and allow at least 5 minutes for memory training.
4. Only if it hangs with the DRAM or CPU debug LED lit: Clear CMOS (rear I/O).

## Next

- Use `poweroff` plus a fresh start instead of `reboot`, and see whether the
  hang recurs. Chances are rare (about every other week), as the machine is
  mostly suspended.
- ~~Update the BIOS~~: 1.AAA flashed 2026-12-09, see above.
- Only if it hangs on the new BIOS: EXPO off, nothing else changed, for a few
  weeks.
- On recurrence record: POST code, lit debug LEDs, `reboot` or `poweroff`,
  BIOS reset message, Wi-Fi present or not.
- After a "BIOS reset", **before** loading a profile: check a few settings known
  to differ from default (for example boot order, a fan curve, EXPO). This tells
  a full reset from a partial one.
- Screenshot with F12 (FAT32 USB stick plugged in): the reset state of those
  settings, the change list on "save and exit", and EXPO and Memory Context
  Restore for every boot attempt.
