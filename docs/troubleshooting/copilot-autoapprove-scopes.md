---
title: Copilot terminal auto-approve rules that do not apply (workspace scope, WSL remote)
hosts: [wsl-work]
status: open
revisit: 2026-12
tags: [copilot, vscode, wsl, permissions, autoapprove]
updated: 2026-12-02
---

# Copilot terminal auto-approve rules that do not apply

Journal, append-only. Goal at the time: make `chat.tools.terminal.autoApprove`
rules effective for Copilot agent sessions in VS Code (Windows client, WSL
`vscode-server`). Overview of the wider topic:
[agent-permissions.md](../setup/agent-permissions.md).

## What was tried, what happened

### 1. Workspace-level rules in `.vscode/settings.json` (did not help, reverted)

Added `chat.tools.terminal.autoApprove` (`sway-start`, `swaymsg`, `findmnt`,
`shellcheck`, `system-setup`, `mountpoint`, ...) to the repo's
`.vscode/settings.json`, committed as `ab56ad0`.

- The VS Code approvals doc says rules for Copilot sessions on your machine go
  in **User** settings, *not* Workspace settings. Only the deprecated Local
  harness reads workspace rules.
- Reverted. It could not be confirmed empirically (see 2: even User rules were
  not honored in that session), so this rests on the docs alone.
- **Do not repeat:** a workspace `autoApprove` block looks harmless but is at
  best inert for the Copilot harness, and it publishes the rule list in a
  public repo. There is currently no project-scoped terminal rule for the
  Copilot shell in VS Code.

### 2. Windows User rules inside a WSL-hosted session (probably not applied)

Test, 2026-12-02, "Manual permissions", Windows User settings contained
`"mkdir": true`:

- `mkdir /tmp/x && echo created; ls -ld /tmp/x` still raised an approval prompt.
- Caveat: compound command, and the prompt text was not inspected for which part
  triggered it. `echo` and `ls` need no rule, so `mkdir` is the likely cause.
- `rmdir /tmp/x` (no rule) prompted too, as expected.
- The docs say local User rules apply to the *local* Agent Host and are not
  copied to remote Agent Hosts. A Remote-WSL window evidently behaves like a
  remote host for this purpose. Proven only by the one test above.
- **Untested idea:** the WSL-side machine settings file
  (`~/.vscode-server/data/Machine/settings.json`). Test with a harmless rule
  such as `"mkdir": true` there and the same `mkdir` probe.

### 3. "Always Allow" does not write `settings.json`

The approval dropdown offers (labels as shown):

| Label | Meaning |
| ----- | ------- |
| ``Allow `cmd ...` in this Session`` | prefix rule, this session only |
| `Allow Exact Command in this Session` | that exact line, this session only |
| ``Always Allow `cmd ...` `` | prefix rule, persisted |
| `Always Allow Exact Command` | exact line, persisted |

"Always" persists in the **Agent Host** (the WSL side in a remote window), not
in `settings.json`. Per the docs, approvals saved on a remote host cannot be
removed from the local picker. Review with *Chat: Manage Tool Approval*.
**Prefer "in this Session"**, and put anything permanent into User settings by
hand.

## Cleanup done (2026-12-02)

Removed overly broad rules from the Windows User settings: `lsldap`,
`npm install`, `npm start`, `pip`, `python`, `cmd.exe`, `awk`, `cp`,
`command`, `env`. Reasons: arbitrary code execution (`python`, `awk`, `env`,
`command`, `cmd.exe`), package installs and lifecycle scripts (`pip`,
`npm install`, `npm start`), file overwrite (`cp`), and personal data (`lsldap`).
Narrow replacements (read-only `npm`/`pip` subcommands) are an open item.

## Open

- Does a rule in the WSL-side machine settings file apply? (Idea in 2.)
- Whether the Copilot CLI, desktop app and IDE plugins share any of this: they
  do not appear to; see [agent-permissions.md](../setup/agent-permissions.md).
