---
id: DOT-1
title: Run WSL live check for cdebug personal fix (P2)
status: OPEN
due: 2026-12-05
time: '11:00'
duration: 15
created: 2026-12-04
updated: 2026-12-04
updated_by: antigravity
host: mac
sources: [bugs/cdebug-personal-opens-wrong-profile/wsl-live-check.sh, bugs/cdebug-personal-opens-wrong-profile/bug.md, reviews/2026-12-04-cdebug-personal-opens-wrong-profile/review.md]
google_task: X21MdVVzNGtMYXd0NHN1eg
google_event: lrevvvgvgpg6h84rvu8rada1u8
google_list: '@default'
---

# DOT-1: Run WSL live check for cdebug personal fix (P2)

## Summary

Priority: P2
On WSL, after pulling: run `bash bugs/cdebug-personal-opens-wrong-profile/wsl-live-check.sh`.
It is the only test against real Windows Chrome and checks that the window comes to the front, including from minimized.
If either focus check fails, note whether the AppActivate fallback works and reopen the bug.

## Details

- **Priority:** P2
- **Live check script:** [bugs/cdebug-personal-opens-wrong-profile/wsl-live-check.sh](bugs/cdebug-personal-opens-wrong-profile/wsl-live-check.sh) — creates a unique throwaway profile, launches Windows Chrome, verifies `--list` and `--status`, tests bringing Chrome forward from behind and from minimized (trying `AppActivate` as a diagnostic fallback if needed), and deletes the throwaway profile on exit.
- **Bug record:** [bugs/cdebug-personal-opens-wrong-profile/bug.md](bugs/cdebug-personal-opens-wrong-profile/bug.md) — currently `FIXED`, with live Windows focus unverified; reopen if either check fails.
- **Code review:** [reviews/2026-12-04-cdebug-personal-opens-wrong-profile/review.md](reviews/2026-12-04-cdebug-personal-opens-wrong-profile/review.md) — fourth pass cleared all code findings while leaving real Windows Chrome focus to this check.
- **Sync prerequisite:** Push local commit `73bced3` (rebasing onto `origin/main` commit `4473421`) from Mac before pulling on WSL.

## Log

- 2026-12-04 (antigravity): Created.
- 2026-12-04 (antigravity): Pushed to Google: task created, event created.
