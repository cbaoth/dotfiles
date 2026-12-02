---
title: Agent permissions — Claude Code vs GitHub Copilot (handover, decisions open)
hosts: [all]
status: open
revisit: 2026-12
tags: [claude, copilot, vscode, permissions, autoapprove, handover]
updated: 2026-12-02
---

# Agent permissions: Claude Code vs GitHub Copilot

**Handover.** Research result and option analysis; nothing here is implemented
yet and **every decision is still open** (see *Decisions*). Written 2026-12-02 on
the work host, based on current VS Code, Copilot CLI and GitHub docs. Items
marked *unverified* were not tested. Dead ends and test results:
[../troubleshooting/copilot-autoapprove-scopes.md](../troubleshooting/copilot-autoapprove-scopes.md).

## Goal and constraints

- Personal: Claude Code. Work: GitHub Copilot only (enterprise account), in
  VS Code (Windows client + WSL), possibly the Copilot CLI and desktop app, later
  maybe IntelliJ/Eclipse.
- Want centrally defined, ideally synced rules, with Claude's `ask` guards
  (`Bash(* --force*)`, `Bash(git * --delete*)`) not silently lost on the Copilot
  side. Project-specific rules belong to the project, user-level rules cover only
  commonly used, uncritical commands.
- Work host: `~/notes` is not cloned there, so this lives in the public repo.

## How the tools differ

| | Claude Code | Copilot in VS Code | Copilot CLI |
| - | - | - | - |
| Rule files | `~/.claude/settings.json`, `.claude/settings*.json` (user, project, local) | **User** `settings.json` only (`chat.tools.terminal.autoApprove`) | session flags; saved approvals in `~/.copilot/permissions-config.json` per git root; `allowedUrls`/`deniedUrls` in `~/.copilot/settings.json` |
| Decisions | allow / ask / deny | `true` (auto), `false` (ask); **no deny** | `--allow-tool`, `--deny-tool` (session only) |
| Winner | deny > ask > allow | org policy, then runtime (read-only/sandboxed), then explicit `false` beats `true` and saved approvals, then built-in defaults | deny beats everything, even `--allow-all` and saved approvals |
| Patterns | `*` only as suffix | plain key = prefix; `"/regex/"` anywhere; `matchCommandLine` | `shell(git:*)` stem, `shell(git push)` exact |
| Project scope | yes | **no** (workspace settings ignored by the Copilot shell) | per git root (saved approvals) |
| Shared with other clients | most Claude tools | no | no |

Other facts:

- **No central Copilot permission file.** VS Code, CLI, desktop app and JetBrains
  each keep their own. JetBrains has its own *Auto Approve* settings
  (Settings > GitHub Copilot > Chat); the desktop app was not researched.
- **Modes (VS Code and CLI):** Manual (default), Assisted (a model reviews
  requests), Allow all. VS Code: `chat.defaultConfiguration.approvals`
  (`manual` | `assisted` | `allowAll`) and `chat.permissions.assisted.instructions`
  (prose guidance for the reviewer). CLI: `defaultPermissionMode`,
  `/permissions`. The org can restrict levels.
- **Sandbox** (`chat.agent.sandbox.enabled`, `fileSystem.userConfiguredPaths`
  with `deniedPaths`): sandboxed commands run without a prompt, and paths such
  as `/srv`, `/mnt`, `/media` could be denied. *Unverified* on WSL.
- **Copilot CLI managed settings** (MDM/file based) use a Claude-like syntax
  (`permissions.deny/ask/allow`, `Shell(git push *)`), but are an admin
  mechanism. *Unverified:* the Linux file path; not usable under an enterprise
  policy.
- **URL rules:** VS Code `chat.tools.urls.autoApprove` (`*` patterns,
  `approveRequest` / `approveResponse` separately). An entry for
  `https://github.com` does *not* cover subdomains; use `https://*.github.com`.
- Remote/WSL: local User rules do not appear to reach a WSL-hosted agent
  session (see the troubleshooting note).

## Translating Claude rules

- `Bash(x *)` becomes the key `"x"` (prefix match, true).
- Each Claude `ask` guard becomes a `false` regex, e.g.
  `"/ --(force|hard|delete|remove|kill|drop|flush|truncate)\\b/": {"approve": false, "matchCommandLine": true}`.
  Because `false` beats `true`, guards keep working, and regex can match mid-line
  (`git -C X diff`), which Claude cannot.
- Compound commands are split and each part is checked separately.
- Claude `deny` (`sudo`, `su`) has no equivalent: the best VS Code can do is
  `false` (prompt). In the CLI, `--deny-tool` is a real block.
- **Do not export blindly.** These Claude allows are only acceptable because of
  Claude-side guards or because they are read-only; they run arbitrary code or
  change files: `python -c`, `awk`, `sed *`, `env`, `source`/`.`, `uv run`,
  `npm run`, `docker *`, `conda *`, `nix run/build/develop`, `find *`, `tar *`,
  `ffmpeg *`, `mpv *`, `ln -s *`, and `git checkout/restore/rebase/branch *`.
  Export a conservative read-only subset instead.

## Options

**A. How rules get from one tool to another**

1. *Maintain by hand, no coupling.* No effort, no translation risk. Drifts; the
   Claude allow list has about 450 entries. Fallback only.
2. *Generate 1:1 from `home/.claude/settings.json`.* One source, but unsafe:
   Copilot has no deny and many allows are only safe because of the `ask`
   guards. Not recommended.
3. *Curated Copilot allow list in the repo plus a generated guard list.* Small
   hand-maintained read-only allow list, guards generated from Claude's `ask`
   patterns as `false` regex entries. Safe and explicit; two lists to keep, and
   the translator needs tests. **Recommended.** A check script could warn when
   the lists diverge.
4. *How the result reaches VS Code:* (a) print a fragment to paste into User
   settings (safe, one manual step; **recommended**, with a marker block);
   (b) patch the key directly (the Windows file is writable from WSL, but it
   overwrites the user's own entries/comments, is fragile for JSONC, and the
   work and private settings must never share a file).
5. *Copilot CLI: wrapper/alias with flags.* `--deny-tool` is a hard block
   (`sudo`, `su`, `git push --force`, ...). Session-only, long command line,
   different syntax. Worth it for the deny list; fine at work as long as no
   forbidden allow-all flag is used.
6. *Copilot CLI managed settings.* Near 1:1 import of Claude rules, but needs
   root, *unverified* path, unmatched requests default to `ask` once any list is
   set, and it clashes with an enterprise policy. Private host only, after
   checking.

**B. Levers beyond command lists**

1. *Permission level.* Assisted plus `chat.permissions.assisted.instructions`
   ("always ask for force/delete flags, rm -r, ssh, ...") needs little rule
   maintenance and expresses guards in prose. Not deterministic; commands are
   sent to a model for review (check the work policy); the org may block it.
   Try privately first. *Allow all* and `chat.tools.global.autoApprove` are not
   recommended outside a throwaway environment.
2. *Sandbox.* Protects by file access instead of command pattern, replacing
   Claude's `Read`/`Edit` asks on the mounts. Worth an experiment; *unverified*
   on WSL, and the org may mandate settings.
3. *URL rules (best candidate for central definition).* One domain list in the
   repo, generated into: VS Code `chat.tools.urls.autoApprove`, CLI
   `allowedUrls`/`deniedUrls` (`copilot config allowedUrls <domain>`), Claude
   `WebFetch(domain:...)`. Caution for `*.github.io` and `githubusercontent.com`:
   untrusted content, so prefer `approveRequest: true, approveResponse: false`
   there. **Recommended.**

**C. Project scope**

- VS Code: none for the Copilot shell; AHK-style project commands cannot be
  limited to a directory (only the command line is matched, not the cwd). Use
  "Allow in this Session" for them.
- CLI: `permissions-config.json` per git root (saved approvals, not committable).
- Dotfiles-specific commands (`system-setup`, `sway*`) only work as User rules,
  which widens the surface; a blanket `swaymsg` allows `swaymsg exec ...`, a
  blanket `systemctl` allows state changes. Prefer precise rules, e.g.
  `"/^systemctl (--user )?(status|list-units|list-timers|is-active|is-enabled|cat|show)\\b/": true`
  and `code --list-extensions`.

## Recommended combination

1. A3 with A4(a): conservative User allow list plus generated `false` guards,
   as a fragment.
2. B3: one domain list, three outputs.
3. A5: CLI wrapper with at least the hard denies.
4. B1 and B2 on a private host first; at work only after checking the policy.

## Decisions (open)

- [ ] Keep the curated Copilot list in the repo? Where (`tools/` or
      `docs/reference/`)?
- [ ] Build the CLI wrapper with hard denies (A5)?
- [ ] Start with the domain list generator (B3)?
- [ ] Test Assisted permissions (B1) and the sandbox on WSL (B2) when policy
      allows.
- [ ] Test whether the WSL-side machine settings file applies (see the
      troubleshooting note).
- [ ] Narrow replacements for removed rules (read-only `npm`/`pip` subcommands,
      precise `systemctl` / `code` rules).
- [ ] IntelliJ/Eclipse and the Copilot desktop app: look at them once they are in
      use; nothing researched yet.
