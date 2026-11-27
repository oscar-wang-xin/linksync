<p align="center">
  <img src="assets/logo.svg" width="132" alt="LinkSync">
</p>

[English](README.md) · [简体中文](README.zh-CN.md)

# LinkSync

**Keep one copy of your files. Use them from as many folders as you want.**

LinkSync is a small Windows tool that mirrors every first-level subfolder of a *source* directory as a **directory junction** inside a *target* directory. The files stay in one place; the target folder simply points at them.

The typical use case: keep all of your agent skills — prompts, rules, scripts, tools — in one library such as `D:\my-skills`, and link each skill into the folders that different tools read: `~\.claude\skills`, `~\.codex\skills`, `~\.gemini\skills`, a project's `.cursor\rules`, and so on. One copy on disk, one place to edit, nothing to keep in sync by hand.

```
D:\my-skills\                       C:\Users\you\.claude\skills\
├─ pdf-tools\      ───────────►     ├─ pdf-tools\      → D:\my-skills\pdf-tools
├─ web-search\     ───────────►     ├─ web-search\     → D:\my-skills\web-search
└─ code-review\    ───────────►     └─ code-review\    → D:\my-skills\code-review
                                     (all three are junctions, not copies)
```

## Why not just copy the folders?

|                                          | Copy | Symlink | Junction (LinkSync) |
| ---------------------------------------- | :--: | :-----: | :-----------------: |
| Extra disk usage                         |  ×N  |  none   |        none         |
| Edit once, every location sees the change|  ✗   |    ✓    |          ✓          |
| Needs admin rights or Developer Mode     |  –   | usually |         no          |
| Works in Explorer, terminals, most apps  |  ✓   |    ✓    |          ✓          |

A junction is a filesystem-level redirect: every program that opens the path gets the real files, with no copying and no wrapper scripts.

## Requirements

- Windows 10 or 11, on a local **NTFS** volume
- Windows PowerShell 5.1 (built into Windows) or PowerShell 7+
- No installation, no dependencies — the two files *are* the tool
- Console output is currently in Chinese; the log tags (`CREATE`, `SKIP`, `SYNC_ADD`, `LIST_OK`, …) are English

> Junctions are a Windows/NTFS feature. On macOS or Linux use `ln -s`.

## What's in the box

```
linksync/
├─ LinkSync.bat    # double-click launcher; forwards all arguments to the script
├─ LinkSync.ps1    # the tool itself (v1.0.8)
├─ README.md       # this file
├─ README.zh-CN.md # 简体中文说明
└─ LICENSE         # MIT
```

`LinkSync.bat` just runs PowerShell with `-ExecutionPolicy Bypass`, so you never have to change your execution policy. Double-click it to see the built-in help.

## Quick start

```bat
:: 1. Preview — nothing is created, moved or deleted
LinkSync.bat -SyncNow -Src "D:\my-skills" -Dst "~\.claude\skills" -WhatIf

:: 2. Run it
LinkSync.bat -SyncNow -Src "D:\my-skills" -Dst "~\.claude\skills"
```

From PowerShell directly:

```powershell
.\LinkSync.ps1 -SyncNow -Src "D:\my-skills" -Dst "~\.claude\skills" -WhatIf
```

`~` expands to your user profile, so `"~\.claude\skills"` and `"C:\Users\you\.claude\skills"` mean the same thing. Paths with spaces just need quotes.

`-SyncNow` is shorthand for `-Action sync -SyncBack`: create the missing links, remove the stale ones, and adopt any real folder that already sits in the target.

## Commands

| Action   | What it does                                                                                                                                                        |
| -------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `create` | For every first-level subfolder of `-Src`, create a junction with the same name in `-Dst`. Anything already present in `-Dst` is skipped.                            |
| `sync`   | Reconcile both directions: new source folders get links; any junction whose name has no counterpart in `-Src` is removed — the target is treated as a mirror. With `-SyncBack`, real folders found in `-Dst` are moved into `-Src` and replaced by a junction. |
| `clean`  | Remove only *broken* junctions (the link exists, its target is gone). Healthy links and real folders are untouched.                                                  |
| `prune`  | Remove **all** junctions in `-Dst`. Real folders and files stay.                                                                                                     |
| `list`   | Report every first-level entry in `-Dst`: healthy link, broken link, real folder, or plain file. Read-only.                                                          |

## Options

| Option              | Applies to        | Meaning                                                                                                 |
| ------------------- | ----------------- | ------------------------------------------------------------------------------------------------------- |
| `-Src <path>`       | `create`, `sync`  | Source library. Its first-level subfolders become the links.                                            |
| `-Dst <path>`       | all               | Target directory. Created automatically for `create` / `sync` if missing.                               |
| `-WhatIf`           | all               | Preview: print what would happen, change nothing. **Run this first.**                                   |
| `-SyncBack`         | `sync`            | Move same-named *real* folders from `-Dst` into `-Src`, then link them back in place. Conflicts are skipped, never overwritten. |
| `-AllowCrossDrive`  | `sync` + SyncBack | Allow that move across volumes. Off by default because a cross-drive "move" is really copy + delete.    |
| `-Strict`           | `sync`            | After SyncBack, fail with exit code 1 if `-Dst` still contains a real folder that has no counterpart in `-Src`. |
| `-SyncNow`          | —                 | Shortcut for `-Action sync -SyncBack`.                                                                  |
| `-NoColor`          | all               | Plain output, no ANSI colors — handy for piping and logging.                                            |
| `-Help`             | —                 | Print help.                                                                                             |

## Recipes

### 1. One skill library, many agents

```bat
LinkSync.bat -SyncNow -Src "D:\my-skills" -Dst "~\.claude\skills"
LinkSync.bat -SyncNow -Src "D:\my-skills" -Dst "~\.codex\skills"
LinkSync.bat -SyncNow -Src "D:\my-skills" -Dst "~\.gemini\skills"
```

Add a skill to `D:\my-skills`, re-run, and every agent folder sees it. Delete it from the library, re-run, and the stale links disappear everywhere. The data itself exists exactly once.

### 2. Adopt folders that already live in the target

You already have real folders in `~\.claude\skills` and want the library to become the single source of truth:

```bat
LinkSync.bat -SyncNow -Src "D:\my-skills" -Dst "~\.claude\skills" -Strict -WhatIf
LinkSync.bat -SyncNow -Src "D:\my-skills" -Dst "~\.claude\skills" -Strict
```

SyncBack moves each real folder into the library, then leaves a junction in its place. If `D:\my-skills` already has a folder with that name, the move is skipped — nothing is merged or overwritten. `-Strict` makes the run fail if any unmanaged real folder is left behind, which is exactly what you want in a script.

### 3. Audit before you trust it

```bat
LinkSync.bat -Action list  -Dst "~\.claude\skills"
LinkSync.bat -Action clean -Dst "~\.claude\skills" -WhatIf
LinkSync.bat -Action clean -Dst "~\.claude\skills"
```

`list` tells you what is a link, what is broken, and what is real. `clean` removes only the broken ones — the library itself is never touched.

### 4. Project-local links

```bat
LinkSync.bat -Action create -Src "D:\shared\rules" -Dst "D:\repo\.cursor\rules"
```

Convenient for sharing rule sets across repositories — but see the Git caveat below.

### 5. Start over without losing data

```bat
LinkSync.bat -Action prune -Dst "~\.claude\skills" -WhatIf
LinkSync.bat -Action prune -Dst "~\.claude\skills"
```

All junctions go away; every real folder and file in the target stays. Your library is untouched.

## How it works

- Links are created with `cmd /c mklink /J` — real NTFS junctions, not shortcuts and not symlinks.
- **First level only.** LinkSync never recurses into subdirectories, so it is safe on large trees and will not walk into the content it just linked.
- Names are compared case-insensitively, matching Windows semantics.
- `-Dst` is created automatically for `create` and `sync`; for the other actions it must already exist.
- If you are not running elevated, LinkSync prints a warning before creating links. Junctions normally do not require elevation; the warning is there for locked-down machines.
- `-WhatIf` performs no filesystem writes.
- Exit code is `0` on success and non-zero on parameter errors, a failed link operation, or a failed `-Strict` check, so it composes in scripts and CI.

## Safety model

LinkSync is built around a few hard rules:

1. **Only junctions are ever deleted.** Real folders and files in the target are left alone by every action, including `prune`.
2. **Nothing is overwritten.** SyncBack skips a folder if the source already has one with that name, and reports the conflict.
3. **Cross-drive moves are blocked** unless you explicitly pass `-AllowCrossDrive` — because on Windows that is a copy + delete, and it deserves a deliberate decision.
4. **`-WhatIf` first.** Preview mode prints exactly what would be created, moved or deleted.
5. **Non-recursive by design**, so a mistake can only ever affect the first level of a directory.
6. **Source and target must not overlap.** `create` and `sync` refuse to run when one directory contains the other — that would link a folder into its own subtree and create an endless loop.

Still, junctions are real filesystem objects: a backup or sync tool that follows them will copy the same bytes twice. See below.

## Logs

Every run appends to `link_log.txt` next to `LinkSync.ps1` (created on first run, including `-Help`). At 10 MB it rolls over to `link_log.old.txt` — one backup, overwritten on the next roll. `-NoColor` keeps the console copy clean and pipe-friendly.

Logs contain absolute paths from your machine. They are covered by `.gitignore` (`link_log*.txt`, `*.log`) and must never be committed or shipped — check `git status --ignored` if you are unsure.

## Limitations

- **Junctions only.** A directory *symlink* in the target is not managed: `list` shows it as `LIST_SYMLINK`, and `create` / `sync` / `clean` / `prune` will not create, move or delete it. Mixing the two kinds of link in one folder is not recommended.
- **One library per target.** `sync` removes any junction whose name has no counterpart in the current `-Src`, even one that points somewhere else. Point one source library at one target folder.
- **Local NTFS only.** Junction targets must be on a local NTFS volume; network shares and FAT/exFAT are not supported.
- **First level, visible entries.** Only top-level subfolders are considered, and `Get-ChildItem` semantics apply — hidden/system entries are skipped unless they are made visible.
- **Path length.** Paths beyond the classic 260-character limit may fail at `mklink`; there is no long-path workaround.

## Troubleshooting

**"Running scripts is disabled on this system."**
Use `LinkSync.bat` — it already passes `-ExecutionPolicy Bypass`. Or run it yourself:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\LinkSync.ps1 -Action list -Dst "~\.claude\skills"
```

If you downloaded the file from the internet, `Unblock-File .\LinkSync.ps1` also helps.

**`CREATE_FAIL` / a link appears but does not work.**
Junctions require a local NTFS target. Network shares, FAT/exFAT volumes and some virtualized folders are not supported. Check write permission in the target and try an elevated terminal.

**Links suddenly show as broken (`LIST_BROKEN`, `DEL_BROKEN`).**
The source folder was moved, renamed or deleted. Point `-Src` at the new location and re-run `sync`, or `clean` up the dead links.

**My backup tool now backs up everything twice.**
Most backup and cloud-sync clients follow junctions. Exclude the linked folder in the target and back up the library instead — that is the copy that matters.

**Git shows the linked content as part of the repo.**
Git treats a junction as an ordinary directory and will index everything behind it. Don't put links inside a repository you commit to, or add the linked names to `.gitignore`. This is the main reason to keep project-local links (recipe 4) opt-in and rare.

**Deleting a junction in Explorer — is my data gone?**
No. Deleting a junction removes the link only; the target folder and its contents are untouched. That is also what LinkSync's delete actions do.

## Contributing

Issues and pull requests are welcome. The whole tool is one PowerShell file — keep it dependency-free and Windows-native, and test with `-WhatIf` before touching anything real.

## License

[MIT](LICENSE) © 2026 Oscar Wang
