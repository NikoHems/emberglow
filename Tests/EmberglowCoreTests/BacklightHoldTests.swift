import CoreGraphics
import XCTest

@testable import EmberglowCore

/// A backlight that exists only in memory. Displays can be unplugged.
private final class FakeBacklight: BacklightDevice {
    var brightness: [CGDirectDisplayID: Double]
    var offline: Set<CGDirectDisplayID> = []

    init(_ brightness: [CGDirectDisplayID: Double]) {
        self.brightness = brightness
    }

    func controllableDisplays() -> [CGDirectDisplayID] {
        brightness.keys.filter { !offline.contains($0) }.sorted()
    }

    func level(of display: CGDirectDisplayID) -> Double? {
        offline.contains(display) ? nil : brightness[display]
    }

    func setLevel(_ level: Double, of display: CGDirectDisplayID) -> Bool {
        guard !offline.contains(display), brightness[display] != nil else { return false }
        brightness[display] = level
        return true
    }
}

final class BacklightHoldTests: XCTestCase {
    private let builtIn: CGDirectDisplayID = 1
    private let studio: CGDirectDisplayID = 2

    func testTakingHoldMovesTheLevelIntoThePicture() {
        let device = FakeBacklight([builtIn: 0.4])
        let hold = BacklightHold(device: device)
        XCTAssertTrue(hold.isAvailable)

        XCTAssertTrue(hold.adopt())
        XCTAssertEqual(hold.levels, [builtIn: 0.4])
        XCTAssertEqual(device.brightness[builtIn], 0.4, "adopt only decides; the picture is dimmed before the backlight moves")

        hold.raise()
        XCTAssertEqual(device.brightness[builtIn], 1)
        XCTAssertFalse(hold.adopt(), "nothing new to take on")
        XCTAssertEqual(hold.levels, [builtIn: 0.4], "a full backlight under an active hold is not read as the level")
    }

    func testReleasePutsTheBacklightBack() {
        let device = FakeBacklight([builtIn: 0.4])
        let hold = BacklightHold(device: device)
        hold.adopt()
        hold.raise()

        XCTAssertTrue(hold.release())
        XCTAssertEqual(device.brightness[builtIn], 0.4)
        XCTAssertFalse(hold.isHolding)
        XCTAssertTrue(hold.owed.isEmpty)
        XCTAssertFalse(hold.release(), "nothing left to release")
    }

    func testLevelSetWhileHeldIsWhatReleaseRestores() {
        let device = FakeBacklight([builtIn: 0.4])
        let hold = BacklightHold(device: device)
        hold.adopt()
        hold.raise()

        hold.setLevel(0.7, for: builtIn)
        XCTAssertEqual(hold.levels[builtIn], 0.7)
        XCTAssertEqual(device.brightness[builtIn], 1, "the backlight stays at full while the level changes")

        hold.release()
        XCTAssertEqual(device.brightness[builtIn], 0.7)
    }

    func testLevelsAreClamped() {
        let device = FakeBacklight([builtIn: 0])
        let hold = BacklightHold(device: device)
        hold.adopt()
        XCTAssertEqual(hold.levels[builtIn], BacklightHold.minimumLevel, "a backlight at zero must not become a black picture")

        hold.setLevel(-3, for: builtIn)
        XCTAssertEqual(hold.levels[builtIn], BacklightHold.minimumLevel)
        hold.setLevel(9, for: builtIn)
        XCTAssertEqual(hold.levels[builtIn], 1)

        hold.setLevel(0.5, for: studio)
        XCTAssertNil(hold.levels[studio], "a display that isn't held has no level to set")
    }

    func testBrightnessKeysAreOverruled() {
        let device = FakeBacklight([builtIn: 0.4])
        let hold = BacklightHold(device: device)
        hold.adopt()
        hold.raise()

        device.brightness[builtIn] = 0.8125  // the user pressed brightness down a few times
        XCTAssertFalse(hold.adopt())
        hold.raise()
        XCTAssertEqual(device.brightness[builtIn], 1)
        XCTAssertEqual(hold.levels[builtIn], 0.4)
    }

    func testEachDisplayKeepsItsOwnLevel() {
        let device = FakeBacklight([builtIn: 0.3, studio: 0.9])
        let hold = BacklightHold(device: device)
        hold.adopt()
        hold.raise()
        XCTAssertEqual(hold.levels, [builtIn: 0.3, studio: 0.9])
        XCTAssertEqual(device.brightness, [builtIn: 1, studio: 1])

        hold.release()
        XCTAssertEqual(device.brightness, [builtIn: 0.3, studio: 0.9])
    }

    func testClosingAndReopeningTheLidKeepsTheLevel() {
        let device = FakeBacklight([builtIn: 0.4])
        let hold = BacklightHold(device: device)
        hold.adopt()
        hold.raise()

        device.offline = [builtIn]
        XCTAssertTrue(hold.adopt())
        XCTAssertFalse(hold.isHolding)
        XCTAssertFalse(hold.isAvailable)
        XCTAssertEqual(hold.owed, [builtIn: 0.4])

        device.offline = []
        XCTAssertTrue(hold.adopt())
        XCTAssertEqual(hold.levels, [builtIn: 0.4], "the recorded level wins over the full backlight it finds")
    }

    func testDisplayAppearingLaterIsTakenOn() {
        let device = FakeBacklight([builtIn: 0.4, studio: 0.6])
        device.offline = [studio]
        let hold = BacklightHold(device: device)
        hold.adopt()
        hold.raise()
        XCTAssertEqual(hold.levels, [builtIn: 0.4])

        device.offline = []
        XCTAssertTrue(hold.adopt())
        hold.raise()
        XCTAssertEqual(hold.levels, [builtIn: 0.4, studio: 0.6])
        XCTAssertEqual(device.brightness[studio], 1)
    }

    func testTurningOffWithTheLidClosedIsRepairedWhenItOpens() {
        let device = FakeBacklight([builtIn: 0.4])
        let hold = BacklightHold(device: device)
        hold.adopt()
        hold.raise()

        device.offline = [builtIn]
        hold.release()  // cannot reach the backlight, which is still at full
        XCTAssertEqual(hold.owed, [builtIn: 0.4])
        XCTAssertFalse(hold.settle(), "still offline")

        device.offline = []
        XCTAssertTrue(hold.settle())
        XCTAssertEqual(device.brightness[builtIn], 0.4)
        XCTAssertTrue(hold.owed.isEmpty)
    }

    func testCrashMidHoldIsPickedUpOnNextLaunch() {
        let device = FakeBacklight([builtIn: 1])  // left at full by the copy that died
        let relaunched = BacklightHold(device: device, owed: [builtIn: 0.35])

        relaunched.adopt()
        XCTAssertEqual(relaunched.levels, [builtIn: 0.35])
    }

    func testCrashMidHoldIsRepairedWhenTheFeatureIsNowOff() {
        let device = FakeBacklight([builtIn: 1])
        let relaunched = BacklightHold(device: device, owed: [builtIn: 0.35])

        XCTAssertTrue(relaunched.settle())
        XCTAssertEqual(device.brightness[builtIn], 0.35)
        XCTAssertTrue(relaunched.owed.isEmpty)
    }

    func testSettleLeavesABacklightTheUserAlreadyChanged() {
        let device = FakeBacklight([builtIn: 0.6])  // owed 0.35, but the user has since set 0.6
        let hold = BacklightHold(device: device, owed: [builtIn: 0.35])

        XCTAssertTrue(hold.settle())
        XCTAssertEqual(device.brightness[builtIn], 0.6)
        XCTAssertTrue(hold.owed.isEmpty)
    }

    func testSettleDoesNothingDuringAHold() {
        let device = FakeBacklight([builtIn: 0.4])
        let hold = BacklightHold(device: device)
        hold.adopt()
        hold.raise()
        XCTAssertFalse(hold.settle())
        XCTAssertEqual(device.brightness[builtIn], 1)
    }

    func testNothingControllableMeansNothingHappens() {
        let hold = BacklightHold(device: FakeBacklight([:]))
        XCTAssertFalse(hold.isAvailable)
        XCTAssertFalse(hold.adopt())
        hold.raise()
        XCTAssertFalse(hold.release())
        XCTAssertFalse(hold.settle())
    }
}
