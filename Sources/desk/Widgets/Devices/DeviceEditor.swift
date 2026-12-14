import AppKit
import DeskCore
import SwiftUI

/// The device editor: an ordinary window (reliable text entry), one per device.
@MainActor
enum DeviceEditor {
    static func show(device: Device?, service: DeviceService) {
        let isNew = device == nil
        let initial = device ?? Device(name: "New Device", osLabel: "Linux")
        let windowID = "device-editor-\(initial.id.uuidString)"
        AuxiliaryWindow.show(id: windowID, title: isNew ? "New Device" : initial.name,
                             size: CGSize(width: 480, height: 640), keepExistingContent: true) {
            DeviceEditorView(initial: initial, isNew: isNew,
                             onSave: { service.save($0); AuxiliaryWindow.close(id: windowID) },
                             onDelete: { service.delete(initial.id); AuxiliaryWindow.close(id: windowID) },
                             onCancel: { AuxiliaryWindow.close(id: windowID) })
        }
    }
}

struct DeviceEditorView: View {
    let isNew: Bool
    let onSave: (Device) -> Void
    let onDelete: () -> Void
    let onCancel: () -> Void

    private let id: UUID
    @State private var name: String
    @State private var category: DeviceCategory
    @State private var osLabel: String
    @State private var host: String
    @State private var username: String
    @State private var portText: String
    @State private var alias: String
    @State private var identityFile: String
    @State private var remoteDirectory: String
    @State private var notes: String
    @State private var interval: Int
    @State private var isEnabled: Bool
    @State private var confirmingDelete = false

    init(initial: Device, isNew: Bool, onSave: @escaping (Device) -> Void,
         onDelete: @escaping () -> Void, onCancel: @escaping () -> Void) {
        self.isNew = isNew
        self.onSave = onSave
        self.onDelete = onDelete
        self.onCancel = onCancel
        id = initial.id
        _name = State(initialValue: initial.name)
        _category = State(initialValue: initial.category)
        _osLabel = State(initialValue: initial.osLabel)
        _host = State(initialValue: initial.host)
        _username = State(initialValue: initial.username)
        _portText = State(initialValue: String(initial.port))
        _alias = State(initialValue: initial.sshAlias ?? "")
        _identityFile = State(initialValue: initial.identityFile ?? "")
        _remoteDirectory = State(initialValue: initial.remoteDirectory ?? "")
        _notes = State(initialValue: initial.notes)
        _interval = State(initialValue: Device.clampInterval(initial.checkIntervalSeconds))
        _isEnabled = State(initialValue: initial.isEnabled)
    }

    /// The device as it would be saved. An unparsable port becomes 0 so that the
    /// validator reports it.
    private var candidate: Device {
        Device(id: id, name: name, category: category, osLabel: osLabel, host: host, username: username,
               port: DeviceValidator.parsePort(portText) ?? 0, sshAlias: alias, identityFile: identityFile,
               remoteDirectory: remoteDirectory, notes: notes, checkIntervalSeconds: interval,
               isEnabled: isEnabled).normalized()
    }

    private var issues: [DeviceIssue] { DeviceValidator.issues(for: candidate) }
    private var hasErrors: Bool { issues.contains { $0.severity == .error } }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Device") {
                    TextField("Name", text: $name)
                    messages(.name)
                    Picker("Category", selection: $category) {
                        ForEach(DeviceCategory.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    HStack {
                        TextField("Operating system", text: $osLabel)
                        Menu {
                            ForEach(Device.suggestedOSLabels, id: \.self) { label in
                                Button(label) { osLabel = label }
                            }
                        } label: { Image(systemName: "chevron.down") }
                            .menuStyle(.borderlessButton)
                            .fixedSize()
                    }
                }

                Section {
                    TextField("SSH alias", text: $alias, prompt: Text("Host from ~/.ssh/config (optional)"))
                    messages(.sshAlias)
                    TextField("Host", text: $host, prompt: Text("hostname or IP address"))
                    messages(.host)
                    TextField("User", text: $username, prompt: Text("default from ssh"))
                    messages(.username)
                    TextField("Port", text: $portText)
                    messages(.port)
                    HStack {
                        TextField("Identity file", text: $identityFile, prompt: Text("~/.ssh/id_ed25519 (optional)"))
                        Button("Choose…", action: chooseIdentityFile).controlSize(.small)
                    }
                    messages(.identityFile)
                    identityFileExistenceWarning
                    TextField("Remote directory", text: $remoteDirectory, prompt: Text("cd here after connecting (optional)"))
                    messages(.remoteDirectory)
                } header: {
                    Text("Connection")
                } footer: {
                    Text("Set either an SSH alias (your ~/.ssh/config decides everything) or a host. Passwords are never stored; ssh asks in the terminal.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Section("Reachability") {
                    Toggle("Check SSH reachability", isOn: $isEnabled)
                    Picker("Check every", selection: $interval) {
                        ForEach(intervalChoices, id: \.self) { Text(Self.intervalLabel($0)).tag($0) }
                    }
                    .disabled(!isEnabled)
                }

                Section("Notes") {
                    TextEditor(text: $notes)
                        .font(.system(size: 12))
                        .frame(minHeight: 48)
                }

                Section {
                    commandPreview
                } header: {
                    Text("Command")
                } footer: {
                    if let alias = SSHHostAliases.entries(for: [candidate]).first?.alias {
                        Text("Saving also publishes this as an SSH alias (in ~/.ssh/desk_hosts), so `ssh \(alias)` works in any terminal.")
                    }
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                if !isNew {
                    Button("Delete…", role: .destructive) { confirmingDelete = true }
                }
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Save") { onSave(candidate) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(hasErrors)
            }
            .padding(12)
        }
        .confirmationDialog("Delete “\(name)”?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive, action: onDelete)
        } message: {
            Text("The device and its settings are removed from desk. Nothing on the device is changed.")
        }
    }

    // MARK: - Pieces

    @ViewBuilder
    private func messages(_ field: DeviceField) -> some View {
        ForEach(Array(issues.filter { $0.field == field }.enumerated()), id: \.offset) { _, issue in
            Label(issue.message, systemImage: issue.severity == .error ? "exclamationmark.circle" : "info.circle")
                .font(.system(size: 11))
                .foregroundStyle(issue.severity == .error ? Color.red : Color.secondary)
        }
    }

    /// Existence is only a hint: desk never opens the key file.
    @ViewBuilder
    private var identityFileExistenceWarning: some View {
        let device = candidate
        if device.sshAlias == nil, let path = device.identityFile,
           case .success(let expanded) = DeviceValidator.expandIdentityPath(path, homeDirectory: NSHomeDirectory()),
           !FileManager.default.fileExists(atPath: expanded) {
            Label("No file at this path yet.", systemImage: "info.circle")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var commandPreview: some View {
        let device = candidate
        switch Result(catching: { () throws(SSHCommandError) -> [String] in try SSHCommand.arguments(for: device) }) {
        case .success(let arguments):
            Text(SSHCommand.displayString(arguments))
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .failure(let error):
            Label("SSH unavailable: \(error.message)", systemImage: "minus.circle")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private var intervalChoices: [Int] {
        var choices = [15, 30, 60, 120, 300, 600, 1800, 3600]
        if !choices.contains(interval) { choices.append(interval); choices.sort() }
        return choices
    }

    static func intervalLabel(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) seconds" }
        if seconds < 3600 { return seconds == 60 ? "1 minute" : "\(seconds / 60) minutes" }
        return seconds == 3600 ? "1 hour" : "\(seconds / 3600) hours"
    }

    /// Picks a path only; the file is not read.
    private func chooseIdentityFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".ssh", isDirectory: true)
        panel.message = "Choose a private key file. desk stores only its path."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        identityFile = (url.path as NSString).abbreviatingWithTildeInPath
    }
}
