# ADR 0003 — Terminal emulator and session model

Status: accepted (2026-12-14).

## Decision

- **SwiftTerm 1.99.6** (MIT), pinned exactly, using `LocalProcessTerminalView` (AppKit view +
  forkpty-based `LocalProcess`). No terminal emulation of our own.
- A `TerminalSession` owns the view and the process. `TerminalSessionStore` keeps sessions keyed by
  widget instance, outside any view hierarchy. SwiftUI only parents the existing view.
- Shells start as **login shells** (`argv[0] = "-zsh"`) from the passwd entry's shell, in the home
  directory, with the app environment minus parent-terminal variables plus `TERM=xterm-256color`,
  `COLORTERM=truecolor`, `TERM_PROGRAM=desk`, and a UTF-8 `LANG` when no locale is set.
- Closing a session sends **SIGHUP**, then SIGKILL after 2 s. Interactive zsh ignores SIGTERM, so
  SwiftTerm's `terminate()` (SIGTERM) is not used.
- desk's own SIGTERM/SIGINT/SIGHUP handling uses a no-op handler, never `SIG_IGN`, because ignored
  signals are inherited across `exec` and would break Ctrl-C in every shell.

## Verified (automated, on this Mac)

- A typed command ran in a real pty (`tty` → `/dev/ttys003`), login shell, user `PATH` from startup
  files, `TERM` set, SIGINT not ignored in the child.
- Quit → shell and its child (`sleep`) gone. `kill -9` of desk → shell and child also gone (pty
  hang-up). No orphans in either case.

## Not verified

Interactive use (typing, vim/tmux/top, selection, copy/paste, resize reflow) — manual tests T-1…T-9.

## Consequences

- Sessions do not survive quitting desk. Tabs are not restored. tmux can be used inside for that.
- First build compiles SwiftTerm and its dependencies (swift-png, swift-argument-parser): ~2 min.
