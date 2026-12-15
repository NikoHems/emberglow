import XCTest

@testable import EmberglowCore

final class ColorTemperatureTests: XCTestCase {
    func testNeutralLeavesThePictureAlone() {
        XCTAssertTrue(ColorTemperature.tint(kelvin: 6500).isIdentity)
        XCTAssertEqual(ColorTemperature.tint(kelvin: 6500), .identity)
    }

    func testWarmestIsPureRed() {
        XCTAssertEqual(ColorTemperature.tint(kelvin: 500), Tint(r: 1, g: 0, b: 0))
    }

    func testOutOfRangeValuesClamp() {
        XCTAssertEqual(ColorTemperature.tint(kelvin: 9000), .identity)
        XCTAssertEqual(ColorTemperature.tint(kelvin: 100), ColorTemperature.tint(kelvin: 500))
    }

    func testWarmingNeverAddsGreenOrBlue() {
        var previous = ColorTemperature.tint(kelvin: 6500)
        for kelvin in stride(from: 6450.0, through: 500, by: -50) {
            let tint = ColorTemperature.tint(kelvin: kelvin)
            XCTAssertEqual(tint.r, 1, "red stays full at \(kelvin) K")
            XCTAssertLessThanOrEqual(tint.g, previous.g, "green at \(kelvin) K")
            XCTAssertLessThanOrEqual(tint.b, previous.b, "blue at \(kelvin) K")
            XCTAssertGreaterThanOrEqual(tint.b, 0)
            previous = tint
        }
    }

    func testBlueIsGoneBeforeGreen() {
        let candle = ColorTemperature.tint(kelvin: 1900)
        XCTAssertEqual(candle.b, 0)
        XCTAssertGreaterThan(candle.g, 0.4)
    }

    func testSliderMappingRoundTrips() {
        XCTAssertEqual(ColorTemperature.kelvin(forWarmth: 0), 6500)
        XCTAssertEqual(ColorTemperature.kelvin(forWarmth: 1), 500)
        for kelvin in stride(from: 500.0, through: 6500, by: 250) {
            let back = ColorTemperature.kelvin(forWarmth: ColorTemperature.warmth(forKelvin: kelvin))
            XCTAssertEqual(back, kelvin, accuracy: 0.001)
        }
    }

    func testSliderMiddleIsNearLamplight() {
        let middle = ColorTemperature.kelvin(forWarmth: 0.5)
        XCTAssertGreaterThan(middle, 2000)
        XCTAssertLessThan(middle, 3000)
    }

    func testMixEndsAtItsEndpoints() {
        XCTAssertEqual(ColorTemperature.mix(6500, 1900, amount: 0), 6500, accuracy: 0.001)
        XCTAssertEqual(ColorTemperature.mix(6500, 1900, amount: 1), 1900, accuracy: 0.001)
        let middle = ColorTemperature.mix(6500, 1900, amount: 0.5)
        XCTAssertLessThan(middle, (6500 + 1900) / 2, "the midpoint leans warm")
    }

    func testTintMixAndScale() {
        let red = Tint(r: 1, g: 0, b: 0)
        XCTAssertEqual(Tint.identity.mixed(with: red, amount: 0.5), Tint(r: 1, g: 0.5, b: 0.5))
        XCTAssertEqual(Tint.identity.mixed(with: red, amount: 2), red)
        XCTAssertEqual(Tint.identity.scaled(by: 0.25), Tint(r: 0.25, g: 0.25, b: 0.25))
        XCTAssertFalse(Tint.identity.scaled(by: 0.9).isIdentity)
    }
}
