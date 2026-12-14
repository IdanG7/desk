import AppKit
import Observation
import SwiftUI

/// State shown by the Phase 1 desktop-engine probe.
@MainActor @Observable
final class ProbeModel {
    var isKey = false
    var appIsActive = false
    var level = 0
    var nonactivating = false
    var clicks = 0
    var text = ""
}

/// Validation surface for the desktop engine: proves mouse delivery (button),
/// keyboard delivery (text field) and shows the live focus state.
struct ProbeView: View {
    @Bindable var model: ProbeModel
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("desk").font(.system(size: 15, weight: .semibold))
                Text("desktop engine probe")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 5) {
                row("key window", model.isKey ? "yes" : "no", highlighted: model.isKey)
                row("app active", model.appIsActive ? "yes" : "no", highlighted: model.appIsActive)
                row("window level", String(model.level))
                row("panel mode", model.nonactivating ? "non-activating" : "activating")
            }

            HStack(spacing: 10) {
                Button("Click test") { model.clicks += 1 }
                Text("\(model.clicks) clicks")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            TextField("Type here to test keyboard input", text: $model.text)
                .textFieldStyle(.roundedBorder)
                .focused($fieldFocused)

            Spacer(minLength: 0)

            HStack {
                Text("Also in the menu bar: hide · quit")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("Quit desk") { NSApp.terminate(nil) }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .preferredColorScheme(.dark)
    }

    private func row(_ label: String, _ value: String, highlighted: Bool = false) -> some View {
        GridRow {
            Text(label).font(.system(size: 12)).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(highlighted ? Color.accentColor : Color.primary)
        }
    }
}
