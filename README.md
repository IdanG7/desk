# desk

A native macOS desktop layer. desk puts interactive widgets on the desktop itself: above the
wallpaper, below every application window. Minimise or close your apps and you are back at desk.

| Widget | What it does |
|---|---|
| **Terminal** | A login shell in a real pseudo-terminal ([SwiftTerm](https://github.com/migueldeicaza/SwiftTerm)), with tabs |
| **Devices** | Your machines, with SSH reachability and one-click `ssh` into a terminal tab |
| **AI Chat** | claude.ai or chatgpt.com, signed in with your own account |
| **Media Player** | A video page (YouTube, streaming sites) or a local file, picture-in-picture style |
| **Spotify** | Now playing and transport controls for the Spotify app |
| **System Monitor** | CPU, memory, storage, battery, network, uptime |
| **Clock**, **Scratchpad**, **Launcher** | Time and date, autosaved notes, your favourite apps |

Plus a command palette (⌃⌥Space), a layout editor with grid snapping, and themes for the widget
frames (border, corner radius, tint).

Personal tool: local-first, no accounts of its own, no telemetry. Public macOS APIs only; it
changes no system settings, and quitting it leaves the ordinary desktop exactly as it was.

## Status

**v0.1 development build**, written for one Mac (macOS 26, a single display, dark appearance).

- 205 unit tests cover the logic: layout geometry, persistence, SSH argument and config
  generation, navigation policies, parsing.
- The core flows have been exercised on a real desktop: terminal input and shortcuts, edit mode,
  persistence across restarts, device setup and SSH, the command palette, settings.
- Not yet tested: Mission Control and Spaces behaviour, sleep/wake, external displays, signing in
  inside the AI Chat widget, playback on sites other than YouTube. See
  [docs/testing.md](docs/testing.md) for the row-by-row record and
  [docs/known-limitations.md](docs/known-limitations.md) for what is known not to work.

There is no notarised download; you build it yourself.

## Build and run

Requires macOS 26 and the Xcode Command Line Tools. Full Xcode is not needed.

```
git clone https://github.com/IdanG7/desk.git
cd desk
scripts/run.sh            # build build/desk.app and launch it
scripts/stop.sh           # quit
scripts/test.sh           # unit tests (do not use bare `swift test`)
scripts/build.sh release  # optimised build
```

The bundle is ad-hoc signed, so macOS asks again for permissions (Local Network, controlling
Spotify) after each rebuild.

## Using it

desk has no Dock icon and never owns the menu bar; while a widget has keyboard focus the menu bar
keeps showing the previous app's menus. Its shortcuts still work:

| Shortcut (with a widget focused) | |
|---|---|
| ⌘E | Edit Layout |
| ⌘, | Settings |
| ⌘Q | Quit desk |
| ⌃⌥Space (anywhere) | Command palette |

- **Menu bar item (grid icon)**: hide/show desk, edit layout, add widgets, palette, settings,
  quit. Menu-bar managers that collapse icons may hide it; right-clicking a widget shows the
  same menu (Option-right-click on web and text widgets, which have menus of their own). Opening `desk.app` again brings a
  hidden desk back.
- **Edit Layout**: drag widgets to move, drag edges or corners to resize, × to remove, gear for
  per-widget settings. *Add Widget* is in the toolbar at the top. *Done* returns to normal mode,
  where widgets are fixed and fully interactive.
- **Terminal**: ⌘T new tab, ⌘W close tab, ⌘⇧[ / ⌘⇧] switch tabs, ⌘+ / ⌘− / ⌘0 text size,
  ⌘C / ⌘V copy and paste.
- **Devices**: *Set up* opens the editor (host or `~/.ssh/config` alias, user, port, identity
  file). The terminal icon opens a tab running the system `ssh`; passwords, passphrases and
  host-key prompts are answered there. Saving a device also publishes it as an SSH alias, so
  `ssh desktop-pc` works in any terminal (see below). A name your own `~/.ssh/config` already
  defines is never reused.
- **AI Chat**: pick Claude or ChatGPT under the widget's gear. Links in answers open in your
  default browser.
- **Media Player**: paste a page address and press Return, or use the folder button for a file.
  The address bar appears only while the pointer is over the widget.
- **Appearance**: Settings › Appearance has presets and controls for border, corners and tint.

## What it touches on your Mac

| | |
|---|---|
| `~/Library/Application Support/desk/` | layouts, settings, devices, scratchpad notes |
| `~/.ssh/desk_hosts` | `Host` aliases for configured devices; rewritten by desk |
| `~/.ssh/config` | one `Include desk_hosts` line added at the top, once (a non-empty config is first copied to `config.before-desk`) |
| `~/Library/WebKit/local.desk/` | cookies and site data of the AI Chat and Media widgets |

Network use: TCP reachability checks and SSH sessions to the devices you configure, the web
sites you open in the AI Chat and Media widgets, and Spotify cover art. Nothing else.

desk never stores passwords or key material, never changes host-key checking, and never accepts
host keys for you. The full model is in [docs/security.md](docs/security.md).

To remove it: quit desk, delete `build/desk.app` and the paths above, and remove the `Include`
line from `~/.ssh/config`.

## Documentation

| | |
|---|---|
| [docs/architecture.md](docs/architecture.md) | how it is built |
| [docs/development.md](docs/development.md) | build, diagnostics, adding a widget |
| [docs/testing.md](docs/testing.md) | automated tests and the desktop test matrix |
| [docs/known-limitations.md](docs/known-limitations.md) | what does not work or is unverified |
| [docs/security.md](docs/security.md) | security model |
| [docs/roadmap.md](docs/roadmap.md) | phases and what is next |
| [docs/decisions/](docs/decisions) | architectural decision records |
| [AGENTS.md](AGENTS.md) | rules for contributors and coding agents |

## Contributing and licence

See [CONTRIBUTING.md](CONTRIBUTING.md); report security problems privately as described in
[SECURITY.md](SECURITY.md). desk is released under the [MIT License](LICENSE).
