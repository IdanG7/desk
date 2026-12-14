# Architecture

## Shape

```
                         ┌───────────────────────────── desk (executable) ─────────────────────────────┐
 main.swift → AppDelegate│ AppServices ── TerminalSessionStore, DeviceService, CommandCenter, …         │
                         │ DesktopEngine ── DesktopPanel × N        (AppKit: levels, Spaces, displays)  │
                         │ WidgetManager ── WidgetHost × N ── WidgetController (one per widget instance)│
                         │ StatusItemController, MainMenu, AuxiliaryWindow, Settings                    │
                         └──────────────────────────────────┬──────────────────────────────────────────┘
                                                            │ depends on
                         ┌──────────────────────────────────▼──────────────────────────────────────────┐
                         │ DeskCore (library): models, JSON persistence, geometry, validation,          │
                         │ state machines, formatting. No UI. Everything unit-tested lives here.        │
                         └──────────────────────────────────────────────────────────────────────────────┘
```

Dependency direction is one-way: `desk → DeskCore`. Widgets depend on `Widgets/Core` and
`AppServices`, never on each other; cross-widget actions go through `AppServices`
(e.g. the devices widget opens an SSH tab with `services.openInTerminal`).

## Desktop layer

One borderless `DesktopPanel` (an `NSPanel`) **per widget**, at window level
`desktopIconWindow + 1`: above the wallpaper and Finder's desktop window, below Apple's desktop
widgets and every application window. Collection behaviour
`[.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]`; activation policy `.accessory`.
Rationale and alternatives: [ADR 0001](decisions/0001-desktop-window-architecture.md).

`DesktopEngine` creates panels, hides/shows them, and re-applies the level and placement after
display changes, wake and Space switches (debounced). It knows nothing about widgets.

## Widgets

- `WidgetDescriptor` — static description of a type (id, name, sizes, factory).
- `WidgetRegistry` — the registered descriptors; `WidgetCatalog` registers the built-ins.
- `WidgetInstance` (DeskCore) — persisted placement + type-erased `config` (`JSONValue`).
- `WidgetController` — the live object for one instance: owns its content view and runtime work;
  `start()` / `stop()` bracket its lifetime.
- `WidgetHost` — instance + panel + `WidgetContainerView` (surface, content, edit overlay).
- `WidgetManager` — the layout: add/remove/move/resize, edit mode, persistence.

A controller's content view is created once and only re-parented. Moving, resizing, entering edit
mode or SwiftUI re-rendering never recreates it.

**Edit mode** shows an `EditOverlayView` above each widget's content. It takes all mouse input, so
drags never reach a terminal or text view. Move/resize arithmetic (`FrameEdit`), snapping (`Grid`)
and clamping (`Placement`) are pure functions in DeskCore.

**Coordinates.** Layout frames are relative to the display's full frame with a top-left origin
(`DisplayGeometry` converts to AppKit global coordinates). Panels are clamped to the display's
visible frame when placed, but the stored frame is never rewritten by clamping, so a temporary
smaller display does not permanently rearrange the desktop. Displays are identified by
`CGDisplayCreateUUIDFromDisplayID`, never by index or `CGDirectDisplayID`.

## Terminal

`TerminalSession` owns a SwiftTerm `LocalProcessTerminalView` and its child process.
`TerminalSessionStore` keeps sessions per widget instance, independent of any view;
`TerminalHostView` (an `NSViewRepresentable`) merely parents the session's view. Sessions end with
SIGHUP, then SIGKILL after 2 s; at quit the pty closing hangs up the foreground process group.
Child processes are started from an argument vector (`ProcessLaunch`), never a shell string.

## Persistence

`~/Library/Application Support/desk/` (override with `DESK_DATA_DIR` for development):

```
settings.json            DeskSettings
devices.json             registered devices
layouts/default.json     DeskLayout (widget instances + config)
scratchpads/<id>.txt     scratchpad text, one file per instance
backups/                 unusable files moved here instead of being overwritten
.lock                    single-instance flock
```

All documents are `VersionedDocument`s handled by `JSONStore`: atomic writes, schema version check,
migration hook, and recovery — a malformed or too-new file is moved to `backups/` and defaults are
used. Nothing secret is stored: no passwords, no key material.

## Concurrency

Swift 6 language mode. UI and model state are `@MainActor`. Background work (metrics sampling,
reachability, app catalogue) runs off the main actor and publishes `Sendable` values back.
Every controller cancels its timers and tasks in `stop()`.
