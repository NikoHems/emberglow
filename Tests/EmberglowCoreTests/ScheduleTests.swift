import XCTest

@testable import EmberglowCore

final class ScheduleTests: XCTestCase {
    private let evening = Schedule(isOn: true, windDownStart: 19 * 60, fullyWarmBy: 22 * 60, morning: 7 * 60, nightKelvin: 1900)

    func testDaytimeIsNeutral() {
        XCTAssertEqual(evening.phase(atMinute: 12 * 60), .day)
        XCTAssertEqual(evening.kelvin(atMinute: 12 * 60), 6500)
        XCTAssertEqual(evening.kelvin(atMinute: 18 * 60 + 59), 6500)
    }

    func testEveningRampsDown() {
        XCTAssertEqual(evening.kelvin(atMinute: 19 * 60), 6500, accuracy: 0.001)
        XCTAssertEqual(evening.phase(atMinute: 20 * 60 + 30), .windingDown(progress: 0.5))
        let halfway = evening.kelvin(atMinute: 20 * 60 + 30)
        XCTAssertGreaterThan(halfway, 1900)
        XCTAssertLessThan(halfway, 6500)

        var previous = 6500.0
        for minute in stride(from: 19.0 * 60, through: 22 * 60, by: 5) {
            let kelvin = evening.kelvin(atMinute: minute)
            XCTAssertLessThanOrEqual(kelvin, previous + 0.001)
            previous = kelvin
        }
    }

    func testNightHoldsAcrossMidnight() {
        XCTAssertEqual(evening.kelvin(atMinute: 22 * 60), 1900, accuracy: 0.001)
        XCTAssertEqual(evening.phase(atMinute: 23 * 60 + 59), .night)
        XCTAssertEqual(evening.phase(atMinute: 0), .night)
        XCTAssertEqual(evening.kelvin(atMinute: 3 * 60), 1900)
        XCTAssertEqual(evening.kelvin(atMinute: 6 * 60 + 59), 1900)
    }

    func testMorningRampsBackUp() {
        XCTAssertEqual(evening.phase(atMinute: 7 * 60 + 10), .waking(progress: 0.5))
        let halfway = evening.kelvin(atMinute: 7 * 60 + 10)
        XCTAssertGreaterThan(halfway, 1900)
        XCTAssertLessThan(halfway, 6500)
        XCTAssertEqual(evening.phase(atMinute: 7 * 60 + 20), .day)
    }

    func testRampThatCrossesMidnight() {
        let late = Schedule(isOn: true, windDownStart: 23 * 60, fullyWarmBy: 60, morning: 6 * 60, nightKelvin: 1200)
        XCTAssertEqual(late.phase(atMinute: 22 * 60), .day)
        XCTAssertEqual(late.phase(atMinute: 0), .windingDown(progress: 0.5))
        XCTAssertEqual(late.phase(atMinute: 2 * 60), .night)
        XCTAssertEqual(late.kelvin(atMinute: 5 * 60), 1200)
        XCTAssertEqual(late.phase(atMinute: 6 * 60 + 30), .day)
    }

    func testMorningBeforeFullWarmthCutsTheRampShort() {
        // Fully warm "by" a time later than the morning: the night ends at the morning.
        let odd = Schedule(isOn: true, windDownStart: 20 * 60, fullyWarmBy: 8 * 60, morning: 6 * 60, nightKelvin: 1900)
        XCTAssertEqual(odd.phase(atMinute: 7 * 60), .day)
        if case .windingDown = odd.phase(atMinute: 1 * 60) {} else { XCTFail("expected to still be winding down at 01:00") }
    }

    func testInstantWindDown() {
        let instant = Schedule(isOn: true, windDownStart: 21 * 60, fullyWarmBy: 21 * 60, morning: 7 * 60, nightKelvin: 2700)
        XCTAssertEqual(instant.kelvin(atMinute: 20 * 60 + 59), 6500)
        XCTAssertEqual(instant.kelvin(atMinute: 21 * 60), 2700)
    }

    func testNextBoundary() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func date(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        XCTAssertEqual(evening.nextBoundary(after: date(15, 12, 0), calendar: calendar), date(15, 19, 0))
        XCTAssertEqual(evening.nextBoundary(after: date(15, 21, 30), calendar: calendar), date(16, 7, 0))
        XCTAssertEqual(evening.nextBoundary(after: date(16, 2, 0), calendar: calendar), date(16, 7, 0))
        XCTAssertEqual(evening.kelvin(at: date(15, 23, 0), calendar: calendar), 1900)
    }

    func testCodableRoundTrip() throws {
        let data = try JSONEncoder().encode(evening)
        XCTAssertEqual(try JSONDecoder().decode(Schedule.self, from: data), evening)
    }
}
