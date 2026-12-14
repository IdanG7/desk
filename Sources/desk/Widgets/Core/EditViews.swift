import SwiftUI

/// The strip shown at the top of the screen while editing the layout.
struct EditToolbarView: View {
    let manager: WidgetManager

    var body: some View {
        @Bindable var manager = manager
        HStack(spacing: 12) {
            Text("Editing layout")
                .font(.system(size: 12, weight: .medium))
            Spacer(minLength: 0)
            Menu("Add Widget") {
                ForEach(manager.registry.descriptors, id: \.typeID) { descriptor in
                    Button {
                        manager.addWidget(typeID: descriptor.typeID)
                    } label: {
                        Label(descriptor.displayName, systemImage: descriptor.symbolName)
                    }
                }
            }
            .fixedSize()
            Toggle("Snap", isOn: $manager.snapToGrid)
                .toggleStyle(.checkbox)
            Button("Done") { manager.setEditing(false) }
                .keyboardShortcut(.defaultAction)
        }
        .controlSize(.small)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .preferredColorScheme(.dark)
    }
}

/// Popover with the settings every widget has, followed by the widget's own.
struct WidgetSettingsView: View {
    let title: String
    @State var opacity: Double
    let onOpacityChange: (Double) -> Void
    let specific: AnyView?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 13, weight: .semibold))
            VStack(alignment: .leading, spacing: 4) {
                Text("Background opacity").font(.system(size: 11)).foregroundStyle(.secondary)
                Slider(value: $opacity, in: 0...1)
                    .onChange(of: opacity) { _, value in onOpacityChange(value) }
            }
            if let specific {
                Divider()
                specific
            }
        }
        .controlSize(.small)
        .padding(14)
        .frame(width: 260)
    }
}
