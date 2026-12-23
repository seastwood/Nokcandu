import AppKit
import NokcanduCore

/// The keyboard layout of the stream window in front: applied with macOS's keyboard remapping while it's in front,
/// and the keyboard put back when it goes to the back or the stream ends.
@MainActor
final class StreamKeyLayout {
    static let shared = StreamKeyLayout()
    private var active = false
    private let queue = DispatchQueue(label: "nokcandu.streamkeys")

    /// The keyboard layout of the stream window in front (nil when no stream window is in front).
    private var streamKeys: [KeyRemap.Mapping]?

    /// A stream window came to the front with these remaps, or (nil) went to the back or ended.
    func streamFront(_ mappings: [KeyRemap.Mapping]?) {
        let next = mappings.flatMap { $0.isEmpty ? nil : $0 }
        guard next != streamKeys else { return }
        streamKeys = next
        let wasActive = active
        queue.async { [weak self] in
            var applied = false
            if let next { applied = KeyRemap.applyMappings(next) }
            if !applied && wasActive { KeyRemap.restoreApplied() }
            DispatchQueue.main.async { self?.active = applied }
        }
    }

    func stop() { if active { KeyRemap.restoreApplied(); active = false } }
}
