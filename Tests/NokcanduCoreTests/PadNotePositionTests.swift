import XCTest
import NokcanduCore

final class PadNotePositionTests: XCTestCase {
    // A 1512×982 notched screen: menu bar 37 points, Dock 70 points, notch inset 32.
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let visible = CGRect(x: 0, y: 70, width: 1512, height: 875)
    let size = CGSize(width: 200, height: 50)

    func frame(_ p: PadNotePosition, safeTop: CGFloat = 32) -> CGRect {
        p.frame(size: size, visible: visible, screen: screen, safeTop: safeTop)
    }

    func testBottomCentreKeepsTheOriginalPlace() {
        XCTAssertEqual(PadNotePosition.standard, .bottomCenter)
        XCTAssertEqual(frame(.bottomCenter).origin, CGPoint(x: 756 - 100, y: 70 + 90))
    }

    func testCornersAndMiddle() {
        XCTAssertEqual(frame(.bottomLeft).origin, CGPoint(x: 24, y: 160))
        XCTAssertEqual(frame(.bottomRight).origin, CGPoint(x: 1512 - 24 - 200, y: 160))
        XCTAssertEqual(frame(.topLeft).origin, CGPoint(x: 24, y: 945 - 24 - 50))
        XCTAssertEqual(frame(.topRight).origin, CGPoint(x: 1288, y: 871))
        XCTAssertEqual(frame(.middleCenter).midX, 756)
        XCTAssertEqual(frame(.middleCenter).midY, (70 + 945) / 2)
    }

    func testTopStaysBelowTheNotchOnTheWholeScreen() {
        // Under a full-screen stream the whole screen is usable, except the notch's band.
        let r = PadNotePosition.topCenter.frame(size: size, visible: screen, screen: screen, safeTop: 32)
        XCTAssertEqual(r.maxY, 982 - 32 - 24)
        XCTAssertEqual(r.midX, 756)
        let plain = PadNotePosition.topCenter.frame(size: size, visible: screen, screen: screen, safeTop: 0)
        XCTAssertEqual(plain.maxY, 982 - 24)
    }

    func testStreamFrameIsTheWindowFrameFromTheWindowTop() {
        for p in PadNotePosition.allCases {
            let up = p.frame(size: size, visible: screen, screen: screen, safeTop: 32)
            let down = p.streamFrame(size: size, window: screen, screen: screen, safeTop: 32)
            XCTAssertEqual(down.minX, up.minX, "\(p)")
            XCTAssertEqual(down.minY, screen.height - up.maxY, "\(p)")
            XCTAssertEqual(down.size, size)
        }
        XCTAssertEqual(PadNotePosition.bottomCenter.streamFrame(size: size, window: screen, screen: screen, safeTop: 0).minY, 982 - 90 - 50)
    }

    func testFullScreenWindowBelowTheNotchIsNotMovedTwice() {
        // macOS's full screen on a notched Mac: the window stops below the 32-point notch.
        let below = CGRect(x: 0, y: 0, width: 1512, height: 950)
        let top = PadNotePosition.topCenter.streamFrame(size: size, window: below, screen: screen, safeTop: 32)
        XCTAssertEqual(top.minY, 24)
        let middle = PadNotePosition.middleCenter.streamFrame(size: size, window: below, screen: screen, safeTop: 32)
        XCTAssertEqual(middle.midY, 475)
        let bottom = PadNotePosition.bottomCenter.streamFrame(size: size, window: below, screen: screen, safeTop: 32)
        XCTAssertEqual(bottom.maxY, 950 - 90)
        // A window covering the whole screen reaches into the notch: kept below it.
        XCTAssertEqual(PadNotePosition.topCenter.streamFrame(size: size, window: screen, screen: screen, safeTop: 32).minY, 32 + 24)
    }

    func testANoteNeverLeavesTheArea() {
        let small = CGRect(x: 0, y: 0, width: 300, height: 120)
        for p in PadNotePosition.allCases {
            let r = p.frame(size: size, visible: small, screen: small, safeTop: 0)
            XCTAssertTrue(small.contains(r), "\(p): \(r)")
        }
        let huge = PadNotePosition.topLeft.frame(size: CGSize(width: 400, height: 50), visible: small, screen: small, safeTop: 0)
        XCTAssertEqual(huge.midX, small.midX)
    }

    func testStoredChoice() {
        let d = UserDefaults(suiteName: "PadNotePositionTests")!
        d.removePersistentDomain(forName: "PadNotePositionTests")
        XCTAssertEqual(PadNotePosition.current(d), .bottomCenter)
        PadNotePosition.set(.topRight, defaults: d)
        XCTAssertEqual(PadNotePosition.current(d), .topRight)
        d.set("sideways", forKey: PadNotePosition.key)
        XCTAssertEqual(PadNotePosition.current(d), .bottomCenter)
    }

    func testLayerMarkerColour() {
        let palette = ["#A", "#B", "#C"]
        XCTAssertEqual(LayerLightColour.marker(layer: 1, colours: [nil, "#own"], palette: palette), "#own")
        XCTAssertEqual(LayerLightColour.marker(layer: 1, colours: [nil, nil], palette: palette), "#B")
        XCTAssertEqual(LayerLightColour.marker(layer: 4, colours: [], palette: palette), "#B")
        XCTAssertNil(LayerLightColour.marker(layer: 0, colours: [], palette: []))
    }

    func testShowLayerNoteIsInheritedAndSaved() throws {
        var under = PadProfiles.Profile(name: "Under")
        under.showLayerNote = false
        let over = PadProfiles.Profile(name: "Over", buildsOn: [under.id])
        XCTAssertEqual(PadProfiles.top(over, all: [under, over], \.showLayerNote), false)
        XCTAssertNil(PadProfiles.top(PadProfiles.Profile(name: "Plain"), all: [], \.showLayerNote))
        let back = try JSONDecoder().decode(PadProfiles.Profile.self, from: JSONEncoder().encode(under))
        XCTAssertEqual(back.showLayerNote, false)
    }

    func testShowGyroNoteIsInheritedSavedAndIndependent() throws {
        var under = PadProfiles.Profile(name: "Under")
        under.showGyroNote = false
        let over = PadProfiles.Profile(name: "Over", buildsOn: [under.id])
        XCTAssertEqual(PadProfiles.top(over, all: [under, over], \.showGyroNote), false)
        XCTAssertNil(PadProfiles.top(over, all: [under, over], \.showLayerNote))
        XCTAssertNil(PadProfiles.top(PadProfiles.Profile(name: "Plain"), all: [], \.showGyroNote))
        let back = try JSONDecoder().decode(PadProfiles.Profile.self, from: JSONEncoder().encode(under))
        XCTAssertEqual(back.showGyroNote, false)
    }

    func testPerProfileNotesSwitch() {
        let d = UserDefaults(suiteName: "perProfileNotes-\(UUID().uuidString)")!
        XCTAssertFalse(PadNotificationPreferences.perProfile(profilesHaveOwn: false, d))
        XCTAssertTrue(PadNotificationPreferences.perProfile(profilesHaveOwn: true, d), "an earlier per-profile choice keeps working")
        PadNotificationPreferences.setPerProfile(false, defaults: d)
        XCTAssertFalse(PadNotificationPreferences.perProfile(profilesHaveOwn: true, d), "an explicit choice wins")
        XCTAssertTrue(PadNotificationPreferences.profileAllows(false, perProfile: false), "off: profiles follow the global settings")
        XCTAssertFalse(PadNotificationPreferences.profileAllows(false, perProfile: true))
        XCTAssertTrue(PadNotificationPreferences.profileAllows(nil, perProfile: true))
    }
}
