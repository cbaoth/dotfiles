---
title: Termux (native Android)
hosts: [termux]
status: resolved
tags: [android, termux, zsh, ssh, arm64]
updated: 2026-12-30
automated_by: setup/modules/00-termux-base.sh
---

# Termux (native Android)

For Termux itself, not a distro rootfs inside it (that is `proot`, see
[droiddeck.md](droiddeck.md)). Detected as `IS_ANDROID=true IS_TERMUX=true`
(`home/.common_env`): no `/etc/os-release`, userland under `$PREFIX`.

Install Termux from F-Droid (or GitHub), never mixing sources. Android warns
that the app was built for an old version ("Unsafe app blocked" -> *Install
anyway*) and F-Droid cannot auto-update it: start updates there by hand.

The Google Play build is a separate fork with its own package repo
(`https://termux.net`, own signing key, fewer packages, no
`termux-change-repo`). Do not point it at the official repo; to switch,
uninstall it (deletes all Termux data) and install from F-Droid.

On a fresh install, restart Termux after the first upgrade:

```bash
termux-change-repo      # pick a mirror group
pkg upgrade             # keep your sources.list if asked
pkg install git
# restart Termux
```

Clone into the Termux `$HOME`: shared storage (`~/storage`) cannot hold symlinks.

```bash
git clone https://github.com/cbaoth/dotfiles.git ~/dotfiles
~/dotfiles/bin/system-setup --dry-run --profile termux
~/dotfiles/bin/system-setup --profile termux
~/dotfiles/tools/link.sh --profile termux --dry-run -v
echo termux > ~/dotfiles/.link-profile.local
~/dotfiles/tools/link.sh
# restart Termux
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
- Verified 2026-12-30 on a Galaxy tablet (F-Droid 0.118.3): setup, linking,
  font and `rmlint` work.
- A pre-existing `~/.gitconfig` is moved to
  `~/.local/state/dotfiles-link/backups/`; put what you still need into
  `~/.gitconfig.local`.

## SSH into Termux

`setup/modules/56-termux-sshd.sh` allows key login only. Adding keys and
starting the server stay manual, so a phone does not listen on every network
it joins.

```bash
mkdir -p ~/.ssh
# keys that may log in; check the list, it is every key of that GitHub account
curl -fsSL https://github.com/cbaoth.keys >> ~/.ssh/authorized_keys
termux-wake-lock        # keep running with the screen off
                        # (confirm the battery optimization prompt)
sshd                    # port 8022; stop with: pkill sshd; termux-wake-unlock
```

From the other machine: `ssh -p 8022 <device>` (the user name is ignored).
`<device>` is the LAN IP or, with the Tailscale Android app installed and
signed in, the device's Tailscale name (works outside the home LAN too).
A `~/.ssh/config` entry on the client saves typing:

```sshconfig
Host <alias>
  HostName <device>
  Port 8022
```

Verified 2026-12-30 with a tablet: key login from a server, `ssh <alias>`.
