# Security

desk is local-first and single-user. It runs unsandboxed as you, is ad-hoc signed, has no
telemetry, opens no listening sockets, and makes no network connections except the TCP
reachability checks and `ssh` sessions for devices you configured.

## What is stored

`~/Library/Application Support/desk/` holds layouts, settings, device definitions and scratchpad
text. Files are created with default permissions (0644) and rely on `~/Library` being private.
**Never stored:** passwords, passphrases, private keys or their contents. A device may reference an
identity file by path; desk never opens it.

## SSH

- The system client `/usr/bin/ssh` is executed directly from an argument vector. No local shell is
  involved, and no command string is ever built for local execution.
- Arguments: `[-p port] [-l user] [-i /absolute/identity] [-t] -- destination [remote command]`.
  With an `~/.ssh/config` alias: `[-t] -- alias [remote command]`, and your config decides the rest.
  `--` always precedes the destination, so a value can never be parsed as an option.
- Never passed: `-o` anything, `StrictHostKeyChecking`, `UserKnownHostsFile`, `BatchMode`,
  `IdentitiesOnly`. Host-key verification, known_hosts, the agent, ProxyJump and prompts behave
  exactly as in your normal terminal; unknown host keys are never accepted automatically.
- Host, user, port, alias and identity path are validated (rejected, not sanitised) by
  `DeviceValidator` in the editor **and again on every connect and probe**, because the JSON on
  disk is treated as untrusted. A crafted `devices.json` with a host such as
  `-oProxyCommand=…` produces no process (verified end to end).
- **Remote directory.** When set on a POSIX-labelled device, desk passes the remote command
  `cd '<dir>' && exec "${SHELL:-/bin/sh}" -l`. That string is interpreted by the *remote* login
  shell. The directory is single-quoted and, because fish and csh do not follow POSIX quoting,
  paths containing quotes, backslashes or `$ ` ! ; & | < > ( ) { } * ? #` are refused. It requires a
  POSIX-compatible login shell on the remote side (it fails harmlessly under csh/tcsh).

## Reachability checks

A check is a TCP connect to the SSH port that is closed as soon as the handshake completes. No data
is sent and no authentication is attempted. Alias-only devices are resolved with
`ssh -G -- <alias>` (no network I/O by ssh itself, 3 s timeout, output capped); note that this
evaluates your own ssh config, including any `Match exec` lines. The resolved host is validated
before it is probed. Each check leaves a "connection closed before authentication" line in the
remote sshd log, once per interval (default 60 s, with backoff while unreachable). If the server
runs fail2ban or sshguard in an aggressive mode, lengthen the interval or disable checks for that
device.

## Terminal

Programs running in a terminal — including on a remote host over SSH — can send escape sequences.
desk's position on the sensitive ones:

| Capability | Status |
|------------|--------|
| Read the Mac clipboard (OSC 52 query, kitty clipboard) | **Denied** (verified: query returns nothing) |
| Write the Mac clipboard (OSC 52, kitty clipboard) | **Denied** |
| Screen read-back via checksums (DECRQCRA) | Disabled |
| Set the tab title | Allowed, length-capped; SSH tabs always start with the device name |
| Open links | Only on ⌘-click |
| Notifications, title reporting, working-directory reports | Ignored |

⌘C / ⌘V are your own actions and work normally. SwiftTerm's paste guard remains in effect.

Child processes get desk's environment minus parent-terminal and desk-internal variables. Signal
dispositions are default in children. The instance lock and the `ssh -G` pipe are close-on-exec;
SwiftTerm's `forkpty`/`exec` does not close other inherited descriptors, so anything desk opens in
future must also be opened close-on-exec.

## Command palette

Commands are typed registry entries executed by id, never text evaluated as a command. The command
model distinguishes shell-executing commands; none exist today, and that kind always requires an
explicit confirmation showing the exact command line.

## Permissions

desk requests no Accessibility, Input Monitoring, Screen Recording or Full Disk Access. The global
shortcut uses the system hot-key service. macOS may ask for **Local Network** access the first time
a device on your LAN is checked or connected to; declining only disables those checks.

## Dependencies

SwiftTerm 1.99.6, pinned by exact version and revision in `Package.resolved`. Its transitive
packages (swift-png, swift-argument-parser) are not linked into desk on macOS. SwiftTerm has a
build-tool plugin that runs at build time.

## Reviews

`docs/engineering/reviews/` — independent reviews and what was done about each finding.

## SSH aliases written to `~/.ssh`

Saving a device with a host publishes a `Host` alias so `ssh <alias>` works outside desk.

- desk owns one file, `~/.ssh/desk_hosts` (mode 0600), regenerated from the device list.
- `~/.ssh/config` gets one `Include desk_hosts` line at the top, added once. A non-empty
  config is copied to `~/.ssh/config.before-desk` first. Nothing else in it is touched.
- Only `HostName`, `User`, `Port` and `IdentityFile` (a path) are written. No option that
  affects host-key checking, no passwords, no key material.
- Alias names are derived from the device name and restricted to `[a-z0-9-]`; devices
  that fail validation, or that already use an alias from the user's config, get none.
  A name already defined by a `Host` line in `~/.ssh/config` is never reused (a numeric
  suffix is added). Hosts defined in files that config includes are not detected.
- A symlinked config is edited at its target and keeps its mode. If the `Include` line is
  later removed by the user, desk does not add it back.
- Runs with `DESK_DATA_DIR` set never touch `~/.ssh` (`DESK_SSH_DIR` redirects it).

## Web chat widget

The AI Chat widget shows claude.ai or chatgpt.com in a `WKWebView`. It is remote web
content (the Media Player widget is the other place desk renders any).

- No script bridge: desk injects no scripts and exposes no message handlers.
- Top-level navigation is limited to the provider's own domains and an exact list of
  sign-in hosts (`WebChatPolicy`, unit tested) — not whole domains such as google.com,
  which also host user-written pages. Other https links open in the default browser only
  when the user clicked them; non-web schemes are refused.
- The title shows the real host whenever the page is not on the provider's own domain.
- Camera and microphone requests are denied. File attachment uses the system open panel.
- Cookies are in desk's own WebKit data store (`~/Library/WebKit/local.desk`), not Safari's.
  desk never reads them.
- The user agent carries a Safari version token, because the sites refuse sign-in to
  embedded views.
- Sign-in pop-ups open as separate desk windows (at most two, size-limited, titled with
  their host) and only for https addresses the policy allows; blank pop-ups are refused.

## Spotify widget

Controls the local Spotify app only: constant AppleScript run through `/usr/bin/osascript`
(nothing is interpolated), after the macOS Automation prompt. Updates come from the app's
playback notification. Cover art is fetched over https from Spotify's image CDN only
(`scdn.co`, `spotifycdn.com`). No Spotify login, token or API is involved, and desk never
launches Spotify unless "Open Spotify" is clicked.

## Media Player widget

Shows a video page (any https site) or a local file. It is a small browser, so the same
rules as the chat widget apply with these differences:

- Navigation is https only, to any site; pop-up windows are refused.
- With "fill" on, one constant script is injected to stretch the page's largest video over
  the widget. It has no channel back to desk (no message handlers are registered).
- YouTube links load YouTube's embedded player inside a one-line local page whose origin
  is `https://local.desk/`; the video id is validated to `[A-Za-z0-9_-]` before use.
- Local files are played by AVFoundation; only the path is stored.
- It has its own WebKit data store, separate from the chat widget's, and only follows
  navigation within the site the user opened when remembering where it was.
