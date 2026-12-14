# ADR 0004 — Persistence format

Status: accepted (2026-12-14).

- Versioned JSON documents via `Codable` (`VersionedDocument` + `JSONStore`); no database.
- Atomic writes (`Data.write(.atomic)`: temp file + rename), so a crash leaves the old or the new
  file, never a partial one.
- Loading never throws and never overwrites a file it cannot use: malformed files and files with a
  newer schema version are moved to `backups/` and defaults are used.
- New fields are added with `decodeIfPresent` + default; a schema bump is needed only for
  incompatible changes, handled in `VersionedDocument.migrate`.
- Widget configuration is stored inside the layout as type-erased JSON, decoded by the widget
  with a fallback, so one widget's bad config cannot break the layout.
- Scratchpad text is stored as plain `.txt` per instance, not in JSON: it is user content, it can be
  large, and it should be readable without desk. Removing a scratchpad widget keeps its file.
- Secrets are never persisted. Devices store references (host, user, identity file *path*) only.
