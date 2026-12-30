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
- Nerd Font: the module puts FiraMono into `~/.termux/font.ttf` if there is
  none. Without it, prompt icons show up as CJK characters.
- `/bin` is Android's `/system/bin`, so `.common_env` puts `$PREFIX/bin` ahead
  of it. The other order runs Android's `am` and toybox tools
  (`cannot open /bin/am: Operation not permitted`).
- Starship has no battery module here; `.zshrc` strips it from a generated
  copy of `starship.toml`.
- Starship comes from the Termux package: the GitHub release binary fails with
  `unexpected e_type: 2`.
- First device run (2026-12-28, Galaxy tablet, Android 13 kernel): setup and
  linking worked. `rmlint` was reported as not available in apt (cause open).
- A pre-existing `~/.gitconfig` is moved to
  `~/.local/state/dotfiles-link/backups/`; put what you still need into
  `~/.gitconfig.local`.
