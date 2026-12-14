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


### On-screen session, 2026-12-14

Results marked other than "Not tested" below were observed by the lead session driving the
real desktop with synthetic mouse and keyboard events and reading screenshots (macOS 26.6,
one built-in display, Finder icons hidden, Stage Manager off). Synthetic input is not a
person at the keyboard: gestures, IME, and anything timing-sensitive remain untested.

Defects found and fixed in that session (each re-tested on screen afterwards):

1. No Command-key shortcut worked in any desk window (⌘T, ⌘W, ⌘V in the device editor…).
   Two causes: SwiftTerm's menu validation rejected desk's Shell actions, and an accessory
   app's windows are not offered the main menu's key equivalents. Windows now route them.
2. Clicking an empty scratchpad focused nothing; typing went to the previously focused widget.
3. A click on a widget did not always activate desk or make the panel key (seen once right
   after launch). Panels now claim focus on mouse-down.
4. `scripts/run.sh` could fail with LaunchServices error -600 when relaunching; it now retries.

Also observed: the menu bar item can be hidden by a menu-bar manager (it was off-screen on
this Mac); ⌘E and ⌘, work as alternatives while a widget is focused.

### Desktop layer

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| M-1 | Launch; go to a normal (non-fullscreen) desktop Space | Six widgets visible on the wallpaper | Pass (observed) |
| M-2 | Open any app window and drag it over the widgets | App window is above desk everywhere | Pass (System Settings and a Finder window stayed above) |
| M-3 | Click the system monitor, then the launcher's + tile | Clicks register on first click | Pass for Devices "Set up" and terminal "+"; launcher tile not tried |
| M-4 | Click in the terminal and type `ls` ↩ | Input goes to the shell; menu bar shows desk's menus | Pass for input. The menu bar keeps the previous app's menus: accessory apps have none (expectation was wrong) |
| M-5 | ⌘-Tab to another app and back to typing there | desk is not in the ⌘-Tab list; other app works normally | Not tested |
| M-6 | Click empty wallpaper between widgets | Behaves as without desk (click-to-reveal if enabled) | Pass (click-to-reveal triggered as usual) |
| M-7 | Mission Control (⌃↑), then leave it | Widgets stay on the desktop, are not shown as windows | Not tested |
| M-8 | Switch Spaces left/right | Widgets present on every desktop Space | Not tested |
| M-9 | Enter and leave a fullscreen app | Widgets absent in the fullscreen Space, intact afterwards | Not tested |
| M-10 | Show Desktop (F11 or spread gesture) | App windows slide away, widgets stay | Partial: with click-wallpaper reveal, widgets stay. F11 is not bound on this Mac; gesture not tried |
| M-11 | Stage Manager on | Widgets visible and clickable | Not tested |
| M-12 | Lock and unlock; sleep and wake | Widgets in place; clock correct; terminal sessions alive | Not tested |
| M-13 | Menu bar › Hide desk, then Show desk; also hide, then open desk.app again | Widgets disappear / return | Not tested |
| M-14 | With Show Desktop active, click a widget, then type in the terminal | Note whether windows come back. If they do, try `scripts/run.sh -- --nonactivating` and compare | Observed with click-wallpaper reveal: clicking widgets and typing does not end the reveal (activating panels) |
| M-15 | In another app press ⌘⌥H (Hide Others) | Widgets stay | Not tested |
| M-16 | Overlap a desk widget with an Apple desktop widget (if you use them) | Apple's widget is on top | Not tested |
| M-17 | Connect / disconnect an external display | Widgets stay reachable on the built-in display | Not tested |
| M-18 | Quit from the menu bar; quit with ⌘Q while desk is active | desk exits; desktop is the ordinary one | Pass for ⌘Q (no shells left behind); menu bar Quit not tried |

### Terminal

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| T-1 | Run `vim`, `top`, `tmux` (if installed), `python3` | Full-screen apps draw and respond correctly | Pass for `vim`; others not tried |
| T-2 | Select text with the mouse, ⌘C, ⌘V | Copy and paste work | Partial: ⌘V pass; mouse selection and ⌘C not tried |
| T-3 | ⌘T twice, ⌘⇧[ and ⌘⇧], click tabs, ⌘W | Tabs switch; running programs keep running in background tabs | Partial: ⌘T, ⌘W, "+" pass (after fix 1 below); tab switching keys not tried |
| T-4 | Start `top`, enter Edit Layout, resize the terminal, Done | `top` reflows; session uninterrupted | Not tested |
| T-5 | ⌘+ / ⌘− / ⌘0 | Text size changes and persists after restart | Partial: ⌘+ and ⌘0 pass; persistence not checked |
| T-6 | Type `exit` in the last tab | Tab closes; "No sessions" with a New Shell button | Not tested |
| T-7 | Run `sleep 100`, press Ctrl-C | Interrupted | Pass (exit status 130) |
| T-8 | Remove the terminal widget in edit mode while a session runs | Confirmation is shown; processes end after confirming | Not tested |
| T-9 | Run `claude` or another TUI you use daily | Works as in your usual terminal | Not tested |

### Widgets and layout

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| W-1 | Menu bar › Edit Layout; drag a widget; drag each edge and corner | Moves/resizes, snaps to 10 pt grid, respects minimum size, stays on screen | Partial: move, corner resize and snapping pass; edges, minimum size, screen bounds not tried |
| W-2 | Toggle Snap in the edit toolbar and drag again | Free positioning | Not tested |
| W-3 | Gear on a widget: change background opacity; change a widget option | Applies live | Not tested |
| W-4 | Add Widget › Scratchpad (twice), type different text in each | Independent notes | Not tested |
| W-5 | Quit and relaunch | Positions, sizes, options and both notes restored | Partial: position, size and one note restored |
| W-6 | In normal mode try to drag a widget | It does not move; terminal selection works instead | Not tested |
| W-7 | Clock: wait for a minute boundary; toggle seconds and 24-hour in settings | Correct time, updates on the boundary | Not tested |
| W-8 | Launcher: + to add apps, click to launch, right-click to remove / reorder | Works | Not tested |
| W-9 | Scratchpad: type, undo (⌘Z), find (⌘F) | Work; typing does not reach the terminal | Partial: typing pass (after fix 2 below); undo and find not tried |
| W-10 | Menu bar › Reset Layout… | Confirmation, then default layout | Not tested |

### Devices and SSH

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| D-1 | Fresh start | Three devices, each "Not configured", SSH unavailable | Pass |
| D-2 | Set up the Raspberry Pi with its real host and user; Save | State becomes "SSH reachable" or "SSH unreachable" with a reason and a time | Pass with host 127.0.0.1 ("SSH unreachable · just now"); no real device used |
| D-3 | First LAN check | macOS may ask for Local Network access for desk; allow it | Not tested |
| D-4 | Click SSH | New terminal tab running `ssh`; password / passphrase / host-key prompts appear there | Pass: new tab "Raspberry Pi", `ssh` printed "Connection refused", terminal focused |
| D-5 | Configure a device with only an `~/.ssh/config` alias | Reachability resolves through `ssh -G`; SSH connects with your config | Not tested |
| D-6 | Enter an invalid host (`-oProxyCommand=x`, `a b`) | Rejected with a message; SSH disabled | Not tested |
| D-7 | Configure a wrong port or a powered-off machine | "SSH unreachable" (never "offline"); checks back off | Partial: closed port shows "SSH unreachable"; back-off not watched |
| D-8 | Leave it running 10 minutes with a device configured | Checks happen about once a minute; no CPU or fan activity | Not tested |

### AI Chat widget

| ID | Step | Expected | Result |
|----|------|----------|--------|
| C-1 | Launch with an AI Chat widget | claude.ai loads | Pass: sign-in page seen on screen |
| C-2 | Sign in (email code, passkey, Google) | Signed in; still signed in after relaunch | Not tested |
| C-3 | Send a message; paste with ⌘V; attach a file | Work | Not tested |
| C-4 | Click a link in an answer | Opens in the default browser | Not tested |
| C-5 | Gear › switch to ChatGPT; change zoom | Site changes; zoom applies | Not tested |

### Spotify widget

| ID | Step | Expected | Result |
|----|------|----------|--------|
| S-1 | Launch with Spotify running | Track, artist and cover art shown | Pass (window capture, 2026-12-14) |
| S-2 | Click play/pause, next, previous | Spotify responds; widget updates | Not tested |
| S-3 | Quit Spotify, then "Open Spotify" | "Spotify isn’t running", then the app opens | Not tested |

### Media Player widget and appearance

| ID | Step | Expected | Result |
|----|------|----------|--------|
| V-1 | Paste a YouTube link, press Return | Only the video player fills the widget | Pass (window capture; playback itself not started) |
| V-2 | Press play; move the pointer off the widget | Plays; address bar fades out | Not tested |
| V-3 | Paste another site's video page (Twitch, Vimeo…) | Video fills the widget | Not tested |
| V-4 | Folder button › pick an MP4 | Plays with floating controls | Not tested |
| A-1 | Settings › Appearance › pick a preset | All widgets change at once | Partial: Neon and Outline seen applied at launch; live change not tested |
| A-2 | Change border colour, width, radius, tint | Applies live; survives restart | Not tested |

### Command palette and settings

| ID | Steps | Expected | Result |
|----|-------|----------|--------|
| P-1 | Press ⌃⌥Space in another app | Palette appears with the cursor in the field | Pass with desk focused; not tried from another app |
| P-2 | Type part of an app name, ↩ | App launches and comes to the front | Partial: results appear for "safari"; not launched |
| P-3 | Esc | Palette closes; the previous app has focus again | Pass (focus returned to the terminal) |
| P-4 | "SSH to …", "Add Clock", "Edit Layout", "New Terminal Tab" | Each does what it says | Not tested |
| P-5 | Settings › change the shortcut; try one that is taken | New shortcut works; a taken one is refused with a message | Not tested |
| P-6 | Settings › Launch desk at login, then log out and in | desk starts (uses `SMAppService`; untested with an ad-hoc signed build) | Not tested |
