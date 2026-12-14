# P1-Q1 — Independent review of the desktop engine (commit 04a9f53)

Reviewer: Independent QA & Review agent (opus, high effort), read-only, 2026-12-14.
Critical/High: none.

| # | Sev | Finding | Disposition |
|---|-----|---------|-------------|
| 1 | Med | `SIG_IGN` for SIGTERM/SIGINT is inherited across `exec`; shells in the terminal would ignore Ctrl-C/`kill` (confirmed with a C test) | **Fixed**: no-op handler instead of `SIG_IGN` (handlers reset on exec) |
| 2 | Med | Activating desk on click may end Show Desktop / click-to-reveal (plausible) | **Open** — manual test M-14; `--nonactivating` exists as fallback |
| 3 | Med | Status item can be hidden (notch, Settings › Menu Bar); after "Hide desk" nothing is reachable | **Fixed**: reopening desk.app un-hides; status item forced visible |
| 4 | Low | Single-instance check via LaunchServices can race | **Fixed**: `flock` on a lock file |
| 5 | Low | A 200 ms Space-change reassert cancelled a pending 750 ms display-change one | **Fixed**: latest deadline wins |
| 6 | Low | `--exit-after-diagnostics` could hang; relative diagnostics path resolves against `/` | **Fixed** |
| 7 | Low | `desk.icns` copied but no `CFBundleIconFile` | Deferred until an icon exists |
| 8 | Low | `stop.sh` matched other users' processes | **Fixed** (`-U`) |
| 9 | Low | Clamped panels stayed shrunk | **Superseded**: layout frames are stored separately and never rewritten by clamping |
| 10 | Low | SIGHUP not handled | **Fixed** |
| – | Info | Borderless `NSPanel.canHide` relies on an undocumented default | **Fixed**: set explicitly |

Confirmed correct by the reviewer at runtime: collection-behaviour combination is legal, level
resolves to desktopIcon + 1, `isFloatingPanel` must precede `level`, `hidesOnDeactivate` must be
set to false, `panel.screen` fallback logic.
