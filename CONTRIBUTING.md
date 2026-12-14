# Contributing

desk is a personal tool that happens to be open source. Bug reports and focused pull requests
are welcome; large features are best discussed in an issue first, because the scope is kept
deliberately small.

## Ground rules

Read [AGENTS.md](AGENTS.md): it is the source of truth for how the code is organised and what
is off limits. The ones that most often matter:

- Public macOS APIs only. No private frameworks, no code injection, no changes to system settings.
- Nothing that weakens SSH host-key checking, stores secrets, opens a listening socket or
  phones home.
- Logic goes in `DeskCore` with unit tests; `desk` (the app target) stays thin.
- Do not claim on-screen behaviour works unless you saw it. `docs/testing.md` records what has
  actually been observed.

## Building

macOS 26 and the Xcode Command Line Tools:

```
scripts/run.sh     # build and launch
scripts/test.sh    # unit tests (not bare `swift test`)
```

To experiment without touching your real data or `~/.ssh`:

```
open build/desk.app --env DESK_DATA_DIR=/tmp/desk-dev
```

## Pull requests

- Branch from `main`; one topic per pull request.
- `swift build` without warnings and `scripts/test.sh` green. CI runs both.
- Say how you checked the change on a real desktop.
- Every pull request needs the code owner's approval before it can merge. Pull requests are
  squash-merged.

By contributing you agree that your contribution is licensed under the [MIT License](LICENSE).
