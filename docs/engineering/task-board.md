# Task board

Status values: `todo` · `active` · `done` · `blocked`.
Agent/model columns record what actually ran. "Lead" is the orchestrating session (Claude Fable 5.2).
Subagent commit trailers name the model that wrote the code.

## Current milestone: Phase 6 — stabilisation (blocked on manual validation)

| ID    | Objective | Owner | Status |
|-------|-----------|-------|--------|
| P6-M1 | Run the rest of the manual matrix in `docs/testing.md` (partly done on screen by the lead, 2026-12-14) | User | active |
| P6-F1 | Fix failures from P6-M1; decide activating vs non-activating panels (ADR 0001) | Lead + platform agent | blocked on P6-M1 |
| P6-T1 | Move drag pipeline / default layout / tab logic into DeskCore and test them | implementation agent | todo |
| P6-D1 | Multi-display: per-display placement UI, hot-plug tests | platform + implementation | todo |
| P6-P1 | Measure idle CPU/memory with the desktop visible | Lead | todo |

## Completed

| ID    | Objective | Agent role | Model / effort | Result |
|-------|-----------|------------|----------------|--------|
| P0-E1 | Inspect directory, git, toolchain, SDKs | Lead | fable | done |
| P0-R1 | Desktop-layer window research | macOS Platform Research | opus / high | done — `research/P0-R1-desktop-window.md` |
| P0-R2 | SwiftPM-only build/test/bundle/sign recipe | Toolchain & Packaging | sonnet / medium | done — `research/P0-R2-toolchain-packaging.md` |
| P0-A1 | Consolidate research, choose architecture, ADRs 0001/0002 | Lead | fable | done |
| P1-I1 | Desktop host app, scripts | Lead | fable | done (commit 04a9f53) |
| P1-Q1 | Independent review of the desktop engine | Independent QA & Review | opus / high | done — `reviews/P1-Q1-desktop-engine.md`, findings fixed |
| P2-I1 | Terminal: SwiftTerm, sessions, tabs | Lead | fable | done |
| P3-I1 | Widget engine: registry, edit mode, persistence | Lead | fable | done |
| P4-W1 | Clock + scratchpad | Swift Implementation | sonnet / medium | done, merged |
| P4-W2 | System monitor | Swift Implementation | opus / medium | done, merged |
| P4-W3 | Devices, SSH, reachability | Networking & SSH | opus / high | done, merged |
| P4-W4 | Launcher + command palette + hot key | Swift Implementation | opus / medium | done, merged |
| P5-I1 | Settings, login item, desktop integration info, icon | Lead | fable | done |
| P4-Q2 | Correctness review of integrated build | Independent Code Review | opus / high | done — `reviews/P4-reviews.md`, High/Medium fixed |
| P6-V1 | On-screen validation with synthetic input; four defects fixed | Lead | fable | done — `docs/testing.md` |
| P7-I1 | SSH aliases, AI Chat, Spotify, Media Player, themes | Lead | fable | done |
| P7-S1 | Security review of P7 code | Security | opus | done — `reviews/P7-reviews.md`, findings fixed |
| P7-Q1 | Correctness review of P7 code | Independent Code Review | opus | done — `reviews/P7-reviews.md`, one Low left open |
| P8-I1 | Right-click widget menu; open-source repo setup (licence, CODEOWNERS, CI, branch protection, Claude review workflows) | Lead | fable | done; widget menu not yet confirmed on screen |
| P4-S1 | Security review | Security | opus / high | done — `reviews/P4-reviews.md`, High/Medium fixed |

Not instantiated: a separate Architecture agent (the lead made the architecture decisions from the
research), UI/UX, Performance and Documentation agents (work done by the lead or folded into the
implementation briefs).

## Notes for the next session

- `main` is protected: changes go through pull requests that need the code owner's approval
  and a green `Build and test` check. The owner can bypass for their own pull requests.
- Agent worktrees and their merged branches remain under `.claude/worktrees/` (ignored by git);
  they can be removed with `git worktree remove --force <path>` and `git branch -d <branch>`.
- desk has never been started against the real data directory. `scripts/run.sh` does that.
