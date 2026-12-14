import AppKit
import DeskCore
import SwiftUI

struct TerminalWidgetConfig: Codable, Equatable {
    var appearance = TerminalAppearance()
    /// Directory new shells start in; nil or missing means the home directory.
    var workingDirectory: String?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        appearance = try c.decodeIfPresent(TerminalAppearance.self, forKey: .appearance) ?? TerminalAppearance()
        workingDirectory = try c.decodeIfPresent(String.self, forKey: .workingDirectory)
    }
}

@MainActor
final class TerminalWidgetController: WidgetController {
    static let descriptor = WidgetDescriptor(
        typeID: "terminal",
        displayName: "Terminal",
        summary: "Interactive shell sessions with tabs",
        symbolName: "terminal",
        defaultSize: CGSize(width: 720, height: 440),
        minimumSize: CGSize(width: 280, height: 160),
        make: { TerminalWidgetController(context: $0) })

    private let context: WidgetContext
    private let tabs: TerminalTabs
    private(set) var config: TerminalWidgetConfig
    let contentView: NSView

    init(context: WidgetContext) {
        self.context = context
        config = context.config(or: TerminalWidgetConfig())
        tabs = context.services.terminals.tabs(for: context.instanceID)
        // Two steps on purpose: the real actions capture `self`, which is not allowed
        // until every stored property (including `contentView`) is initialised.
        let host = FirstMouseHostingView.fixed(TerminalWidgetView(tabs: tabs, actions: TerminalWidgetActions()))
        contentView = host
        host.rootView = TerminalWidgetView(tabs: tabs, actions: TerminalWidgetActions(
            newTab: { [weak self] in self?.openShell() },
            close: { [weak self] in self?.tabs.close($0) }))
    }

    var preferredFirstResponder: NSView? { tabs.selected?.view }

    func start() {
        if tabs.sessions.isEmpty { openShell() }
    }

    func stop() {
        context.services.terminals.discard(widgetID: context.instanceID)
    }

    func removalWarning() -> String? {
        let running = tabs.runningCount
        guard running > 0 else { return nil }
        return running == 1
            ? "The running terminal session will be terminated."
            : "\(running) running terminal sessions will be terminated."
    }

    func makeSettingsView() -> AnyView? {
        AnyView(TerminalSettingsView(
            fontSize: config.appearance.fontSize,
            workingDirectory: config.workingDirectory ?? "",
            onFontSize: { [weak self] in self?.setFontSize($0) },
            onWorkingDirectory: { [weak self] in
                self?.config.workingDirectory = $0.isEmpty ? nil : $0
                self?.persist()
            }))
    }

    // MARK: - Sessions

    func openShell() {
        let session = context.services.terminals.makeShellSession(
            appearance: config.appearance, workingDirectory: config.workingDirectory)
        add(session)
    }

    /// Adds an externally created session (e.g. ssh) as a new tab.
    func add(_ session: TerminalSession) {
        session.apply(config.appearance)
        session.view.onCommand = { [weak self] in self?.handle($0) }
        tabs.add(session)
        focusSelected()
    }

    private func handle(_ command: TerminalCommand) {
        switch command {
        case .newTab: openShell()
        case .closeTab: if let id = tabs.selected?.id { tabs.close(id) }
        case .nextTab: tabs.selectNeighbour(offset: 1); focusSelected()
        case .previousTab: tabs.selectNeighbour(offset: -1); focusSelected()
        case .biggerText: setFontSize(config.appearance.fontSize + 1)
        case .smallerText: setFontSize(config.appearance.fontSize - 1)
        case .defaultTextSize: setFontSize(TerminalAppearance.defaultFontSize)
        }
    }

    private func setFontSize(_ size: Double) {
        let range = TerminalAppearance.fontSizeRange
        config.appearance.fontSize = min(max(size, range.lowerBound), range.upperBound)
        for session in tabs.sessions { session.apply(config.appearance) }
        persist()
    }

    private func persist() { context.updateConfig(config) }

    /// Makes this terminal's panel key and puts the cursor in the selected tab.
    func focus() {
        // Use the widget's own window: a tab that was just added is parented by
        // SwiftUI on a later update pass, so its terminal view has no window yet.
        guard let window = contentView.window else { return }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        if let view = tabs.selected?.view, view.window === window {
            window.makeFirstResponder(view)
        } else {
            tabs.focusRequests += 1
        }
    }

    private func focusSelected() {
        guard let view = tabs.selected?.view, let window = view.window, window.isKeyWindow else { return }
        window.makeFirstResponder(view)
    }
}

struct TerminalWidgetActions {
    var newTab: () -> Void = {}
    var close: (TerminalSession.ID) -> Void = { _ in }
}

struct TerminalWidgetView: View {
    let tabs: TerminalTabs
    let actions: TerminalWidgetActions

    var body: some View {
        VStack(spacing: 0) {
            tabBar
            if let session = tabs.selected {
                TerminalHostView(session: session, focusRequests: tabs.focusRequests)
                    .padding(.horizontal, 6)
                    .padding(.bottom, 6)
            } else {
                emptyState
            }
        }
        .preferredColorScheme(.dark)
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(tabs.sessions) { session in
                        TerminalTabChip(session: session, isSelected: session.id == tabs.selected?.id,
                                        select: { tabs.selectedID = session.id },
                                        close: { actions.close(session.id) })
                    }
                }
            }
            Spacer(minLength: 4)
            Button(action: actions.newTab) {
                Image(systemName: "plus").font(.system(size: 11, weight: .medium))
                    .frame(width: 22, height: 20)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("New tab (⌘T)")
        }
        .padding(.horizontal, 6)
        .frame(height: 28)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Text("No sessions").font(.system(size: 12)).foregroundStyle(.secondary)
            Button("New Shell", action: actions.newTab).controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct TerminalTabChip: View {
    let session: TerminalSession
    let isSelected: Bool
    let select: () -> Void
    let close: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 5) {
            if case .ssh = session.kind {
                Image(systemName: "network").font(.system(size: 9)).foregroundStyle(.secondary)
            }
            Text(session.title)
                .font(.system(size: 11))
                .lineLimit(1)
                .foregroundStyle(isSelected ? .primary : .secondary)
                .opacity(session.isRunning ? 1 : 0.55)
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                    .frame(width: 14, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .opacity(hovering || isSelected ? 1 : 0)
            .help("Close tab (⌘W)")
        }
        .padding(.leading, 9)
        .padding(.trailing, 4)
        .frame(height: 20)
        .frame(maxWidth: 180)
        .background(RoundedRectangle(cornerRadius: 5).fill(.white.opacity(isSelected ? 0.10 : (hovering ? 0.05 : 0))))
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .onHover { hovering = $0 }
    }
}

/// Hosts a session's terminal view. The view belongs to the session; this container
/// only parents it, so SwiftUI updates never recreate the terminal or its process.
private struct TerminalHostView: NSViewRepresentable {
    let session: TerminalSession
    /// Bumped by the controller to ask that the shown terminal take keyboard focus.
    let focusRequests: Int

    func makeNSView(context: Context) -> TerminalContainerView { TerminalContainerView() }

    func updateNSView(_ container: TerminalContainerView, context: Context) {
        container.show(session.view, focusRequests: focusRequests)
    }
}

final class TerminalContainerView: NSView {
    private weak var hosted: NSView?
    private var servedFocusRequests = 0

    func show(_ view: NSView, focusRequests: Int) {
        let focusRequested = focusRequests != servedFocusRequests
        servedFocusRequests = focusRequests
        guard hosted !== view else {
            if focusRequested { window?.makeFirstResponder(view) }
            return
        }
        let hadFocus = (window?.firstResponder as? NSView)?.isDescendant(of: self) ?? false
        hosted?.removeFromSuperview()
        view.frame = bounds
        view.autoresizingMask = [.width, .height]
        addSubview(view)
        hosted = view
        if focusRequested || hadFocus || window?.firstResponder === window { window?.makeFirstResponder(view) }
    }
}

private struct TerminalSettingsView: View {
    @State var fontSize: Double
    @State var workingDirectory: String
    let onFontSize: (Double) -> Void
    let onWorkingDirectory: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Stepper(value: $fontSize, in: TerminalAppearance.fontSizeRange, step: 1) {
                Text("Text size: \(Int(fontSize)) pt").font(.system(size: 12))
            }
            .onChange(of: fontSize) { _, value in onFontSize(value) }
            VStack(alignment: .leading, spacing: 4) {
                Text("Start new shells in").font(.system(size: 11)).foregroundStyle(.secondary)
                TextField("~ (home directory)", text: $workingDirectory)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { onWorkingDirectory(workingDirectory) }
            }
        }
    }
}
