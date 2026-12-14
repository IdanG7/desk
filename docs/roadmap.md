# Roadmap

| Phase | Scope | State |
|-------|-------|-------|
| 0 | Environment, feasibility research, packaging | Done |
| 1 | Desktop engine: panel at desktop layer, focus, quit, scripts | Implemented; **manual validation pending** |
| 2 | Terminal: SwiftTerm, login shell, tabs, lifecycle | Implemented; process behaviour verified, interaction pending |
| 3 | Widget engine: registry, edit mode, grid, persistence | Implemented; drag/resize interaction pending |
| 4 | Clock, system monitor, devices + reachability + SSH, scratchpad, launcher | Implemented; GUI pending |
| 5 | Settings, command palette + global shortcut, login item, desktop integration info | Implemented; GUI pending |
| 6 | Stabilisation | In progress — blocked on manual test results |

## Next (in order)

1. Run the manual matrix in `docs/testing.md`; fix what fails. The open design question is
   activating vs non-activating panels (ADR 0001).
2. Multi-display: per-display layouts, moving a widget between displays, hot-plug tests.
3. Light theme and a real theme model (colours are currently fixed, dark).
4. Edit mode polish: visible grid, alignment guides, undo.
5. Layout profiles (data model already names layouts; only "default" is used).
6. Terminal: colour schemes, font family choice, optional tmux reattach.
7. Devices: Wake-on-LAN, remote metrics over SSH.

Not planned: plugins loaded at runtime, cloud sync, remote agents, replacing the Dock or Finder.
