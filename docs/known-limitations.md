# Known limitations

## Not yet verified

No interactive GUI behaviour has been observed by a person. Everything marked *Not tested* in
[testing.md](testing.md) is an open question, most importantly:

- click and keyboard delivery to panels on a normal desktop Space;
- behaviour under Show Desktop, click-wallpaper-to-reveal, Mission Control, Stage Manager;
- whether activating desk on click (the default) ends Show Desktop — if so, use
  Settings › "Keep the current app active when clicking a widget" (or `--nonactivating`);
- edit-mode drag/resize feel, the settings popover, the command palette's focus handling;
- launch at login with an ad-hoc signed build.

## Platform

- **Apple's desktop widgets are above desk.** They sit one window level higher; overlapping areas
  show Apple's widget. Keep them apart, or hide Apple's in System Settings › Desktop & Dock.
- **desk does not hide Finder's desktop icons or Apple's widgets itself.** The supported switches
  are in System Settings › Desktop & Dock; Settings shows their state and opens that pane. Changing
  them programmatically would mean writing undocumented preferences.
- **Fullscreen Spaces show no widgets** (by design: `.fullScreenNone`).
- **Clicking a widget makes desk the active app** by default, like clicking the Finder desktop.
- **No reveal/Show Desktop notification exists**, so desk cannot react to it.
- macOS 26.3 RC had a hit-testing regression for transparent borderless windows (fixed in 26.3).
  desk avoids full-screen transparent windows, but rounded corners still depend on it.

## Features

- **Dark appearance only.** Colours are fixed; there is no light theme or theme editor yet.
- **Single display in practice.** Widgets carry a display id and are clamped when a display
  disappears, but new widgets always go to the primary display, there is no UI to move a widget to
  another display, and hot-plug is untested.
- **One layout.** Profiles are not implemented.
- **No visible grid, alignment guides or undo** in edit mode. Snap is 10 pt.
- **Terminal sessions are not restored** after quitting; tabs are not persisted. No colour-scheme
  or font-family setting yet (size only).
- **Opening SSH with no terminal widget** creates one with a shell tab plus the SSH tab.
- **Hidden widgets**: `isVisible` exists in the layout file but has no UI.
- **System monitor**: network byte counters available to an unprivileged process are 32-bit and
  rounded to 1 KiB, so rates move in ~1 KB steps; traffic through a VPN interface is counted twice.
  No GPU, temperature or fan data (they need private or privileged interfaces). The no-battery
  path is untested on this hardware.
- **Devices**: with a plain host, `Host *` rules in `~/.ssh/config` (e.g. ProxyJump) apply to the
  session but not to the reachability check. Aliases that use ProxyJump/ProxyCommand show
  "Reachability unknown". Edits to files pulled in by `Include` are noticed after up to 15 minutes.
  The remote-directory option depends on the device's OS label being a POSIX system.
- **Launcher**: dragging a tile out to Finder does nothing.
- **Command palette**: a failed app launch only beeps. Finder itself is not in the app list.
- **Snapshots** (`--snapshot-dir`) cannot capture background blur or terminal text.

## Build

- Requires network access for the first `swift build` (fetches SwiftTerm).
- `swift test` must be run through `scripts/test.sh`.
- The app is ad-hoc signed and not notarised: fine for a locally built app, not distributable.
- desk is an accessory app, so the menu bar keeps showing the previous app's menus while a
  widget has keyboard focus. desk's shortcuts (⌘T, ⌘W, ⌘E, ⌘, , ⌘Q…) still work.
- Menu-bar managers that collapse status items can hide desk's menu bar item.
- AI Chat widget: each one runs WebKit helper processes (roughly 500 MB for claude.ai).
  Sign-in inside the widget has not been tested; "Sign in with Google" may be refused.
  Voice input is unavailable (microphone requests are denied).
- Media Player: sites that require Widevine DRM (and possibly FairPlay sites such as
  Netflix) are untested and may refuse to play in an embedded view. MKV, AVI and WebM
  files are not playable. Some YouTube videos forbid embedding and show an error.
- The theme's corner radius rounds the widget surface and border, not the content: at
  large radii a terminal's or web page's square corners can show inside the border.
