---
title: scrcpy (official static release, desktops)
hosts: [motoko, puppet]
status: resolved
tags: [scrcpy, android, adb]
updated: 2027-01-01
automated_by: setup/modules/43-scrcpy.sh
---

# scrcpy (official static release, desktops)

**Automated:** `system-setup 43-scrcpy` (desktop profile). Update with
`SCRCPY_UPDATE=1 system-setup 43-scrcpy`.

- Install: `~/.local/opt/scrcpy/`, linked to `~/.local/bin/scrcpy` (no root).
- Use: `scrcpy-connect [device_ip]` (ADB over Wi-Fi), or `hyper-m` in sway.

## Why this way

Options from upstream's
[Linux guide](https://github.com/Genymobile/scrcpy/blob/master/doc/linux.md):

- **Static release tarball** (chosen): current version, checksummed, no build
  dependencies, no root. Bundles `scrcpy-server` and `adb`.
- `install_release.sh`: builds from source; needs a clone, a set of `-dev`
  packages and `sudo ninja install`.
- apt / snap: upstream marks both as obsolete.

## Removing an older hand-installed copy

The module only warns if another `scrcpy` is on PATH; it never removes one.
Check where it comes from (`ls -l "$(which scrcpy)"`). A source build done by
`install_release.sh` is removed with `sudo ninja -Cbuild-auto uninstall` from
the clone.
