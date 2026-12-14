# ADR 0002 — Build and packaging without Xcode

Status: accepted (2026-12-14). Verified empirically on Swift 6.2.3 / Command Line Tools / SDK 26.2
by the Toolchain research agent (sonnet, medium) and again by the real build.

## Decision

- Swift Package Manager only; `swift-tools-version:6.2`, Swift 6 language mode, `.macOS(.v26)`.
- `scripts/build.sh` assembles `build/desk.app` by hand: binary, `Support/Info.plist`, resources,
  then `codesign --force --deep --sign -` (ad-hoc) and `codesign --verify --deep --strict`.
- Entry point is top-level code in `main.swift` (MainActor-isolated), not `@main`.
- Tests use **Swift Testing**. XCTest does not exist without Xcode.
- `scripts/test.sh` passes `-F <CLT>/Library/Developer/Frameworks` (+ rpath); plain `swift test`
  fails with `no such module 'Testing'`.

## Facts worth remembering

- Encoding the test flags in `Package.swift` via `unsafeFlags` compiles but runs zero tests. Keep
  them in the script.
- Re-sign after any change inside the bundle; editing Info.plist after signing breaks verification.
  An unsigned arm64 binary is killed on launch.
- `Bundle.module` looks for `<Pkg>_<Target>.bundle` at the `.app` root (which cannot be signed) and
  then falls back to the absolute `.build` path. Do not use `Bundle.module` for desk's own
  resources; put files in `Contents/Resources` and use `Bundle.main`. Dependency resource bundles
  are copied to `Contents/Resources` by the build script.
- `spctl` reports ad-hoc apps as rejected; this does not prevent running a locally built app.
- Full Xcode is not required for anything in scope. Untested: asset catalogs, `.icon` (Icon
  Composer) files, notarization.
