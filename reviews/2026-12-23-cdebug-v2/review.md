# Review of `cdebug` v2

## 2026-12-23 · Final check (Claude Code): ready to commit

**All five findings are fixed. Nothing new found.** I reread the full diff against the first pass.
In a temporary home, `start ..`, `..x`, `'we ird'` and `.hidden` exit 2 with no launch.
`start nope </dev/null` exits 1 in 0.02 seconds with the `--create` hint.
`help bogus` points to `cdebug help`, and a bare existing name suggests `cdebug start`.
`parse_v2` runs before `find_chrome`, but every function it calls is defined above it.
`resolve_win_userprofile` was moved up for that reason.

**Verification.** On macOS, [profile tests](../../tests/chrome-debug/profiles.sh) passed **190/190** under
Bash 5 and `/bin/bash` 3.2. In `debian:bookworm-slim` under OrbStack, profiles passed **190/190**,
[run.sh](../../tests/chrome-debug/run.sh) **141/141** and [wsl.sh](../../tests/chrome-debug/wsl.sh) **52/52**.
`bash -n` (both versions), `git diff --check` and `./install.sh --check` were clean. No new dependency.

Nothing pending.

## 2026-12-23 · Fixes and verification (Codex)

All five findings are addressed in the [launcher](../../common/.local/bin/chrome-debug),
[help and usage guide](../../README.md), and regression tests.

- Explicit and default profile names use the same validation. Directory selection requires
  `--dir PATH`. The [profile tests](../../tests/chrome-debug/profiles.sh) cover leading dots,
  spaces, dotted names, and an invalid configured default.
- A missing profile prompts only on a terminal. An explicit no cancels with exit 0.
  Timeout, EOF, invalid input, and missing profiles in unattended runs exit 1.
  `start --create` and `open --create` permit scripted creation and preserve first-window sign-in.
- A known bare profile gets a `cdebug start` suggestion, including profiles on the Windows side
  of WSL. Leading start options such as `--url` and `--port` work with the default profile.
- Directory, port, status, and account-label hints use the active interface. Unknown help topics
  point back to `cdebug help`. The guide documents both named zsh shortcuts.

The macOS profile suite passed **190/190** under both system Bash 3.2 and Homebrew Bash 5.
Terminal checks covered yes, no, empty input, EOF, and a **60.0-second** timeout.
With an open pipe and no input, the launcher exited 1 in **0.04 seconds**.
The [Linux session suite](../../tests/chrome-debug/run.sh) passed **141/141**, including
v2 attach and its URL hint. The [simulated WSL suite](../../tests/chrome-debug/wsl.sh)
passed **52/52**. Both ran in Debian under OrbStack with stand-in browsers.
Both Bash syntax checks, the installer dependency check, and `git diff --check` passed.

**Next steps.** Pramit owns commit and push.

## 2026-12-23 · First pass (Claude Code): uncommitted working tree

**Fix two P2s before committing.** The v2 design holds up: there is a command in the first position, a profile is never guessed to be a URL or a URL a profile, and status and stop take one literal operand. v2 reuses the legacy resolution and launch code without branching it, and the legacy interface is unchanged. Two findings need a small fix. Three more are polish.

Reviewed: [launcher](../../common/.local/bin/chrome-debug) blob `bdc746b`, the [alias](../../common/.zsh/40-aliases.zsh), [README](../../README.md) and the [profile tests](../../tests/chrome-debug/profiles.sh), as the uncommitted diff on top of `e44f2d8`.

| Priority | Finding | Evidence | Suggested fix |
| --- | --- | --- | --- |
| P2 | **`..` and `..x` are taken as paths, so Chrome can open on any existing directory.** The v2 name check (line 343) rejects only `/`, `\` and `:`. The shared resolver (line 713) treats any `..*` as a path relative to the working directory. | In a temporary home, `cdebug start ..` run from `cwd/sub` launched the stub browser with `--user-data-dir=…/cwd` and no prompt, because the directory exists. From `$HOME` this would be `/Users`. `cdebug start ..work` offered to create `cwd/sub/..work`. `cdebug start 'we ird'` is accepted too. | In `parse_v2`, accept a name only if it matches the legacy safe set and does not start with a dot: `''\|.*\|*[!A-Za-z0-9_@.,+-]*) v2_error …`. A directory goes through `--dir`. Add `..`, `..x` and a name with a space to `profiles.sh`. |
| P2 | **When stdin is not a terminal, the prompt waits 60 s and then exits 0 with nothing started.** This affects agents and scripts. The bug kit tells agents to use cdebug for repro, and they run without a TTY. | `sleep 70 \| cdebug start nope` blocked for the full 60 s, printed "No response within 60 seconds", and returned `rc=0`. A caller running `cdebug start x && …` carries on as if Chrome were up. | Prompt only when `[ -t 0 ]`. Otherwise exit 1 at once with "profile 'x' does not exist; run `cdebug start x` in a terminal to create it". A timeout or EOF also exits 1. Only an explicit "no" exits 0. For scripted creation and the tests, add `start --create`, which replaces `<<< yes` in `profiles.sh`. |
| P3 | **Old muscle memory fails with no hint.** `cdebug work`, `cdebug personal` (the form used in the earlier bug and reviews) and `cdebug --url X` or `cdebug --port N` all give "unknown command" and exit 2. | Reproduced all three. | If the unknown word names an existing profile folder, say `Did you mean "cdebug start work"?`. If the first argument starts with `-` and is not `-h`, `--help` or `--version`, treat it as `start` with that option. That matches the help ("Start or focus your default profile"). |
| P3 | **Some hints still give legacy syntax to v2 users.** Examples are `Specify an explicit directory: chrome-debug -d <path>` (line 735), `Pick another port: chrome-debug -p <port>` (903) and `Inspect with: chrome-debug --status` (2175). They work, but they teach the old interface. | Read. | Add a `hint()` helper that prints the v2 form when `V2_COMMAND` is set. The attach message at line 2131 already does this. |
| P3 | **Small wording issues.** `cdebug help bogus` says `Try "cdebug help help"`. The README dropped every mention of `cdebug-kalpchitra` and `cdebug-dsn`, which still exist. | Reproduced and read. | Clear `V2_COMMAND` before the unknown-topic error. Add one README line on the two aliases. |

**What I checked and found sound.** The legacy loop is skipped (`set --`), and all v2 state goes through the existing validation for ports, names and attributes. `set` never opens Chrome. `--port` is still range-checked, and `99999` is refused. Status and stop on a missing profile exit 1 without prompting. Status, stop and set still reject extra operands. `list` takes no arguments. The prompt happens before the launch lock, and the post-lock "profile disappeared" guard is right. The sign-in page is added only when the folder is still missing at launch, and nothing on the v2 path runs `mkdir` on it first. A forced visible window on first sign-in is documented in the help. The changes are bash 3.2 safe: `read -t`, `+=` on arrays, and no associative arrays. The legacy WSL live check (`wsl-live-check.sh`, DOT-1) calls `chrome-debug` without `--v2`, so v2 does not affect it.

**Verification.** `profiles.sh` passed 167/167 with both bash 5 and `/bin/bash` 3.2 on macOS. `bash -n` on both versions and `git diff --check` were clean. `run.sh` and `wsl.sh` skipped because they need Linux `/proc`, and Docker was not running, so the changed attach message (line 2131) has no Linux run in this pass. I reproduced the edge cases in a temporary home with a stub browser.

**Next steps**

- **Fix author, before commit:** the two P2 rows, each with a regression case in `profiles.sh`. The P3 rows are cheap and can go in the same change.
- **Fix author, after the fix:** run `run.sh` and `wsl.sh` on Linux or in a container (`orb` or Docker) to cover the new attach hint.
- **Pramit:** commit and push once the above is done.
