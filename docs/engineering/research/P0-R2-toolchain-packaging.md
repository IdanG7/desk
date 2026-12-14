# P0-R2 — SwiftPM-only build, test, bundle, sign, launch

Performed by: Toolchain & Packaging research agent (sonnet, medium effort), 2026-12-14.
All results empirical on this machine unless noted. The durable conclusions are in
`docs/decisions/0002-packaging-without-xcode.md`; this file keeps the remaining detail.

| Question                         | Result |
|----------------------------------|--------|
| `swift build` debug/release with AppKit + SwiftUI | Works |
| Swift Testing under CLT          | Works with `-F <CLT>/Library/Developer/Frameworks`; bare `swift test` fails |
| XCTest under CLT                 | Not present |
| Hand-assembled `.app` + `open`   | Works; stdout via `open --stdout <file>` or running the inner binary |
| Ad-hoc signing                   | Works; required to seal Info.plist/resources |
| `platforms: [.macOS(.v26)]`      | Accepted |
| SwiftTerm v1.99.6 (MIT, tools 6.2) | Builds clean in Swift 6 mode; pulls swift-png, swift-argument-parser; cold build ≈ 135 s |
| Legacy `.icns` on macOS 26       | Unverified |
| `LSUIElement` in Info.plist      | Not tested by the agent; verified later by the real app (activation policy 1 = accessory) |
