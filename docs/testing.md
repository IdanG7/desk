# Testing

## Automated

`scripts/test.sh` — 174 Swift Testing cases in `Tests/DeskCoreTests` (all passing, 2026-12-14).
They cover DeskCore only: layout persistence and recovery, grid/placement/frame-edit geometry,
shell launch environment, clock scheduling, scratchpad storage, system-metric arithmetic, command
matching and hot-key modelling, launcher config, device validation, SSH argument construction,
ssh -G output parsing and the reachability scheduler.

There are no automated GUI tests. The app target is verified by compiling without warnings and by
the scripted checks below.

## Scripted checks performed (no human interaction)

| Check | Method | Result |
|-------|--------|--------|
| App bundle builds, signs, launches | `scripts/build.sh`, `codesign --verify`, `open` | Passed |
| Panels sit at desktopIcon + 1 | `CGWindowListCopyWindowInfo` from another process | Passed |
| Activation policy is accessory | diagnostics snapshot | Passed |
| Single instance | second launch with same data dir exits | Passed |
| SIGTERM quits cleanly, layout saved | `scripts/stop.sh`, inspect JSON | Passed |
| Terminal runs a real login shell in a pty | `--selftest-terminal-input` writing `tty`, `$TERM`, login flag | Passed |
| Child does not inherit ignored SIGINT | `trap -p INT` in the shell | Passed |
| No orphaned shells after quit / after `kill -9` | `ps` before and after | Passed |
| Layout and widget config survive restart | edit JSON, relaunch, compare | Passed |
| All six widget types instantiate | diagnostics snapshot + in-process PNG render | Passed |
| System monitor values vs `vm_stat`, `pmset`, `df`, `uptime` | throwaway probe by the implementing agent | Passed (see P4-W2 notes) |
| TCP probe: refused / reachable / no route / timeout / cancel, no fd leak | localhost + TEST-NET probes by the implementing agent | Passed |
| Terminal program cannot read the clipboard (OSC 52 query) | typed `printf '\e]52;c;?\a'; read` in the shell | Passed (empty reply) |
| SSH button launches `/usr/bin/ssh` as a tab | `--selftest-connect-device` against 127.0.0.1:1 | Passed (ssh ran, exited 255, tab kept) |
| Hostile host in `devices.json` (`-oProxyCommand=…`) | same hook | Passed (no process started) |
| Idle cost, release build, 30 s, desk on a non-visible Space | `ps`, `top` | ≈0–0.4 % CPU, 35 MB footprint (98 MB RSS) |

The idle figure was taken while desk's Space was not visible; repeat it with the desktop showing.

## Manual desktop matrix

Nobody has run these yet. Mark each **Passed / Failed / Not tested / Blocked**.
Start with `scripts/run.sh`. If anything traps you: menu bar grid icon › Quit, or `scripts/stop.sh`.

### Desktop layer

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| M-1 | Launch; go to a normal (non-fullscreen) desktop Space | Six widgets visible on the wallpaper | Not tested |
| M-2 | Open any app window and drag it over the widgets | App window is above desk everywhere | Not tested |
| M-3 | Click the system monitor, then the launcher's + tile | Clicks register on first click | Not tested |
| M-4 | Click in the terminal and type `ls` ↩ | Input goes to the shell; menu bar shows desk's menus | Not tested |
| M-5 | ⌘-Tab to another app and back to typing there | desk is not in the ⌘-Tab list; other app works normally | Not tested |
| M-6 | Click empty wallpaper between widgets | Behaves as without desk (click-to-reveal if enabled) | Not tested |
| M-7 | Mission Control (⌃↑), then leave it | Widgets stay on the desktop, are not shown as windows | Not tested |
| M-8 | Switch Spaces left/right | Widgets present on every desktop Space | Not tested |
| M-9 | Enter and leave a fullscreen app | Widgets absent in the fullscreen Space, intact afterwards | Not tested |
| M-10 | Show Desktop (F11 or spread gesture) | App windows slide away, widgets stay | Not tested |
| M-11 | Stage Manager on | Widgets visible and clickable | Not tested |
| M-12 | Lock and unlock; sleep and wake | Widgets in place; clock correct; terminal sessions alive | Not tested |
| M-13 | Menu bar › Hide desk, then Show desk; also hide, then open desk.app again | Widgets disappear / return | Not tested |
| M-14 | With Show Desktop active, click a widget, then type in the terminal | Note whether windows come back. If they do, try `scripts/run.sh -- --nonactivating` and compare | Not tested |
| M-15 | In another app press ⌘⌥H (Hide Others) | Widgets stay | Not tested |
| M-16 | Overlap a desk widget with an Apple desktop widget (if you use them) | Apple's widget is on top | Not tested |
| M-17 | Connect / disconnect an external display | Widgets stay reachable on the built-in display | Not tested |
| M-18 | Quit from the menu bar; quit with ⌘Q while desk is active | desk exits; desktop is the ordinary one | Not tested |

### Terminal

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| T-1 | Run `vim`, `top`, `tmux` (if installed), `python3` | Full-screen apps draw and respond correctly | Not tested |
| T-2 | Select text with the mouse, ⌘C, ⌘V | Copy and paste work | Not tested |
| T-3 | ⌘T twice, ⌘⇧[ and ⌘⇧], click tabs, ⌘W | Tabs switch; running programs keep running in background tabs | Not tested |
| T-4 | Start `top`, enter Edit Layout, resize the terminal, Done | `top` reflows; session uninterrupted | Not tested |
| T-5 | ⌘+ / ⌘− / ⌘0 | Text size changes and persists after restart | Not tested |
| T-6 | Type `exit` in the last tab | Tab closes; "No sessions" with a New Shell button | Not tested |
| T-7 | Run `sleep 100`, press Ctrl-C | Interrupted | Not tested |
| T-8 | Remove the terminal widget in edit mode while a session runs | Confirmation is shown; processes end after confirming | Not tested |
| T-9 | Run `claude` or another TUI you use daily | Works as in your usual terminal | Not tested |

### Widgets and layout

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| W-1 | Menu bar › Edit Layout; drag a widget; drag each edge and corner | Moves/resizes, snaps to 10 pt grid, respects minimum size, stays on screen | Not tested |
| W-2 | Toggle Snap in the edit toolbar and drag again | Free positioning | Not tested |
| W-3 | Gear on a widget: change background opacity; change a widget option | Applies live | Not tested |
| W-4 | Add Widget › Scratchpad (twice), type different text in each | Independent notes | Not tested |
| W-5 | Quit and relaunch | Positions, sizes, options and both notes restored | Not tested |
| W-6 | In normal mode try to drag a widget | It does not move; terminal selection works instead | Not tested |
| W-7 | Clock: wait for a minute boundary; toggle seconds and 24-hour in settings | Correct time, updates on the boundary | Not tested |
| W-8 | Launcher: + to add apps, click to launch, right-click to remove / reorder | Works | Not tested |
| W-9 | Scratchpad: type, undo (⌘Z), find (⌘F) | Work; typing does not reach the terminal | Not tested |
| W-10 | Menu bar › Reset Layout… | Confirmation, then default layout | Not tested |

### Devices and SSH

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| D-1 | Fresh start | Three devices, each "Not configured", SSH unavailable | Not tested |
| D-2 | Set up the Raspberry Pi with its real host and user; Save | State becomes "SSH reachable" or "SSH unreachable" with a reason and a time | Not tested |
| D-3 | First LAN check | macOS may ask for Local Network access for desk; allow it | Not tested |
| D-4 | Click SSH | New terminal tab running `ssh`; password / passphrase / host-key prompts appear there | Not tested |
| D-5 | Configure a device with only an `~/.ssh/config` alias | Reachability resolves through `ssh -G`; SSH connects with your config | Not tested |
| D-6 | Enter an invalid host (`-oProxyCommand=x`, `a b`) | Rejected with a message; SSH disabled | Not tested |
| D-7 | Configure a wrong port or a powered-off machine | "SSH unreachable" (never "offline"); checks back off | Not tested |
| D-8 | Leave it running 10 minutes with a device configured | Checks happen about once a minute; no CPU or fan activity | Not tested |

### Command palette and settings

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| P-1 | Press ⌃⌥Space in another app | Palette appears with the cursor in the field | Not tested |
| P-2 | Type part of an app name, ↩ | App launches and comes to the front | Not tested |
| P-3 | Esc | Palette closes; the previous app has focus again | Not tested |
| P-4 | "SSH to …", "Add Clock", "Edit Layout", "New Terminal Tab" | Each does what it says | Not tested |
| P-5 | Settings › change the shortcut; try one that is taken | New shortcut works; a taken one is refused with a message | Not tested |
| P-6 | Settings › Launch desk at login, then log out and in | desk starts (uses `SMAppService`; untested with an ad-hoc signed build) | Not tested |
