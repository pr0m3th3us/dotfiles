# Review of the cdebug profile fix

## 2026-12-04 · Fourth pass (Claude Code): the fix round after the third pass

**Lift the hold.** The launcher changed after the third pass (blob `17d4bdd` → `473cc8b`). The live check and the three test suites changed too. That round left no entry in the bug log, so this section records it. All five findings are fixed, and each one has a regression case. No new defect was found. Live Windows focus is still unverified.

| Finding | Now | Checked by |
| --- | --- | --- |
| P1 Status and stop pick the wrong profile | Status and stop take at most one literal operand and never guess a URL. A verb word after an explicit action is an operand, and a second action is refused as conflicting. A name with no folder is refused before dispatch ([launcher](../../common/.local/bin/chrome-debug), lines 213–227 and 433–466). | With `personal` as the default in a temp home: `--stop work.prdo` and `--stop personl` exit 1 with "no profile named". `--status stop` and `--status status` report the folder with the literal name. `--status personal extra`, `stop --status` and `--stop -d personal personal` are all refused. |
| P1 The tab ID ends up inside the PowerShell command | `bring_forward` accepts only `^[A-Za-z0-9_-]+$`. `cdp_win` passes the URI in `CDP_URI` through `WSLENV`, and the command text contains only the validated port and method (lines 549–583 and 1793–1806). | Called `cdp_win` with a stub `powershell.exe` and the path `…/x');Start-Process calc;('`. The payload appears only in `CDP_URI`, never in the command arguments. A bad method or port returns 2. `wsl.sh` adds four crafted-ID checks. |
| P2 The live check can delete a real profile | Unique name `cdebug-livecheck-$$-$RANDOM`, a case-insensitive preflight, and an abort if step 1 does not refuse. Cleanup deletes only `*/.chrome-debug-$NAME` ([live check](../../bugs/cdebug-personal-opens-wrong-profile/wsl-live-check.sh)). | Read. `bash -n` is clean with `/bin/bash` 3.2. The script still does not confirm that the listener is Windows Chrome, which I accept for a manual check. |
| P2 Without `jq`, attach opens a blank tab | The order is `jq`, then `python3`, then an awk scanner that tracks strings and brace depth. Unparseable input fails and never opens a blank tab. `python3` is listed as the fallback user in `deps.list` (lines 1704–1790). | On the awk path alone: a `}` title gives `ID:AAA`, an escaped `\"}` gives `ID:B`, a list with no pages gives `NONE`, and garbage or truncated JSON returns 1. `run.sh` covers the python3 and awk paths. `wsl.sh` passes without `jq`. |
| P3 The suggested creation command fails | With `-d`, a URL-shaped name or unusual characters, the hint is `--new -d '<name>'`, quoted for the shell (lines 1336–1344). | `-d missing.prod` → `chrome-debug --new -d 'missing.prod'`. |

**Verification.** `profiles.sh` passed 139/139 on macOS with both bash 5 and `/bin/bash` 3.2, and 137/137 on Ubuntu 24.04 (container). `run.sh` passed 100/100 on Ubuntu. `wsl.sh` passed 49/49 on Ubuntu with a stand-in `/mnt/c`, both with and without `jq`. `git diff --check`, `bash -n` and `./install.sh --check` (jq required ✔, python3 optional ✔) are clean.

**Nit, not blocking.** `missing.prod --new` is refused with the generic hint `--new -d <name>`, not the concrete `--new -d 'missing.prod'`.

**Next steps**

- **Pramit, after this is pushed and pulled on WSL:** run `bash bugs/cdebug-personal-opens-wrong-profile/wsl-live-check.sh` and confirm foreground activation and restoring a minimized window. If either fails, reopen the bug with the output.
- **Pramit, on this Mac:** add `CDEBUG_DEFAULT_PROFILE=personal` to `~/.zshrc.local`. It is still not set.

## 2026-12-04 · Third pass (Claude Code): the re-review's findings checked against the working tree

**Keep the hold.** No code has changed since the re-review below: the launcher is still blob `17d4bdd`. All five findings in that re-review reproduce. I agree with four of the five severities and downgrade the live-check finding. One related gap is added to P1 #1. The original bug (`personal` opening `kalpchitracreations`) remains fixed.

| Priority | Finding | Evidence from this pass |
| --- | --- | --- |
| P1 | **Status and stop pick the wrong profile** (re-review P1 #1). | Temporary home with `personal`, `stop`, `status`, `open` and `work.prod`, and the default set to `personal`. `--stop work.prdo` and `--status stop` both reported on `personal` and exited 0. `--status status` reported on `personal`. `--status personal extra` dropped `extra` with no error. **New:** `--stop personl`, which has no folder, exits 0 with "No session was running for 'personl'". Launch refuses an unknown name, but the check runs after the status and stop dispatch ([launcher](../../common/.local/bin/chrome-debug), lines 1517–1534). The fix for status and stop: take exactly one literal operand, refuse a name with no folder, and reject extra operands or a second action. |
| P1 | **The tab ID ends up inside the PowerShell command** (re-review P1 #2). | Calling `cdp_win` with a stub `powershell.exe` and the ID `x');Start-Process calc;('` produced `-Uri 'http://127.0.0.1:9222/json/activate/x');Start-Process calc;('').Content`. That is a separate statement. Exploiting it needs a hostile listener on the port and a bare-port attach, which does not check who owns the endpoint (lines 1721 and 1732). The fix is cheap. In `bring_forward`, accept only an ID matching `^[A-Za-z0-9_-]+$`. In `cdp_win`, pass the URI to PowerShell as an argument (`-Command '& { param($u) … }' "$uri"`) instead of interpolating it. `open_tab` is already safe because `urlencode` encodes `'`. |
| P2 | **The live check can delete a real profile** (re-review P1 #3, downgraded). | The preflight compares names case-sensitively, and `/mnt/c` is case-insensitive. The trigger is an existing folder whose name differs only in case from `cdebug-livecheck`, which is unlikely. The real flaw is that step 1 only counts a failure when it attaches instead of refusing. Step 2 then adopts that folder, and the `EXIT` trap deletes it. Fix: exit immediately if step 1 does not refuse, and allocate a unique name such as `cdebug-livecheck-$$-$RANDOM`. I don't consider concurrent runs of a manual, interactive check a real risk. |
| P2 | **Without `jq`, attach opens a blank tab** (re-review P2). | Ran the awk fallback on `[{"id":"AAA","title":"Notes on } in bash","type":"page",…}]`. It found no ID, so `bring_forward` would open `about:blank`. This affects only machines without `jq`. Fix: when `jq` is missing, use `python3 -c 'import json…'`, and if that is missing too, try to activate before opening a new tab. Any new tool must go in `deps.list` (Rule 1). |
| P3 | **The suggested creation command fails** (re-review P3). | `-d missing.prod` suggests `chrome-debug --new missing.prod`, which exits 1 with "--new needs a profile name". When the name was given with `-d` or contains a dot, the hint should be `--new -d 'missing.prod'`. |

**Verification.** `profiles.sh` passed 78/78 on macOS, and `git diff --check` and `bash -n` (bash 5 and `/bin/bash` 3.2) were clean. `wsl.sh` and `run.sh` skipped on this Mac because they need Linux `/proc`, so this pass has no Linux or WSL run. I reproduced the selector cases through the CLI in temporary homes, the PowerShell case with a stub `powershell.exe` that records its command, and the brace case on the awk program itself. Real Windows Chrome focus remains unverified.

**Next steps**

- **Fix author, before merge:** the five rows above. Add regression cases to `profiles.sh`: a dotted typo, a verb-shaped name, an unknown name and an extra operand for both status and stop, each with a stand-in default that must survive. Add a rejected tab ID to `wsl.sh`, and a `}` title to the no-`jq` path in `run.sh`. Then rerun all three suites on Linux.
- **Pramit, after the fix is pulled on WSL:** run the corrected `wsl-live-check.sh` and confirm foreground activation and restoring a minimized window.
- **Pramit, on this Mac:** `CDEBUG_DEFAULT_PROFILE=personal` in `~/.zshrc.local`. It is still not set.

## 2026-12-04 · Independent re-review after the five fixes

**Hold the change.** The original `personal` case selects the right folder, and all 78 profile assertions passed on macOS. Three issues still warrant a hold.

| Priority | Finding | Requested correction |
| --- | --- | --- |
| P1 | **Status and stop can act on another profile.** In a temporary home containing `work.prod`, `stop` and the default `personal`, `--stop work.prdo` reported a stop operation on `personal` and exited 0. The dotted typo became a URL, which stop ignored. Separately, `--status stop` also entered the stop path for `personal`, because the second word overwrote the action. The fixture had no running session. With an active default, the same branch requests its termination. [Launcher](../../common/.local/bin/chrome-debug) (lines 252–263, 396–426 and 1462–1496) | Give status and stop one literal profile operand. Reject extra or conflicting actions before dispatch. Cover a dotted typo and a listed verb-shaped name with an active stand-in default, asserting that it survives. |
| P1 | **A Windows attach puts the returned tab ID into PowerShell command text.** The new focus path uses the ID from the DevTools response as a URL path. The WSL transport interpolates that path into a PowerShell command. A bare-port attach accepts an answering endpoint even when its owning browser is unknown. On the PowerShell transport, a malformed ID can therefore change the command that runs as the Windows user. This finding comes from tracing the code. [Launcher](../../common/.local/bin/chrome-debug) (lines 480–483, 1606–1616 and 1728–1732) | Pass the URI as data through a fixed PowerShell command and validate or encode the tab ID as one path segment. Cover rejection of invalid IDs with a transport stub. |
| P1 | **The WSL live check can delete an existing profile.** It compares a fixed name against list output case-sensitively, then stops by name and deletes the resolved directory on exit. On a case-insensitive temporary volume, an existing `.chrome-debug-CDEBUG-LIVECHECK` passed the preflight because its displayed case differed. The lowercase path resolved to that same directory. The first unexpected launch result only increments a failure counter, so the script continues. Two concurrent checks can also share the fixed name. [Live check](../../bugs/cdebug-personal-opens-wrong-profile/wsl-live-check.sh) (lines 11–45) | Atomically allocate a unique test directory on the Windows profile volume and keep its exact path for cleanup. Abort on an unexpected precondition or failed stop. Verify that the listener belongs to Windows Chrome before recording a Windows focus result. |

Two smaller corrections also have reproducible cases.

- **P2 · Attach can open a blank tab when a page already exists.** Without `jq`, the fallback splits the tab list on every closing brace. With one valid page titled `Notes on } in bash`, the focus function requested a new blank tab and returned success. Use a JSON parser and reserve the new-tab fallback for a successfully parsed list containing zero pages. [Launcher](../../common/.local/bin/chrome-debug) (lines 1604–1618)
- **P3 · The suggested creation command can fail.** With no `missing.prod` folder, `-d missing.prod` recommends `--new missing.prod`. Running that command exits 1 and asks for `--new -d <name>`. Emit a shell-quoted explicit selector in the original diagnostic. [Launcher](../../common/.local/bin/chrome-debug) (line 1532)

**Verification.** Reviewed launcher blob `17d4bdd92df98dbba0120ca2fbd309ea8ea59f56`. The macOS profile suite passed 78/78 with normal process visibility (76/78 in the sandbox). Selector checks used temporary homes. The fallback check exercised the working-tree focus function with a stubbed tab list. The case-insensitive preflight check used a temporary directory and read-only status. The Linux integration and simulated WSL suites skipped on this Mac. The prior review records their Ubuntu results. Live Windows focus remains unverified.

**Next steps**

- **Fix author, before merge** — correct the launcher and live-check findings above and add the regression cases.
- **Pramit, after the live-check correction is available on WSL** — verify foreground activation and restoration of a minimized Windows Chrome window.
- **Pramit, for bare `cdebug` on this Mac** — set `CDEBUG_DEFAULT_PROFILE=personal` in `~/.zshrc.local` if that is the desired default. Explicit `cdebug personal` already selects it.

## 2026-12-04 · Follow-up: five findings fixed

All five findings are corrected in the [launcher](../../common/.local/bin/chrome-debug), each with regression cases. The hold can lift for macOS and Linux. Windows Chrome on WSL is tested only against a simulated Windows side.

| Finding | Reproduced | Correction |
| --- | --- | --- |
| P1 `open` as a profile name | yes | `status`, `stop` and `--new` keep the literal operand. When launching, `open` on its own selects a folder of that name; `open personal` and `personal open` stay verb forms. |
| P2 email-shaped and dotted names | yes | An existing folder is checked before the email shorthand and before URL inference. Tests drive every name `--list` prints through status, stop and launch. `--new` with only a dotted word is now refused and points to `--new -d <name>`. |
| P2 silent exit with no profiles | yes | The empty enumeration succeeds; the error and `--new` hint print. |
| P2 failed activation exits 0 | by test | Attach exits 1 when activation, or opening the replacement window, fails. |
| P3 help expands the variable | yes | The help prints the name `CDEBUG_DEFAULT_PROFILE`. |

On WSL the attach message now says the window was activated and to check the taskbar, because Windows may not let a background process take the foreground.

**Verification.** `profiles.sh` failed 22 checks before the change and passes 78 after, on macOS (bash 5 and 3.2) and Ubuntu 24.04. New [`wsl.sh`](../../tests/chrome-debug/wsl.sh), simulated Windows: 41 passed, with and without `jq`. `run.sh` on Ubuntu: 69 passed. `run.sh` and `profiles.sh` also pass with WSL detection on. On macOS, attach with a real Chrome exited 0 and brought it in front of Finder.

**Next steps**

- **Pramit, on the WSL machine, after this is pushed and pulled:** run `bash bugs/cdebug-personal-opens-wrong-profile/wsl-live-check.sh` ([script](../../bugs/cdebug-personal-opens-wrong-profile/wsl-live-check.sh)). If a window does not come forward, reopen the bug with the output.
- **Pramit, on the Mac:** set `CDEBUG_DEFAULT_PROFILE=personal` in `~/.zshrc.local` (still not set).

## 2026-12-04 · Original review

**Hold the fix.** The reported `personal` case now selects its existing folder, and the alias accepts a machine-specific default. The broader promise that a name printed by `list` selects that profile still fails. [Bug report](../../bugs/cdebug-personal-opens-wrong-profile/bug.md)

## Findings

| Priority | Finding and evidence | Correction |
| --- | --- | --- |
| P1 | A profile named `open` used to be selectable by name. The new parser consumes `open` as a verb everywhere. In a temporary home with both `open` and `personal` listed and the alias default set to `personal`, `--status open` reported `personal`. The same parser feeds `--stop open`, so it can close the default browser session. | Preserve the literal operand for status and stop. When launching, resolve a sole existing profile named `open` to its folder and keep the documented `open personal` and `personal open` forms. |
| P2 | Listed email-shaped and dotted names also select other profiles. With `user@example.com`, `user`, and `work.prod` listed, status selected `user` for the first and the configured default for the last. The email domain is stripped before checking the folder, and the URL heuristic runs before profile resolution. These paths predate the fix. | Check the literal folder before email shorthand or URL inference. Exercise the CLI with names obtained from actual list output. |
| P2 | In a fresh temporary home, an unknown name exited 1 with empty stdout and stderr. The directory loop returns 1 on an unmatched glob. With `pipefail` and `errexit`, the launcher exits while building the name list, before printing the error or the `--new` hint. | Make an empty enumeration succeed. Test a first invocation with zero profiles and assert both the diagnostic and the creation hint. |
| P2 | An attach whose activation request fails still exits 0. With a page returned by the tab list and a failing activation response, the attach function printed “Could not bring its window forward” and returned success. Callers cannot detect a failed `--open` through its exit status. | Return a failure status when the activation or fallback window creation fails, and cover that path in the attach tests. |
| P3 | With the override unset, `--help` prints “cdebug alias sets it to , else kalpchitra”. The help heredoc expands the variable even though the text is explaining its name. | Print the literal name `CDEBUG_DEFAULT_PROFILE` in the help text. |

The relevant code is in the [launcher](../../common/.local/bin/chrome-debug). The [profile tests](../../tests/chrome-debug/profiles.sh) check four handpicked list names and exercise the unknown-name diagnostic with an existing profile.

## Verification

The profile suite passed 32/32 with normal macOS process visibility. An initial sandboxed run missed two stub-launch assertions. The selector and empty-home findings above were reproduced through the CLI with temporary homes. The activation failure used the working-tree attach functions and a stubbed DevTools response. The stop consequence follows from the shared parser and was checked using the read-only status command.

`git diff --check` passed. The [integration suite](../../tests/chrome-debug/run.sh) skipped on macOS because it requires Linux `/proc`. The Debian integration results and live macOS window checks are from the fix report. Windows Chrome on WSL remains unverified for window focus.

## Next steps

- **Fix author, before closing the bug:** correct the five findings, add the regression cases, and update the fix record with the results.
- **Pramit, for bare `cdebug` on this machine:** set `CDEBUG_DEFAULT_PROFILE=personal` in `~/.zshrc.local` as recorded in the bug. Explicit `cdebug personal` works independently of that setting.
