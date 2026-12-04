---
title: "cdebug-personal-opens-wrong-profile"
priority: "P1"
state: "FIXED"
created_date: "2026-12-04"
last_update_date: "2026-12-04"
---

# cdebug-personal-opens-wrong-profile

## Description

cdebug personal opens the wrong profile. A debug session for the folder .chrome-debug-personal was running on port 9223 and showed in 'cdebug list' as 'personal'. 'cdebug personal --open' failed on the unknown option --open. 'cdebug personal' then did not attach to that session: it started a new, signed-out one on port 9224 under the profile name kalpchitracreations, and the reporter then saw an error saying the profile does not exist.

## Expected behaviour

A name shown by 'cdebug list' opens that profile: it attaches to the running session and brings it forward, or starts it. A mistyped or unknown name never creates a new profile silently.

## Dependencies

Inspection will record tools, services, recipes and evidence paths here.

- 2026-12-04T13:02:27.350Z — See the dated Inspect entry for tools, services, recipe commands and paths. Evidence: scratch/bugs/cdebug-personal-opens-wrong-profile/.

- 2026-12-04T15:44:26.604Z — See the dated Inspect entry for tools, services, recipe commands and paths. Evidence: scratch/bugs/cdebug-personal-opens-wrong-profile/.

## Inspect

No inspection runs yet.

### 2026-12-04T13:02:27.350Z · Claude Code · inspect attempt 1

**Area:** functional (profile name resolution in `common/.local/bin/chrome-debug`). macOS 27.2.1, bash 5.3.20.

**Observed.** `cdebug list` shows a profile `personal`, but no profile *name* can reach it.
- `cdebug personal --open` prints `Error: unknown option: --open (see --help)`. There is no open flag; launch-or-attach is the default action.
- `cdebug personal` resolves to `~/.chrome-debug-kalpchitracreations`, finds no session for that folder, creates it, and launches a new signed-out Chrome on the next free port. 9222 was held by another macOS account and 9223 by the personal session, hence 9224.

**Expected.** As in the bug's Expected behaviour.

**Root cause (verified).**
1. `normalize_profile` maps `personal` to `kalpchitracreations`. Commit f5f9015 ("default cdebug", 29 Nov) added that alias. It is applied even when a folder with the literal name exists, while `--list` prints raw folder names.
2. The reflog shows this machine pulled f5f9015 on 4 Dec at 17:51, about 30 minutes before the failing run (shell history 18:21; the new folder's birth time matches). The script it had before (a465eeb) resolved `personal` to `~/.chrome-debug-personal`, so the same command used to work.
3. A missing named profile is created with no notice, so the wrong resolution looked like a random new session.

**Related gaps (from the code).**
- Attaching to a running profile with no URL only prints text; it does not bring the window forward, which is what "open" meant here.
- `cdebug personal open` would treat `open` as a URL.
- The `cdebug` alias defaults to `kalpchitra`, so a bare `cdebug` on this account targets the same unintended folder.

**Not reproduced.** The "profile does not exist" error. The script has no such message. The nearest text is the `--list` footer `? No account found for: ...`, which is a hypothesis only. Next check: the exact wording from the reporter.

**Workaround.** `cdebug -d ~/.chrome-debug-personal -p 9223`. An explicit path skips the aliases. The repo skills that use this profile already pass the path.

**Leftover.** `~/.chrome-debug-kalpchitracreations` on this account was created by the failing run and is signed in to nothing.

**Proposed fix.**
1. Remove `personal` from the `kalpchitra` aliases, and update the usage example.
2. A folder with the literal name wins over any alias, so every name `--list` shows opens that folder.
3. A bare name with no folder does not create one: exit non-zero, list the existing profiles, and ask for `--new`. Explicit `-d <path>` and the port-default profile keep creating as now.
4. Accept `open` and `--open` as the default action; on attach with no URL, activate a tab (or open one if there is none) so the window comes forward. Whether that raises Chrome above other apps on macOS needs checking.
5. Let a machine override the `cdebug` default profile (`${CHROME_DEBUG_DEFAULT_PROFILE:-kalpchitra}` in the alias).

**Regression tests** (`tests/chrome-debug/run.sh`, Linux/WSL only): literal folder `personal` resolves to itself; every listed name resolves to its own folder; unknown name creates no folder and exits non-zero; `--new` creates it; `--open` and `open` attach without opening a URL.

**Recipe.** With a temporary `HOME` holding `.chrome-debug-personal`, run `chrome-debug --status personal`, then `CHROME_DEBUG_CHROME=/usr/bin/true chrome-debug personal` (creates the wrong folder without opening a browser).

Verification:
- PASS: HOME=<tmp> chrome-debug personal --open — Error: unknown option: --open (see --help), rc=1
- PASS: HOME=<tmp with .chrome-debug-personal> chrome-debug --status personal — Reports profile 'kalpchitracreations' (<tmp>/.chrome-debug-kalpchitracreations)
- PASS: same, using the script from a465eeb — Reports profile 'personal' (<tmp>/.chrome-debug-personal)
- PASS: HOME=<tmp> CHROME_DEBUG_CHROME=/usr/bin/true chrome-debug personal — Created <tmp>/.chrome-debug-kalpchitracreations next to the existing personal folder; stub browser then timed out as expected
- PASS: git log -S'kalpchitracreations|personal' and git reflog — Alias added only in f5f9015; fast-forwarded onto this machine 4 Dec 17:51

Outcome: reproduced. Raw evidence: scratch/bugs/cdebug-personal-opens-wrong-profile/1796389347349-91233-inspect-1.json.

### 2026-12-04T15:44:26.603Z · Codex · inspect attempt 1

Functional re-review on macOS. The original personal alias failure is fixed. Related wrong-profile selection remains reproducible in status and stop. In a temporary HOME with personal, stop and work.prod profile folders and CHROME_DEBUG_DEFAULT_PROFILE=personal, the dotted typo in --stop work.prdo selected personal. The literal operand in --status stop changed the action to stop and selected personal. Both exited 0 with no session running. The parser applies launch URL inference to stop and consumes verb-shaped operands as actions. Parse the status and stop operand literally, reject conflicting actions, and assert a stand-in default survives both cases. The full findings, including WSL transport and live-check cleanup, are in [the dated re-review](../../reviews/2026-12-04-cdebug-personal-opens-wrong-profile/review.md). The Linux and simulated WSL suites skipped on this Mac.

Verification:
- PASS: tests/chrome-debug/profiles.sh — 78 passed, 0 failed with normal macOS process visibility. The sandboxed run missed two stub launches.
- PASS: chrome-debug --status personal — In a temporary HOME, the inactive session diagnostic named the personal folder.
- FAIL: chrome-debug --stop work.prdo — With work.prod present and personal configured as default, exited 0 and reported the stop action for personal.
- FAIL: chrome-debug --status stop — With a folder named stop present, exited 0 and reported the stop action for personal.

Outcome: reproduced. Raw evidence: scratch/bugs/cdebug-personal-opens-wrong-profile/1796399066603-11298-inspect-1.json.

## Log

- 2026-12-04T13:02:00.492Z — Created at P1, state NEW.

- 2026-12-04T13:02:00.588Z — inspect started with Claude Code (calling agent).

- 2026-12-04T13:02:27.350Z — inspect attempt 1: reproduced.

- 2026-12-04T13:02:27.350Z — Inspection dependencies and evidence indexed.

- 2026-12-04T14:01:46.683Z — fix started with Claude Code (calling agent).

### 2026-12-04T14:05:52.970Z · Claude Code · fix attempt 1

**Changes** (all five proposed fixes).
- `common/.local/bin/chrome-debug`: a folder with exactly the typed name wins over an alias; `personal` is no longer an alias; a name with no folder is refused with the existing profiles listed, unless `--new`; `open` and `--open` are accepted as the default action; attaching with no URL activates the first tab, or opens one if no window is left.
- `common/.zsh/40-aliases.zsh`: bare `cdebug` uses `CDEBUG_DEFAULT_PROFILE`, else `kalpchitra`.
- `README.md` and the usage text updated. `deps.list` unchanged (no new dependency).
- Tests: new `tests/chrome-debug/profiles.sh` (macOS, Linux, WSL); `run.sh` gains attach checks and uses `--new` for its named profile; `fake_browser.py` serves activate and an empty page list.

**Before and after.** `profiles.sh` against the unfixed script: 7 passed, 25 failed. After: 32 passed, 0 failed. `run.sh` on Debian (container, aarch64): 65 passed, 0 failed. The first container run was cut off when OrbStack stopped; the rerun completed.

**Real Chrome on macOS 27.2.1** with a throwaway profile: attach brought Chrome in front of Finder, restored a minimised window, and opened a window when all were closed. The throwaway profile was removed.

**Stray profile.** `~/.chrome-debug-kalpchitracreations` was deleted at the reporter's request, after checking it had no sign-in, history, saved logins or running process.

**Behaviour change.** Creating a named profile now needs `--new`. `personal` on a machine with no such folder is now an error instead of opening `kalpchitracreations`.

**Residual risks.** Not run on WSL with Windows Chrome; Windows may flash the taskbar instead of raising the window. The "profile does not exist" message was never reproduced.

**Next step (reporter).** Set this machine's bare `cdebug` default: add `CDEBUG_DEFAULT_PROFILE=personal` to `~/.zshrc.local` (the agent's write was blocked by its permission check). Until then bare `cdebug` here stops with an error and creates nothing.

Verification:
- PASS: tests/chrome-debug/profiles.sh (before the fix) — Repro: 7 passed, 25 failed
- PASS: tests/chrome-debug/profiles.sh with Homebrew bash and /bin/bash — 32 passed, 0 failed on both
- PASS: tests/chrome-debug/run.sh and profiles.sh in debian:stable-slim — 65 passed, 0 failed; 32 passed, 0 failed
- PASS: real Chrome: chrome-debug -d <throwaway> open / --open, behind Finder, minimised, no windows — Chrome became frontmost each time; window state normal afterwards
- PASS: zsh -ic 'cdebug --status personal' — Resolves to ~/.chrome-debug-personal
- PASS: ./install.sh --check — All required dependencies are present

Outcome: fixed. Raw evidence: scratch/bugs/cdebug-personal-opens-wrong-profile/1796393152970-25329-fix-1.json.

- 2026-12-04T14:05:52.971Z — fix attempt 1: fixed.

- 2026-12-04T14:20:12.399Z — state FIXED → NEW — Reopened: review reviews/2026-12-04-cdebug-personal-opens-wrong-profile found five defects; WSL to be covered..

- 2026-12-04T14:20:12.504Z — fix started with Claude Code (calling agent).

### 2026-12-04T14:24:28.579Z · Claude Code · fix attempt 1

**Second round: the five review findings** (`reviews/2026-12-04-cdebug-personal-opens-wrong-profile/review.md`).
- An existing folder is checked before the email shorthand, the URL guess and `open` as a verb. `status`, `stop` and `--new` keep a literal `open` operand.
- `--new` with only a dotted word is refused and points to `--new -d <name>`.
- An unknown name with no profiles now prints the error and hint.
- Attach exits 1 when the window cannot be brought forward.
- `--help` prints the variable's name. On WSL the attach message mentions the taskbar.

**Tests.** `profiles.sh` extended (22 failures before, 78 passed after); new `wsl.sh` runs the WSL paths against stand-ins for `cmd.exe`, `wslpath`, `powershell.exe` and `chrome.exe`; `run.sh` covers failed activation.

**WSL.** Simulated only: there is no route from this Mac to the WSL machine. Real Windows Chrome, its window focus and real PowerShell output are unverified.

**Not changed.** Profiles literally named `list`, `ls`, `status`, `stop` or `kill` still need `-d <name>`; those words were verbs before this bug.

**Next step (reporter).** After pulling on WSL: `bash bugs/cdebug-personal-opens-wrong-profile/wsl-live-check.sh`. It uses a throwaway profile and asks whether the window came forward; if not, it tries an AppActivate fallback so the follow-up knows what works. Dry-run passed on Linux.

Verification:
- PASS: tests/chrome-debug/profiles.sh before this round — 56 passed, 22 failed (the review findings reproduced)
- PASS: profiles.sh on macOS (bash 5, /bin/bash) and Ubuntu 24.04 — 78 passed, 0 failed
- PASS: tests/chrome-debug/wsl.sh on Ubuntu 24.04, without and with jq — 41 passed, 0 failed (simulated Windows)
- PASS: tests/chrome-debug/run.sh on Ubuntu 24.04 — 69 passed, 0 failed
- PASS: run.sh and profiles.sh with WSL_DISTRO_NAME set — 69 and 78 passed
- PASS: real Chrome on macOS: chrome-debug -d <throwaway> open from behind Finder — exit 0; Chrome frontmost; profile removed
- PASS: wsl-live-check.sh dry run on Linux with the stand-in browser — 8 passed; throwaway profile removed

Outcome: fixed. Raw evidence: scratch/bugs/cdebug-personal-opens-wrong-profile/1796394268578-55599-fix-1.json.

- 2026-12-04T14:24:28.579Z — fix attempt 1: fixed.

- 2026-12-04T15:42:48.886Z — inspect started with Codex (calling agent).

- 2026-12-04T15:44:26.604Z — inspect attempt 1: reproduced.

- 2026-12-04T15:44:26.605Z — Inspection dependencies and evidence indexed.

- 2026-12-04T15:44:42.948Z — state FIXED → NEW — Reopened after independent review reproduced status and stop selecting the wrong profile. See the newest section of the December 4 review..

- 2026-12-04T16:49:51.640Z — state NEW → FIXED — Manual fix after the third review pass; the fourth pass verified all five findings (profiles.sh 139/137, run.sh 100, wsl.sh 49 with and without jq). Live Windows focus still unverified: see reviews/2026-12-04-cdebug-personal-opens-wrong-profile/review.md.

