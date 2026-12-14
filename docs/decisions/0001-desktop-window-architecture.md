# ADR 0001 — Desktop window architecture

Status: accepted (2026-12-14). Evidence: `docs/engineering/research/P0-R1-desktop-window.md`.

## Decision

1. **One borderless `NSPanel` per widget**, not one full-screen host window per display.
2. **Level = `CGWindowLevelForKey(.desktopIconWindow) + 1`.**
3. **Collection behaviour** `[.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]`.
4. **Activation policy `.accessory`** (`LSUIElement`), with a menu bar status item as escape hatch.
5. **Panels are ordinary activating windows by default**: clicking a widget makes desk the active
   application. `--nonactivating` switches to `.nonactivatingPanel` for comparison.

## Why

**Per-widget panels.** A full-screen host must either swallow every click on the desktop
(`ignoresMouseEvents = false`), which breaks Finder icons and click-wallpaper-to-reveal, or rely on
per-pixel transparency hit-testing, which regressed in macOS 26.3 RC. With one window per widget the
window server does hit-testing by window frame: clicks on empty desktop go to Finder/the wallpaper
exactly as without desk, and each widget gets key focus independently. This is also what Apple's own
desktop widgets do (one Notification Center window each, measured on this Mac).
Cost: edit-mode affordances (grid, guides) need a separate temporary overlay window, and widget
drag/resize moves real windows.

**desktopIcon + 1.** At `.desktopWindow` Finder's full-screen desktop window is above us and takes
all clicks. +1 is above Finder, below Apple widgets (+2) and all normal windows (0).
Measured: desk's panel appears at icon+1 in `CGWindowListCopyWindowInfo`.

**Activating panels.** Typing into a widget while another application still looks frontmost is
misleading, and a non-activating key panel leaves the other app's menu bar in place, draws controls
as inactive and opens alerts behind other apps. Activating on click mirrors what happens when you
click the Finder desktop. Because desk is `.accessory` and every panel is at the desktop level,
activation raises nothing above other apps' windows. The trade-off: clicking a widget deactivates
the previously frontmost app. This is the item most likely to be revisited after daily use, hence
the launch switch.

## Rejected

- `.normal` level + `orderBack`: joins window cycling and Exposé; other windows can go beneath it.
- Full-screen host per display: see above.
- Übersicht-style hover-toggled `ignoresMouseEvents`: implicated in accidental reveal-desktop.
- Any private API (`_cornerMask`, Dock symbols, CGS space calls).

## Not yet verified by hand

Everything in `docs/testing.md` marked *Not tested*. In particular click delivery on a desktop
Space, Show Desktop, Mission Control, Stage Manager and display hot-plug.
