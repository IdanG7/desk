# desk — engineering guidance

desk is a native macOS desktop layer: widgets (terminal, devices, system monitor, …) that live on
the desktop, above the wallpaper and below every application window. Personal tool, single user,
local-first. Swift 6, AppKit for OS integration, SwiftUI for widget content, SwiftPM only.

## Commands

```
scripts/build.sh [debug|release]   # swift build + assemble and sign build/desk.app
scripts/run.sh [debug|release]     # build, stop any running instance, launch
scripts/stop.sh                    # ask a running desk to quit (SIGTERM)
scripts/test.sh                    # unit tests (do NOT use bare `swift test`, see ADR 0002)
scripts/clean.sh
```

There is no Xcode on this machine; `xcodebuild` is unavailable. XCTest does not exist — use Swift
Testing (`import Testing`).

## Layout

- `Sources/DeskCore` — logic with no UI: models, persistence, validation, geometry, state machines.
  Everything here must be unit-testable. No AppKit views, no SwiftTerm.
- `Sources/desk` — the app: `Application/` (lifecycle, menus), `Desktop/` (panel + engine),
  later `Widgets/`, `Services/`.
- `Tests/DeskCoreTests` — Swift Testing suites.
- `Support/Info.plist` — bundle metadata. `scripts/` — the only supported build path.
- `docs/` — architecture, ADRs (`docs/decisions`), testing matrix, limitations, engineering state
  (`docs/engineering`). Read `docs/architecture.md` and the ADRs before structural changes.

## Rules

- Public macOS APIs only. No private API, no SIP/Gatekeeper changes, no injection into Finder/Dock,
  no root. If a behaviour is impossible with public API, document it in
  `docs/known-limitations.md` instead of working around it.
- Desktop panels stay at `DesktopPanel.desktopLevel`. Never use a floating/always-on-top level.
- The menu bar status item must always be able to hide and quit desk.
- No fake data in production code. If a value is unavailable, show it as unavailable.
- Never log terminal input/scrollback, scratchpad text, passwords or key material.
- SSH is launched with an argument vector, never a shell string. Do not disable host-key checking.
- Swift 6 strict concurrency: UI state on `@MainActor`; do not silence diagnostics with
  `@unchecked Sendable` / `nonisolated(unsafe)` without a written reason.
- Do not mark GUI behaviour as verified unless it was observed. `docs/testing.md` records
  Passed / Failed / Not tested / Blocked honestly.
- Keep docs in step with the code; do not describe unimplemented features as done.
- Git: local commits only, conventional messages (`feat(desktop): …`), no force-push, no remotes.
