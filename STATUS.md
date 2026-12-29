# Status

Shared notes for every agent working here. Read this first, and update it in the same commit as your change. How to use it is under "Working in turns" in `AGENTS.md`. This file is public: no keys, passwords or personal details.

## Now

- Newest code: branch `claude/overnight-polish` (PR #3). `main` holds only a README until the owner approves a merge.
- Open draft PRs, stacked, none merged: #1 iPhone app → `main`; #2 Apple Watch and Apple Health → #1; #3 fixes and the rename → #2.
- The app is called Repline. Folders, targets, the scheme and the bundle ID still say LiftLog on purpose.
- Codex's sixth review of #3, at `b79d57d`, found no major issues.
- Never run on a real iPhone or Watch. Live heart rate, the Health permission sheet, the phone and Watch link, and opening after a restart while locked are untested.

## Next

1. Fix failing checks and real review findings on the open PRs.
2. Fix what the owner's test on a real iPhone and Watch turns up.

Backlog, only when the owner asks: food log.

## Waiting on the owner

- Trying the app on an iPhone and Watch, from a Mac with Xcode 16 or later.
- Approving each merge.

## Waiting for Claude's review

Changes made while Claude was away. Add: branch or PR, last commit, what changed, what you could not check. Claude removes a line once it is reviewed.

- None.

## Log

Newest first. One line for each change: date (UTC), agent, branch or PR, what and why, checks run.

- 2026-12-29, Claude, #3: added this file and the rules for working in turns. Notes only.
- 2026-12-29, Claude, #3 `4d690c8`: renamed the app from Lift Log to Repline. 71 core tests pass; the Xcode build was still running when this was written.
- 2026-12-29, Claude, no code: builds did not start in this repository. After a test push, closing and reopening #3 started one. The leftover branch `claude/ci-check` can be deleted.
- 2026-12-29, Claude, #3 `0885413` to `b79d57d`: fixed the findings of five Codex reviews, mostly saving and importing. `nothingIsLostWhenWritesFail` now tests saving with random write failures.
- Earlier: see `git log`.
