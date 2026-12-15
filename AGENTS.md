# Agent Instructions — cbaoth/dotfiles

Personal dotfiles: zsh shell configuration, standalone scripts, and system
configs, deployed into `$HOME` via symlinks.

## Repository Layout

| Path                | Contents                                                            |
| ------------------- | ------------------------------------------------------------------- |
| `bin/`              | Standalone executable scripts (mostly Bash, no file extension)      |
| `lib/`              | Shared shell libraries (sourced; `lib/commons.sh`, `cl::` namespace) |
| `home/`             | Dotfiles mirrored into `$HOME` (e.g. `home/.zshrc` → `~/.zshrc`)    |
| `home/.zsh.d/`      | Zsh config modules (`*.zsh`, sourced)                               |
| `system-scripts/`   | Scripts/units deployed outside `$HOME` (see section below)          |
| `setup/`            | Idempotent system setup modules (`bin/system-setup`; see below)     |
| `tools/`            | Repo tooling, notably the linking system (`tools/link.sh`)          |
| `tests/`            | Tests for `bin/` tools; each file runs by itself (PEP 723, `uv`)    |
| `docs/`             | Human documentation and system notes (see below)                    |

## Critical Workflow: Dotfiles Linking

Files only take effect through symlinks (`home/` → `$HOME/`, flat sync of
`bin/` → `~/bin` and `lib/` → `~/lib`, with stale-link cleanup).

**After creating, renaming, moving, or deleting files in `bin/`, `lib/`, or
`home/`, run the linking script:**

```bash
dotfiles-link              # apply (shell function; fallback: ./tools/link.sh)
dotfiles-link --dry-run    # preview changes
dotfiles-link -vv          # verbose/debug output
```

- New file missing in `$HOME`, or changes don't take effect? Verify the
  symlink (`ls -l ~/bin/<script>`), then run `dotfiles-link`.
- Never link or copy files manually; `dotfiles-link` is idempotent and also
  cleans up orphaned links.
- Each clone has a link profile in the untracked `.link-profile.local` (`full`
  or a `tools/profiles/NAME.list`). On a fresh clone `link.sh` asks for it, and
  without a terminal it aborts: run it interactively once or
  `echo full > .link-profile.local`. Known hosts (`setup/hosts.list`) get `full`
  automatically. See *Profiles* in `docs/linking-system.md`.
- Conflicting files are backed up automatically to
  `~/.local/state/dotfiles-link/backups/` (last 10 runs kept).
- Configuration: `tools/link-config.conf`; excludes: `tools/.linkignore`.
  Architecture and troubleshooting: `docs/linking-system.md`.

**Root** has its own root-owned clone (`/root/dotfiles`) and links only the
allowlist `tools/profiles/root.list` (`link.sh` selects it automatically as
root). A new file reaches root only by being added there, and only after
checking it for hardcoded `/home/<user>` paths, fixed `/tmp` names it writes,
and desktop/session dependencies. Never point root at a user's clone. See
*Profiles* in `docs/linking-system.md` and `docs/setup/root-shell.md`.

## Git: `settings.json` shows as modified with no diff

`.claude/settings.json` and `home/.claude/settings.json` go through the
`claude-settings` clean filter (`.gitattributes`; driver in `home/.gitconfig`):
keys sorted, per-host values (`model`, `effortLevel`, `modelSettings`)
stripped. Claude Code rewrites the file in its own key order, so `git status`
keeps listing it as modified even when the filtered content is identical.

When either file shows up in `git status`:

1. `git diff -- <file>`. **Empty** → `git add <file>`: staging re-runs the
   filter, the index matches, and the entry disappears. That is the whole fix;
   it is not a change and needs no commit of its own.
2. **Non-empty** → a real settings change: commit it on its own, or leave it
   to the user if it is not part of your task.

Do not report it to the user as "uncommitted changes that aren't mine".

## Style Guides (path-scoped, single source of truth)

Coding conventions live in `.github/instructions/*.instructions.md` and are
loaded automatically per file type — by GitHub Copilot via the `applyTo`
frontmatter, and by Claude Code via the `paths` frontmatter. They are also
deployed machine-wide (all repos) via `dotfiles-link`: `~/.claude/rules/` for
Claude Code and VS Code Copilot, `~/.copilot/.github/instructions/` (with
`COPILOT_CUSTOM_INSTRUCTIONS_DIRS` set in `.common_env`) for Copilot CLI:

- `cb-shell-script.instructions.md` — Bash/Zsh/sh scripts and shell rc files.
  Consult it before writing a new shell script if it is not already loaded.
- `cb-python.instructions.md` — Python (uv, Ruff, pyright, pytest)
- `cb-commit-messages.instructions.md` — commit conventions (always loaded)
- `cb-response-format.instructions.md` — reply shape for the human: conditions
  before steps, scannable lists, closing `Your next steps` checklist (always
  loaded)
- `cb-data-care.instructions.md` — scoped searches (never crawl `/` or the
  NFS/NTFS mounts), personal-data minimization, reviewable approval prompts
  (always loaded). Backed by the `mount-guard` hook; see
  `docs/setup/claude.md`.

The extended human-readable shell guide is `docs/shell-style-guide.md` —
reference documentation only; for agents the instruction files above are
authoritative. Setup details: `docs/agent-instructions.adoc`.

### Slash Commands (repo-level, shared, as skills)

Slash commands are skills (VS Code deprecated `.github/prompts/*.prompt.md` in
favor of skills). Same single-source-plus-symlink pattern as the instruction
files:

| File | Consumer |
| ---- | -------- |
| `.github/skills/note/SKILL.md` | **Source of truth.** GitHub Copilot (VS Code, CLI) → `/note` |
| `.claude/skills/note` → directory symlink to it | Claude Code → `/note` |

`disable-model-invocation: true` in the frontmatter keeps it user-invoked only
(like the old prompt file). The skill name must match its directory name. Keep
shared skill files free of tool-specific placeholders (`$ARGUMENTS` for Claude,
`${input:...}` for Copilot) — both tools already see whatever the user typed
after the command, so plain prose works in both.

A new skill under `.github/skills/` needs a `!.github/skills/<name>/` exception
in `.gitignore` (everything else in `.github/` is ignored by default).

These are **repo-level on purpose.** `/note` is saturated with knowledge specific
to this repo (the `docs/` buckets, `setup/modules/`, the public-repo sanitization
rules) and would be meaningless in another project.

## System Scripts (`system-scripts/`)

- Single standalone scripts live directly under `system-scripts/`
  (e.g. `system-scripts/backup`).
- Multi-file scripts (daemon + unit file, config, or dedicated README) go in a
  named subdirectory; always include a `README.adoc` there.

## System Setup (`setup/`)

Idempotent modules for what deploying this repo into `$HOME` does *not* cover:
apt packages, locales, flatpak apps, docker, fonts. The counterpart to
`dotfiles-link`, not a replacement.

```bash
system-setup --list                      # modules and what each does
system-setup --dry-run --profile desktop # print changes; change nothing
system-setup --profile auto              # detect desktop/server/wsl
system-setup 20-flatpak                  # one module
```

**The one rule: a module must be safe to re-run, and a re-run must report zero
changes.** Use the `st::*` helpers from `setup/lib/setup-lib.sh` (they handle
dry-run and the change counters); call `st::noop` when the desired state is
already in place so the counter stays honest. Details: `setup/README.md`.

Package sets are **data**, not code — `setup/packages/*.list`. Adding a tool
means adding a line to a list, not editing bash.

Modules must not depend on `~/lib/commons.sh`: `system-setup` runs on fresh
machines, before `dotfiles-link` has created `~/lib/`.

## Shell Completions (zsh)

Zsh completion functions are files named `_<command>` starting with a
`#compdef <command>` tag; compinit autoloads them from any dir on `fpath`
(registered **before** `compinit` in `home/.zshrc`). Two locations, by
whose tool it completes:

| The tool lives in… | Completion goes in… | Reaches |
| ------------------ | ------------------- | ------- |
| **this repo** (`bin/`, `lib/` functions) — e.g. `system-setup`, `check_script` | `home/.zsh.d/completions/_<cmd>` | every host (deployed by `dotfiles-link`) |
| **a separate cloned project** — e.g. `~/git/cb-voice-lab` | that project's own `completions/_<cmd>` | only hosts with the clone |

External-project completion dirs are registered in `home/.zshrc` via the
`_cb_project_completions` array, each guarded by `[[ -d ]]` so a host without
the clone is unaffected (no error, no slowdown). **Adding a project = one line
in that array**, not a new `fpath=(…)` statement.

**The sync rule (applies to every completion, both locations):** a completion
script is hand-maintained and drifts the moment a tool's CLI changes. When you
add, rename, or remove an **option, subcommand, profile, or enumerated value**
of a tool, update its `_<cmd>` in the *same* change. Prefer discovering
open-ended lists **live** in the completion over hardcoding them, so routine
additions need no edit:

- `_system-setup` derives module names live from `setup/modules/*.sh`, so
  **adding a module needs no completion change**. But its options
  (`usage()`) and profile values (`ST_PROFILES`) *are* hardcoded there —
  changing those means editing `_system-setup` too.

After adding or renaming a completion file under `home/`, run
`dotfiles-link` (see above) so the symlink lands in `$HOME`.

## Notes & System Documentation

`docs/` holds two different things. **Repo meta** (`linking-system.md`,
`shell-style-guide.md`, `TODO.md`) stays at the root. **System notes** — knowledge
about the *machines* — go in one of three buckets:

| Bucket | Contents |
| ------ | -------- |
| `docs/setup/` | How a machine got the way it is. Steady state, not the journey. Links to the module that automates it. |
| `docs/troubleshooting/` | Problem journals. **Append-only; never becomes code.** The dead ends are the content. |
| `docs/reference/` | Cheatsheets with no machine state attached. |

Every bucket note carries YAML frontmatter (`title`, `hosts`, `status`, `tags`,
`updated`, optional `revisit` / `automated_by`). Schema and rationale:
`docs/README.md`.

**The rule when working on this repo:**

1. Fix a system problem, or set something up → write or update the note.
2. If the fix is idempotent and repeatable → **also** extract a `setup/` module,
   and cross-link both ways (`automated_by:` in the note, a `MODULE_DOC` in the
   module). The note says *why*, the module says *how*; neither is much use alone.
3. If it should stay manual (anything editing `sudoers`, `pam.d`, `fstab`) — say
   so explicitly in the note, so the reader is not left wondering whether a
   module is missing.

The `/note` slash command automates this workflow — see *Slash Commands* above.

**Verify against the machine, not the old notes.** The legacy Obsidian notes are
not a spec; several were simply wrong (they claimed KeePassXC had to come from
apt — it is in fact the flatpak, and the flatpak is the *better* choice). Check
`dpkg -l` / `flatpak list` / `apt-cache policy` before encoding anything as a
rule. Watch for **virtual apt packages** (`exiftool`, `p7zip-full`): they install
fine but `dpkg-query` never reports them installed, which silently breaks the
re-run contract. Use the real package name — `docs/reference/package-managers.md`.

### This repo is PUBLIC — sanitize

Never commit to this repo: WiFi SSIDs (they geolocate the household),
disk/partition UUIDs, MAC addresses, swap offsets, credentials, keys. Use
placeholders (`<SSID>`, `UUID=<C_UUID>`) and keep real values in the gitignored
`_local/`.

Anything genuinely private — vserver internals, health, work, personal, gaming —
belongs in the **separate private notes repo at `~/notes`**, not here. When in
doubt, it goes there. Migration status and remaining hazards:
`docs/setup/MIGRATION.md`.

### `_local/` is scratch — it is NOT storage

`_local/` is gitignored, per-machine, and **synced by nothing**. Work written
there is invisible to every other machine and to git. Treat it as a temporary
scratchpad only, not a storage area.

> **If it would hurt to lose it, it does not belong in `_local/`.**

This has already bitten once (2026-07-23): bootstrap scripts, migration
runbooks and the whole restic backup automation existed *only* in `_local/` on
two boxes, hand-rsynced one-way, and the copies had silently diverged —
saito's `bootstrap-new-server.sh` was five days behind the vserver's, and the
newer one held a security fix. Recovered into `~/notes/systems/`.

| Content | Home |
| ------- | ---- |
| Host-specific infra: runbooks, deploy scripts, units, inventories | `~/notes/systems/<host>/` — private, has a remote. Sync mode is **per host**, see below |
| Generic, sanitized machine setup | this repo: `docs/setup/` + a `setup/` module |
| Genuinely disposable: one-off dumps, pasted output, temp files | `_local/` |
| Real secrets (topics, passwords, keys) | KeePassXC, or root-only files under `/etc` — **never** either repo |
| Third-party personal data, live tokens, large binaries | **no git repo at all** |

That last row is not hypothetical: a Nextcloud migration dump under
`_local/` contained another person's calendar export *including a live Todoist
iCal token*. Scan before moving anything out of `_local/` into a repo — private
does not mean safe.

### `~/notes` sync: exactly one mode per host

Two systemd user timers exist; enable **one**, never both:

| Timer | For | Credential it needs |
| ----- | --- | ------------------- |
| `notes-sync.timer` | authoring hosts (motoko) — commits every 5 min **and pushes** | one that can **write** the notes repo |
| `notes-pull.timer` | hosts without a push credential (the public-facing vserver) — hourly commit + `git pull`, **never pushes** | one that can only **read** |

Both drive `bin/notes-sync`; the vserver adds `--no-push` (`--pull-only`, which
never commits, still exists for a replica nobody writes on).

The split is about the **credential, not the content**. A push token on an
internet-facing box escalates "one host compromised" into "every host's
documentation compromised, *and writable*" — and those notes are read back as
instructions by both humans and agents. Read exposure is far less serious:
anyone with a shell there is already in the `docker` group, which is
root-equivalent, and can enumerate the box in minutes anyway.

On the vserver, local edits are **auto-committed** (with an autosave message
that names the host and lists the paths) but never pushed: the commits wait
until the user pushes by hand, usually at the end of an agent session:

```bash
notci                     # commit now + pull (notes-sync --no-push)
notsy                     # notci, then pull + push (git push-token here)
git push-token            # bin/git-push-token
```

`notci`/`notsy` and the rest of the `dot*`/`not*` repo wrappers live in
`home/.aliases` (*REPO SYNC*). Agents on that host may commit notes with a real
message as usual; just don't try to push.

A plain `git push` on a replica fails with **403**, and that is correct — it
reuses the stored read-only token. Git cannot pick a credential per operation
(they are keyed by URL, and push and fetch share one), so `git push-token`
disables every helper for one command: it prompts, pushes, and stores nothing.
Keeping it explicit is the point — on a host that must not hold a write
credential, pushing should be a conscious act.

**Do not hand-rsync `_local/` or `~/notes` between machines.** `~/notes` is a
git repo with a remote; use `git pull` / `git push`. The old
`rsync … $d host:$d` habit is what created the divergence above, and its
trailing-slash semantics also produced nested `_local/_local/` and
`notes/notes/` directories on both remote hosts.

## Documentation

- `README.md` holds the high-level overview and links into `docs/`; `docs/TODO.md`
  tracks tasks and future improvements. Keep both up to date.
- Create new files in `docs/` for extensive changes or complex features.
- Prefer Asciidoc for new *repo* documentation; use spaces, never tabs.
  System notes in the three buckets are Markdown (they are also read in Obsidian
  and by agents).

## Work hosts (WSL, VM, maybe native Linux later)

At work only **GitHub Copilot** (enterprise account) is used; Claude Code and
the personal accounts are not allowed there. `~/notes` is **not cloned** on work
hosts, so anything an agent there needs must live in this repo (`AGENTS.md`,
`.github/instructions/`, `docs/`), never only in the private notes. Work is not
always WSL: a VirtualBox/VMware Ubuntu VM is in use and a native Linux notebook
may follow, so don't assume WSL from "work". Clones there use the `work` link
profile (`tools/profiles/work.list`) and `system-setup --profile wsl-work`
(`docs/setup/wsl-work.md`); work hostnames stay out of this public repo.

## Environment (interactive shell)

Agents run in zsh with `setopt EXTENDED_GLOB` and `setopt INTERACTIVECOMMENTS`
enabled.

## Privileged & interactive steps (you have no sudo, no tty)

Agents in this repo run **without root**, and the Bash tool has **no controlling
terminal**. Two independent walls, both of which are easy to forget and waste a
round-trip on:

- A `sudo` call is either refused by the permission layer or fails with
  *"interactive authentication is required"* — there is no tty to prompt on, and
  no setting changes that. Even a command the layer allows through (e.g. `sudo`
  *inside* `system-setup`) cannot complete a password or FIDO touch.
- Interactive prompts (`Continue? [y/N]`, a password, a hardware-key tap) cannot
  be answered from a tool call — the command aborts or hangs.

So **never drive a privileged or interactive step through the Bash tool.** Hand
it to the user, and make the hand-off cost one line rather than a copy-paste
relay of commands and their output:

- **A single, self-explanatory command** (`sudo ufw allow …`): give them the
  exact line to run, then read the result back — from what they paste, or from a
  log the command tees.
- **Anything multi-step, or where the output matters**: stage it with
  **`ccrun`** (`bin/ccrun`). Each staged script gets a short numeric ID, so
  parallel sessions never collide:

  ```bash
  ccrun new "<topic>"   # you: reserves the lowest free ID, prints "ID PATH"
  ccrun 1               # user: dry run
  ccrun 1 a             # user: apply
  ccrun rm 1            # you: after the apply is verified
  ccrun                 # anyone: list ID, age, state, topic
  ```

  `ccrun` owns the boilerplate: it appends every run to `ID/log` (header,
  output, final `EXIT: <rc>` line), passes `apply` as `$1` and `CCRUN_DRY=1|0`,
  and **refuses an apply** unless this exact script version had a successful
  dry run and was not applied before (`-f`, or typing `yes` at a terminal,
  overrides). The payload you write only has to
  - **default to a dry run** — gate changes on `cr::do CMD…` (prints instead
    of running in a dry run) or `cr::dry`; mirrors `system-setup --dry-run`;
  - **verify its own pre/post state** — anything you would otherwise ask them
    to check by hand is a line in the script;
  - **end with `cr::status "ok — …"`**, one machine-readable `STATUS:` line;
  - mark steps with `cr::step "…"` so a partial run is diagnosable.

  A bash payload starts with `#!/usr/bin/env bash` and `set -euo pipefail`;
  no logging, traps or argument parsing of its own. A non-bash shebang (e.g.
  python) is executed directly, without the `cr::` helpers. `ccrun --help`
  lists everything.

  Then tell them the single line `ccrun N` (dry run), and `ccrun N a` once it
  looks right. You read `ID/log` with your own tools — optionally `Monitor` it
  so you pick up the result without being told.

  **One ID per session.** Reserve it on the first script, keep it for the
  session and overwrite its `run` for every fix, so the user's `↑` recall keeps
  working. **Clean up**: once the log shows a successful apply and nothing is
  left to do, run `ccrun rm N` yourself; leave it when the apply failed or the
  outcome is unclear. Entries live in `~/.cache/ccrun/` (mode 0700, logs may
  capture secrets) and IDs are reused from 1, which keeps them short.

`ccrun` is plain PATH (`~/bin`): no `~`, no `/`, easy to type on a phone. The
**`mobile-mode`** skill extends this same contract for phone/tablet sessions (a
detached `tmux` window to give sudo a real tty, chords instead of typing); the
pattern above is the shared core, so keep the two in step when either changes.

**Tools & permissions.** Reserve and remove IDs with the Bash tool
(`ccrun new …`, `ccrun rm …`; allow-listed). Stage the script with the
**Write** tool and read the log back with the **Read** tool, both by the
absolute path `ccrun new` printed (`/home/cbaoth/.cache/ccrun/N/…`). The
committed `Edit(//home/cbaoth/.cache/ccrun/**)` rule in `.claude/settings.json`
makes the write silent. Do **not** read the log via Bash: the `~` trips the
shell-expansion approval prompt and `tail`/`sed` are not allow-listed
regardless.
