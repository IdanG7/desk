# P7 reviews — web widgets, Spotify, themes, SSH aliases, focus fixes (2026-12-14)

Two independent reviews of the code added after P4 (opus, read-only; neither launched the app).
Neither found a Critical or High issue.

## P7-S1 Security review

| ID | Finding | Resolution |
|----|---------|------------|
| M1 | Chat allowlist covered whole domains (google.com, live.com…) that host user-written pages; no indication of the real host | Fixed: exact sign-in hosts only; title shows the host off the provider's domain |
| M2 | Script-driven navigations and redirects were handed to the default browser | Fixed: only clicked links leave for the browser |
| M3 | Pop-ups: `about:blank` allowed, size and count unbounded | Fixed: https sign-in addresses only, max two, size clamped. Not restricted to main-frame openers, because Google's sign-in button lives in a frame |
| M4 | desk's aliases could shadow the user's own `Host` entries | Fixed: names defined in `~/.ssh/config` are never reused. Hosts in files that config includes are not detected |
| L1 | Symlinked `~/.ssh/config` replaced by a regular file; mode forced | Fixed: target edited, mode kept. Read-modify-write is still unlocked |
| L2 | `Include` re-added after the user removed it | Fixed: added only when desk first creates `desk_hosts` |
| L3 | Backslash in an identity path breaks ssh_config quoting | Fixed: such paths are left out of the alias |
| L4 | Newlines in track metadata shifted fields | Fixed: record separator, control characters stripped |
| L5 | osascript: no timeout, unbounded launches | Fixed: 5 s watchdog, one query at a time |
| L6 | A page could make another site the media widget's saved address; element fullscreen | Partly fixed: only same-host navigation is remembered. Fullscreen stays enabled |
| L7 | Chat and Media shared one cookie store | Fixed: Media has its own data store |

## P7-Q1 Correctness review

| ID | Finding | Resolution |
|----|---------|------------|
| M1, M2 | Same as S1 L1 and M4 | Fixed |
| M3 | A query racing with Spotify quitting could relaunch it | Fixed: scripts check `is running` first |
| M4 | Unserialised osascript calls, no timeout | Fixed (see S1 L5). No generation counter; queries are serialised instead |
| M5 | Media widget ignored in-page navigation | Fixed: observes the web view's URL |
| M6 | Google sign-in through country or YouTube hosts would be cut off | Fixed: `accounts.google.*` and `accounts.youtube.com` allowed. Not confirmed on screen |
| L1 | Previous track's cover stayed up | Fixed |
| L2 | One failing track property read as "Nothing playing" | Fixed: each property read separately |
| L3 | Address parsing: `://` in a query; pasted embed links | Fixed |
| L4 | Fill toggle restarted YouTube playback | Fixed |
| L5 | ⌘W ignored in Settings with Caps Lock on | Fixed |
| L6 | Pop-up failures wrote into the main widget's title; pop-ups survived a provider switch | Fixed |
| L7 | Every slider step wrote settings.json | Fixed: debounced, flushed at quit |
| L8 | Content corners show inside large theme radii | Open (documented in known-limitations) |

Also noted, not changed: clicking a widget activates desk, which brings an open desk Settings
window in front of other apps' windows.

After the fixes: `swift build` clean, 205 tests pass, the app launches, the Spotify widget still
shows the current track, and `~/.ssh/config` / `desk_hosts` were byte-identical before and after.
The sign-in and pop-up paths remain untested on screen.
