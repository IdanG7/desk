# P0-R1 — Desktop-layer window behaviour (macOS 26.6)

Performed by: macOS Platform Research agent (opus, high effort), 2026-12-14.
Consolidated by the lead. Evidence tags: **DOC** (SDK header / Apple docs), **SRC** (open-source
implementation), **EMP** (measured on this Mac), **ASM** (assumption), **HYP** (hypothesis).

## Window levels measured on this machine (EMP)

`CGWindowLevelForKey(.desktopWindow)` = -2147483623, `.desktopIconWindow` = -2147483603 (desktop + 20).

| Layer            | Occupant                                                         |
|------------------|------------------------------------------------------------------|
| desktop − 3      | Window Server backstop                                           |
| desktop − 2      | "Wallpaper" process                                              |
| desktop − 1      | Dock `Wallpaper-<UUID>` windows                                  |
| desktop + 1      | Unnamed full-screen Dock window (purpose unknown, HYP)           |
| desktopIcon + 0  | Finder desktop window (full screen, even with icons hidden)      |
| desktopIcon + 1  | Small Window Server windows — **and the level desk uses**        |
| desktopIcon + 2  | Apple desktop widgets (Notification Center), one window each     |
| 0 (`.normal`)    | Ordinary application windows                                     |

## Findings

1. **Level.** A window at `.desktopWindow` receives no clicks: Finder's full-screen desktop window
   sits above it (SRC: Plash, quietdesk). `desktopIcon + 1` is above Finder and below Apple widgets
   and every normal window; Plash (browsing mode) and macterm use it (SRC). `.normal` + `orderBack`
   is wrong: it joins window cycling/Exposé and other windows can go beneath it (ASM).
2. **Keyboard focus.** A borderless window must override `canBecomeKey` (SRC, all implementations).
   `.nonactivatingPanel` lets a panel be key without activating the app (DOC, NSWindow.h) — the
   frontmost app keeps the menu bar, controls draw inactive, modal alerts open behind other apps.
   `NSPanel.isFloatingPanel` rewrites `level`, so it must be set before the level (SRC: quietdesk).
   A bare SwiftPM executable has activation policy `.prohibited` (EMP); `.accessory` must be set
   (equivalent to `LSUIElement`). `activate(ignoringOtherApps:)` is deprecated since macOS 14;
   `activate()` is cooperative and not guaranteed (DOC). Without `acceptsFirstMouse`, the first
   click only focuses (SRC: Plash #101).
3. **Collection behaviour.** `.stationary` = "Unaffected by exposé. Stays visible and stationary,
   like desktop window" (DOC). `[.canJoinAllSpaces, .stationary, .ignoresCycle]` is what Übersicht,
   macterm and quietdesk use (SRC). `.fullScreenNone` keeps it out of fullscreen Spaces (SRC: Plash).
4. **Show Desktop / click-wallpaper-to-reveal.** Stationary desktop-level windows stay on screen
   during a reveal (SRC: quietdesk, self-reported on 26.6). A click that lands on our window does
   not trigger reveal; a click that falls through to the wallpaper does. There is no public
   notification for a reveal. This Mac has `EnableStandardClickToShowDesktop=1`, Stage Manager off,
   `StandardHideDesktopIcons=1` (EMP). Stage Manager behaviour is unverified.
5. **Spaces / fullscreen.** `.canJoinAllSpaces` shows the window on every Space (SRC). In a
   fullscreen Space a desktop-level window is behind the app anyway (ASM).
6. **Displays.** Re-layout on `NSApplication.didChangeScreenParametersNotification` (debounced — it
   fires repeatedly while displays settle) and on wake (SRC). `CGDirectDisplayID` is not stable
   across sleep on Apple Silicon (SRC: Übersicht #522/#547); persist
   `CGDisplayCreateUUIDFromDisplayID`. `screen.frame` vs `visibleFrame` differ by the menu bar
   (982 vs 949 pt here, EMP).
7. **Resets.** Wake and screen changes can change frames; re-assert level and frame afterwards.
8. **Host architecture.** A full-screen host with `ignoresMouseEvents = false` swallows every click,
   including on transparent pixels — this blocks Finder icons and click-to-reveal. With the default,
   only *fully* transparent pixels pass through, and that path regressed in 26.3 RC (Apple forum
   814798, FB21879057). Apple's widgets and macterm use one window per widget.
9. **Private API seen in the wild — do not copy:** macterm `_cornerMask`, quietdesk's Dock symbol
   for re-triggering reveal.

## Unverified (needs manual GUI testing)

- Clicks reach a panel at desktopIcon + 1 with Finder icons shown and hidden.
- Typing into a key non-activating panel while another app is frontmost (IME, Cmd-key routing).
- Show Desktop (F11 / gesture), click-to-reveal, Mission Control, Stage Manager, fullscreen Spaces.
- Sleep/wake and display hot-plug: level, frame, UUID mapping.
- Overlap with Apple widgets at desktopIcon + 2.
- That Dock/Finder restarts leave our level intact.

## Sources

- SDK headers: `MacOSX26.2.sdk` — `NSWindow.h`, `NSApplication.h`, `NSRunningApplication.h`, `CGWindowLevel.h`
- Plash (fork abdusco/Plash @d9ac1bb): `DesktopWindow.swift`, `Events.swift`, `Utilities.swift`
- Übersicht: `UBWindow.m`, `UBScreensController.m`, issues #507, #522, #547
- macterm @56a8e4b: `Macterm/Views/DesktopWidgetWindows.swift`
- quietdesk @85ca85e: `docs/FEASIBILITY.md`, `OverlayWindow.swift`
- Apple Developer Forums thread 814798
