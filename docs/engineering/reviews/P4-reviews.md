# P4-Q2 and P4-S1 — independent reviews of the integrated build (HEAD 7c8b569)

Both reviewers: opus, high effort, read-only, 2026-12-14.

## P4-Q2 — correctness (widget engine, terminal, lifecycle)

| Sev | Finding | Disposition |
|-----|---------|-------------|
| High | Drag started from the stored frame, not the clamped on-screen frame: jumps, dead zones, unresizable widgets (confirmed by simulation) | **Fixed**: start from the panel's frame |
| High | `focus()` did nothing for a just-added tab (view not yet parented) — palette "SSH to…" left desk active with nothing focused | **Fixed**: focus via the widget's window + focus-request counter |
| Med | Default layout ignored screen size | **Fixed**: slots clamped to the visible area |
| Med | Reset Layout orphaned scratchpad notes although the alert said they were kept | **Fixed**: instance ids reused per type |
| Med | Shortcut recorder swallowed all key presses app-wide; monitor could outlive the window | **Fixed**: scoped to the settings window, stops on resign-key |
| Low | Widget removed from inside its own button action | **Fixed**: deferred |
| Low | Edit toolbar not re-placed after display/Dock change | **Fixed** |
| Low | Reopening a device editor discarded unsaved edits | **Fixed** |
| Low | Palette "Add …" while hidden created invisible widgets | **Fixed**: adding un-hides |
| Low | Shell tabs lingered after `exit` with non-zero status | **Fixed** |
| Low | ⌘W did nothing in settings/editor windows | **Fixed**: Window › Close Window |
| Low | SSH with no terminal widget yields an extra shell tab | Open (documented) |
| Low | `reassert` re-shows widgets with `isVisible == false` | Open (no UI sets it) |
| Low | No per-type minimum size on load | Open |
| Low | Duplicate observation registrations in `DeviceService.trackSessions` | Open (bounded) |

Reviewer's note on tests: the drag pipeline (`applyDrag`), default-layout construction and
`TerminalTabs` live in the app target and have no unit tests.

## P4-S1 — security (SSH, processes, persistence, terminal)

| Sev | Finding | Disposition |
|-----|---------|-------------|
| High | Remote programs could read the Mac clipboard silently (OSC 52 read, SwiftTerm default) | **Fixed**: `TerminalDelegateGuard` denies; verified end to end (reply length 0) |
| Med | Remote programs could overwrite the clipboard (OSC 52 write) | **Fixed**: denied |
| Med | Remote-directory quoting unsafe under fish, broken under csh | **Fixed**: metacharacters rejected; POSIX-shell requirement documented |
| Low | DECRQCRA screen read-back enabled in debug builds | **Fixed**: disabled |
| Low | `ssh -G` pipe inherited by terminal children | **Fixed**: `FD_CLOEXEC` |
| Low | Remote host could set an arbitrary tab title | **Fixed**: SSH tabs prefixed with device name, capped |
| Low | Launcher pins from the layout file opened without checking they are apps | **Fixed**: `.app` only |
| Low | Probe every 60 s may trip aggressive fail2ban | Documented in security.md |
| Info | Data files 0644; public log lines include file paths; one bad number discards devices.json (kept in backups); Include-file edits noticed late | Documented |

Verified safe by the reviewer (≈80 adversarial inputs): no ssh option injection; validation is
enforced on loaded data at connect and probe time; children start with default signal dispositions;
atomic writes do not follow planted symlinks; no path traversal; no listening sockets, private APIs
or telemetry. All seven project security rules: pass.
