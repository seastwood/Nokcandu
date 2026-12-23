import Foundation
import NokcanduCore

@MainActor
final class PadProfileEdits {
    static let shared = PadProfileEdits()
    private lazy var queue = PadEditQueue<PadProfiles.Profile>(schedule: { delay, action in
        let job = DispatchWorkItem { MainActor.assumeIsolated { action() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: job)
        return { job.cancel() }
    }, didChange: { DesktopPad.shared.evaluate(force: true) })
    static func scope(profileID: String) -> String { "profile:" + profileID }
    func submit(_ profile: PadProfiles.Profile, persist: @escaping (PadProfiles.Profile) -> Void) {
        queue.submit(profile, scope: Self.scope(profileID: profile.id), persist: persist)
    }
    func profiles(_ saved: [PadProfiles.Profile]) -> [PadProfiles.Profile] {
        saved.map { queue.value(scope: Self.scope(profileID: $0.id)) ?? $0 }
    }
    func flush(_ key: String) { queue.flush(key) }
    func flushAll() { queue.flushAll() }
}
