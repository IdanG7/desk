# Task board

Status values: `todo` · `active` · `done` · `blocked`.
Agent/model columns record what actually ran, not what was planned.

## Milestone: Phase 0 (feasibility) + Phase 1 (desktop engine)

Dependency graph:

```
P0-R1 (platform research) ─┐
                           ├─> P0-A1 (consolidate + ADRs) ─> P1-I1 (desktop host) ─> P1-Q1 (independent review)
P0-R2 (toolchain research) ┘                                      │                        │
                                                                  └─> P1-I2 (scripts) ─────┴─> P1-M1 (manual validation, user)
```

| ID    | Objective                                             | Agent role                 | Model / effort  | Depends on   | Status |
|-------|-------------------------------------------------------|----------------------------|-----------------|--------------|--------|
| P0-E1 | Inspect directory, git state, toolchain, SDKs         | Lead Orchestrator          | fable (session) | —            | done   |
| P0-R1 | Desktop-layer window behaviour: level, focus, Spaces  | macOS Platform Research    | opus / high     | —            | active |
| P0-R2 | SwiftPM-only build, test, bundle, sign, launch recipe | Toolchain & Packaging      | sonnet / medium | —            | active |
| P0-A1 | Consolidate research, select architecture, write ADRs | Lead Orchestrator          | fable (session) | P0-R1, P0-R2 | todo   |
| P1-I1 | Minimal desktop host app (window, focus, quit)        | —                          | —               | P0-A1        | todo   |
| P1-I2 | build / run / package / clean scripts                 | —                          | —               | P0-R2        | todo   |
| P1-Q1 | Independent review of the desktop engine              | Independent QA & Review    | —               | P1-I1        | todo   |
| P1-M1 | Manual desktop integration test matrix                | User                       | —               | P1-I1, P1-I2 | todo   |
