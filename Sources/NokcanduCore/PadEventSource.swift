import CoreGraphics

/// Explicit marker survives conversion to NSEvent, unlike assumptions about a nil event source.
public enum PadEventSource {
    public static let marker: Int64 = 0x4e4f4b504144
    public static func source() -> CGEventSource? {
        let source = CGEventSource(stateID: .privateState)
        source?.userData = marker
        return source
    }
    public static func mark(_ event: CGEvent) { event.setIntegerValueField(.eventSourceUserData, value: marker) }
    public static func isOwn(_ event: CGEvent, processID: Int32) -> Bool {
        isOwn(userData: event.getIntegerValueField(.eventSourceUserData),
              sourcePID: event.getIntegerValueField(.eventSourceUnixProcessID), processID: processID)
    }
    /// Movement from a real mouse or trackpad, which takes priority over the controller's pointer: from the HID
    /// system (no other process posted it) and actually moving. Not a pointer warp or an event another app posts,
    /// such as a game or Moonlight holding the pointer in place while it captures the mouse: counted as the real
    /// mouse, those paused the controller's pointer over and over (November 28, 2026, Moonlight).
    public static func isHardwareMovement(_ event: CGEvent, processID: Int32) -> Bool {
        isHardwareMovement(userData: event.getIntegerValueField(.eventSourceUserData),
                           sourcePID: event.getIntegerValueField(.eventSourceUnixProcessID),
                           dx: event.getIntegerValueField(.mouseEventDeltaX), dy: event.getIntegerValueField(.mouseEventDeltaY),
                           processID: processID)
    }
    public static func isHardwareMovement(userData: Int64, sourcePID: Int64, dx: Int64, dy: Int64, processID: Int32) -> Bool {
        !isOwn(userData: userData, sourcePID: sourcePID, processID: processID) && sourcePID == 0 && (dx != 0 || dy != 0)
    }
    public static func isOwn(userData: Int64, sourcePID: Int64, processID: Int32) -> Bool {
        userData == marker || sourcePID == Int64(processID)
    }
}
