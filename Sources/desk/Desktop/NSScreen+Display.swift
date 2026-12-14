import AppKit

extension NSScreen {
    /// The CoreGraphics display id. Not stable across sleep/wake or reconnection.
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    /// A UUID that identifies the physical display across launches and reconnection.
    /// Use this, never the display id or the index in `NSScreen.screens`, for persistence.
    var displayUUID: String? {
        guard let displayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue()
        else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }

    /// The display that carries the menu bar (origin 0,0 in global coordinates).
    /// `NSScreen.main` is the screen of the key window, which is not what we want.
    static var primary: NSScreen? { screens.first }
}
