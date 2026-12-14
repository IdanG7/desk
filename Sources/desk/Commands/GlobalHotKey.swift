import Carbon.HIToolbox
import DeskCore

/// A system-wide keyboard shortcut via Carbon `RegisterEventHotKey`.
///
/// This is public, still-supported API and — unlike event taps or `NSEvent` global
/// monitors — needs neither Accessibility nor Input Monitoring permission. Only the
/// registered combination is delivered; no other keystrokes are observed.
///
/// Threading: the handler is installed on the *application* event target, whose events
/// are dispatched by the main thread's event loop (NSApplication pulls Carbon events
/// on the main run loop). `MainActor.assumeIsolated` in the C callback both relies on
/// and enforces that: it traps rather than racing if that ever stops being true.
@MainActor
final class GlobalHotKey {
    enum RegistrationError: Error, Equatable {
        /// Not a usable global shortcut (see `HotKeyCombination.isValid`).
        case invalid
        /// Another application (or desk itself) already registered this combination.
        case alreadyTaken
        case failed(OSStatus)
    }

    /// 'dskp' — tags desk's hot keys so other handlers' events are passed on.
    nonisolated static let signature: OSType = 0x6473_6B70

    private(set) var combination: HotKeyCombination?
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let identifier: UInt32
    private let action: @MainActor () -> Void
    private static var nextIdentifier: UInt32 = 1

    init(action: @escaping @MainActor () -> Void) {
        identifier = Self.nextIdentifier
        Self.nextIdentifier += 1
        self.action = action
    }

    isolated deinit {
        unregister()
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }

    /// Registers `combination`, replacing the current one only once the new one succeeded
    /// (on failure the previous shortcut stays active).
    func register(_ combination: HotKeyCombination) throws(RegistrationError) {
        guard combination.isValid else { throw .invalid }
        if combination == self.combination, hotKeyRef != nil { return }
        try installHandlerIfNeeded()

        var newRef: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: identifier)
        // Exclusive: fail instead of silently sharing a combination another app registered.
        let status = RegisterEventHotKey(combination.keyCode, combination.modifiers, hotKeyID,
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &newRef)
        guard status == noErr, let newRef else {
            Log.commands.notice("could not register hot key \(combination.displayString, privacy: .public): \(status)")
            throw status == OSStatus(eventHotKeyExistsErr) ? .alreadyTaken : .failed(status)
        }
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = newRef
        self.combination = combination
        Log.commands.info("registered hot key \(combination.displayString, privacy: .public)")
    }

    /// Convenience for settings UIs: true on success.
    @discardableResult
    func register(keyCode: UInt32, modifiers: UInt32) -> Bool {
        do {
            try register(HotKeyCombination(keyCode: keyCode, modifiers: modifiers))
            return true
        } catch {
            return false
        }
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
        combination = nil
    }

    private func installHandlerIfNeeded() throws(RegistrationError) {
        guard handlerRef == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // Unretained: the handler is removed in deinit, before `self` goes away, and both
        // run on the main thread, so the callback never sees a dangling pointer.
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(GetApplicationEventTarget(), globalHotKeyEventHandler, 1, &eventType,
                                         userData, &handlerRef)
        guard status == noErr else { throw .failed(status) }
    }

    fileprivate func handle(id: UInt32) -> Bool {
        guard id == identifier, hotKeyRef != nil else { return false }
        action()
        return true
    }
}

/// C callback for hot-key events. Passes on events that are not ours.
private func globalHotKeyEventHandler(_ call: EventHandlerCallRef?, _ event: EventRef?,
                                      _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }
    var hotKeyID = EventHotKeyID()
    let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                   nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
    guard status == noErr, hotKeyID.signature == GlobalHotKey.signature else { return OSStatus(eventNotHandledErr) }
    let id = hotKeyID.id
    let address = UInt(bitPattern: userData)
    // Application-target Carbon events are dispatched on the main thread (see type doc).
    return MainActor.assumeIsolated {
        guard let pointer = UnsafeMutableRawPointer(bitPattern: address) else { return OSStatus(eventNotHandledErr) }
        let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(pointer).takeUnretainedValue()
        return hotKey.handle(id: id) ? noErr : OSStatus(eventNotHandledErr)
    }
}
