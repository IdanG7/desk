# Development

## Requirements

macOS 26, Swift 6.2 from Xcode Command Line Tools. Full Xcode is not needed and not assumed
(see [ADR 0002](decisions/0002-packaging-without-xcode.md)).

## Commands

| Command | Effect |
|---------|--------|
| `scripts/build.sh [debug\|release]` | `swift build`, then assemble and ad-hoc sign `build/desk.app` |
| `scripts/run.sh [debug\|release] [-- args]` | build, stop a running instance, launch with `open` |
| `scripts/stop.sh` | SIGTERM the running desk and wait for it to exit |
| `scripts/test.sh [swift test args]` | unit tests with the flags Command Line Tools require |
| `scripts/clean.sh` | remove `build/` and `.build/` (never user data) |

`swift build` alone is fine for compile checks. Do not use bare `swift test`.

## Running against scratch data

```
open build/desk.app --env DESK_DATA_DIR=/tmp/desk-dev
```

keeps experiments away from `~/Library/Application Support/desk`. Two instances can run side by
side only with different data directories (the instance lock lives in the data directory).

## Launch arguments (diagnostics)

| Argument | Effect |
|----------|--------|
| `--nonactivating` | desktop panels take key focus without activating desk (ADR 0001) |
| `--diagnostics-file <abs path>` | after 4 s write a JSON snapshot: panels, levels, widgets, sessions |
| `--snapshot-dir <abs path>` | after 4 s render each widget to a PNG (in-process; no blur, no terminal text) |
| `--exit-after-diagnostics` | quit after the two above |
| `--edit` | start in layout edit mode |
| `--trace-focus <file>` | append activation, key-window and Command-key events to a file |
| `--no-hotkey` | do not register the global palette shortcut |
| `--selftest-connect-device <name>` | after 2 s open an SSH tab for the named device |
| `--selftest-terminal-input <text>` | type `<text>` + Return into the first terminal session after 2 s |

## Logs

```
log stream --predicate 'subsystem == "local.desk"' --level debug
```

Categories: lifecycle, desktop, display, terminal, devices, network, persistence, widgets, config.

## Adding a widget

1. Pure logic and Codable config → `Sources/DeskCore/<Area>/`, with tests.
2. `Sources/desk/Widgets/<Name>/`: a `WidgetController` with a static `descriptor`.
3. Register the descriptor in `Widgets/WidgetCatalog.swift`.
4. Add a slot to `WidgetManager.makeDefaultLayout()` only if it belongs on a fresh desktop.

## Uninstalling

Quit desk, delete `build/desk.app` (or wherever you copied it), delete
`~/Library/Application Support/desk`, and remove desk from System Settings › General › Login Items
if you enabled launch at login. desk changes no system settings and installs nothing else.
