---
title: ls shows non-ASCII names escaped with LC_COLLATE=C (uutils coreutils 0.12.0)
hosts: [motoko]
status: mitigated
tags: [ls, coreutils, uutils, ubuntu-26.04, aliases, locale]
updated: 2026-12-31
automated_by: lib/aliases-linux.sh
---

# ls shows non-ASCII names escaped with `LC_COLLATE=C` (uutils 0.12.0)

**Mitigated** in [`lib/aliases-linux.sh`](../../lib/aliases-linux.sh): the `ls`
aliases set `LC_COLLATE=C.UTF-8` instead of `LC_COLLATE=C`. Same sort order,
correct display.

## Symptom

`ll` showed a file name with an umlaut as shell-escaped bytes, on any
filesystem (root fs, NFS alike):

```text
$ touch hallöchen; ll hallöchen
-rw-r--r-- 1 user user 0 2026-12-31 17:52 'hall'$'\303\266''chen'
```

The locale was fine (`LANG=en_US.UTF-8`, `en_US.utf8` generated).

## Cause

The aliases prefix `ls` with `LC_COLLATE=C` (byte order: uppercase before
lowercase, dotfiles first). uutils `ls` 0.12.0 (Ubuntu's default `ls`) then
also treats the terminal as non-UTF-8 and escapes every non-ASCII byte, as if
`LC_CTYPE` were `C`. GNU `ls` (`gnuls`) does not: `LC_COLLATE` only affects
sorting there.

Reproduced on a tty (`script -qc CMD /dev/null`):

| Command                                | Shows                       |
| -------------------------------------- | --------------------------- |
| `ls -l hallöchen`                      | `hallöchen`                 |
| `LC_COLLATE=C ls -l hallöchen`         | `'hall'$'\303\266''chen'`   |
| `LC_COLLATE=C.UTF-8 ls -l hallöchen`   | `hallöchen`                 |
| `LC_COLLATE=C gnuls -l hallöchen`      | `hallöchen`                 |

## Fix

`LC_COLLATE=C.UTF-8` sorts by codepoint, which for these names is the same
order as `C` (checked with dirs, dotfiles, `_`, upper/lowercase and umlauts,
`--group-directories-first`). A host without the `C.UTF-8` locale falls back to
`C`, i.e. the old behavior.

Not checked whether this is reported upstream; revisit when uutils is upgraded
(with `LC_COLLATE=C ls` on a tty, as above).

Related: [uutils-ls-group-directories-first.md](uutils-ls-group-directories-first.md).
