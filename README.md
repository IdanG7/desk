# desk

A native macOS desktop layer. desk puts interactive widgets — a real terminal, your SSH devices,
a system monitor, a clock, scratchpads, an app launcher — on the desktop itself: above the
wallpaper, below every application window. Minimise or close your apps and you are back at desk.

Personal tool: local-first, no accounts, no telemetry, no network access beyond the SSH
reachability checks and SSH sessions you configure. Public macOS APIs only; it changes no system
settings and quitting it leaves the ordinary desktop exactly as it was.

Status: **v0.1 development build.** Everything compiles, unit tests pass, and non-GUI behaviour is
verified, but the interactive desktop behaviour has **not yet been validated by hand** — see
[docs/testing.md](docs/testing.md).

## Build and run

Requires macOS 26 and the Xcode Command Line Tools (full Xcode is not needed).

```
scripts/run.sh            # build build/desk.app and launch it
scripts/stop.sh           # quit
scripts/test.sh           # unit tests
scripts/build.sh release  # optimised build
```

## Using it

- **Menu bar item (grid icon)** — hide/show desk, edit layout, add widgets, command palette,
  settings, quit. It always works, whatever state the desktop is in. Opening `desk.app` again also
  brings a hidden desk back.
- **Edit Layout** — drag widgets to move, drag edges/corners to resize, × to remove, gear for
  per-widget settings (background opacity and the widget's own options). *Done* returns to normal
  mode, where widgets are fixed and fully interactive.
- **Terminal** — a login shell in a real pseudo-terminal (SwiftTerm). ⌘T new tab, ⌘W close tab,
  ⌘⇧[ / ⌘⇧] switch tabs, ⌘+ / ⌘− text size, ⌘C / ⌘V copy and paste.
- **Devices** — Desktop PC, Raspberry Pi and Home VPS start unconfigured. *Set up* opens the
  editor (host or `~/.ssh/config` alias, user, port, identity file). *SSH* opens a terminal tab
  running the system `ssh`; passwords, passphrases and host-key prompts are answered there.
- **Command palette** — ⌃⌥Space (changeable in Settings): launch apps, SSH to a device, add
  widgets, new terminal tab, edit layout, settings.

Data lives in `~/Library/Application Support/desk/`.

## Documentation

| | |
|---|---|
| [docs/architecture.md](docs/architecture.md) | how it is built |
| [docs/development.md](docs/development.md) | build, diagnostics, adding a widget, uninstalling |
| [docs/testing.md](docs/testing.md) | automated tests and the manual desktop test matrix |
| [docs/known-limitations.md](docs/known-limitations.md) | what does not work or is unverified |
| [docs/security.md](docs/security.md) | security model |
| [docs/roadmap.md](docs/roadmap.md) | phases and what is next |
| [docs/decisions/](docs/decisions) | architectural decision records |
| [AGENTS.md](AGENTS.md) | rules for contributors and coding agents |
