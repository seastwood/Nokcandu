import XCTest
@testable import NokcanduCore

final class AppAppearanceTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "AppAppearanceTests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    func testUnsetMeansSystem() {
        XCTAssertEqual(AppAppearanceChoice.saved(defaults()), .system)
    }

    func testSavedChoiceIsRead() {
        let d = defaults()
        d.set("light", forKey: AppAppearanceChoice.key)
        XCTAssertEqual(AppAppearanceChoice.saved(d), .light)
        d.set("dark", forKey: AppAppearanceChoice.key)
        XCTAssertEqual(AppAppearanceChoice.saved(d), .dark)
    }

    func testUnknownValueFallsBackToSystem() {
        let d = defaults()
        d.set("sepia", forKey: AppAppearanceChoice.key)
        XCTAssertEqual(AppAppearanceChoice.saved(d), .system)
    }
}
