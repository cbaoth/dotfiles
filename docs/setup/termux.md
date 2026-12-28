---
title: Termux (native Android)
hosts: [termux]
status: open
tags: [android, termux, zsh, arm64]
updated: 2026-12-28
automated_by: setup/modules/00-termux-base.sh
---

# Termux (native Android)

For Termux itself, not a distro rootfs inside it (that is `proot`, see
[droiddeck.md](droiddeck.md)). Detected as `IS_ANDROID=true IS_TERMUX=true`
(`home/.common_env`): no `/etc/os-release`, userland under `$PREFIX`.

Install Termux from F-Droid or GitHub; the Play Store build differs. Clone into
the Termux `$HOME`: shared storage (`~/storage`) cannot hold symlinks.

```bash
pkg install git
git clone https://github.com/cbaoth/dotfiles.git ~/dotfiles
~/dotfiles/bin/system-setup --dry-run --profile termux
~/dotfiles/bin/system-setup --profile termux
~/dotfiles/tools/link.sh --profile termux --dry-run -v
echo termux > ~/dotfiles/.link-profile.local
~/dotfiles/tools/link.sh
```

- Packages: `setup/packages/termux.list`. Links: `tools/profiles/termux.list`.
- No sudo, no systemd, no `/tmp` (use `$TMPDIR`). Some functions in
  `lib/functions.sh` still write to `/tmp` and fail here.
- Untested on a device so far: package names were checked against the
  `termux-main` index only.
