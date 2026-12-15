import Foundation

/// A daily warmth curve: neutral by day, a gradual ramp through the evening,
/// a held night setting, and a short ramp back in the morning.
/// Times are minutes after midnight, local time.
public struct Schedule: Equatable, Codable, Sendable {
    public var isOn: Bool
    /// When the screen starts to warm.
    public var windDownStart: Int
    /// When it reaches `nightKelvin`.
    public var fullyWarmBy: Int
    /// When it starts returning to neutral.
    public var morning: Int
    public var nightKelvin: Double

    /// How long the morning return to neutral takes.
    public static let morningRampMinutes = 20.0
    private static let day = 1440.0

    public static let standard = Schedule(
        isOn: false, windDownStart: 19 * 60, fullyWarmBy: 22 * 60, morning: 7 * 60, nightKelvin: 1900
    )

    public init(isOn: Bool, windDownStart: Int, fullyWarmBy: Int, morning: Int, nightKelvin: Double) {
        self.isOn = isOn
        self.windDownStart = windDownStart
        self.fullyWarmBy = fullyWarmBy
        self.morning = morning
        self.nightKelvin = nightKelvin
    }

    public enum Phase: Equatable, Sendable {
        case day
        case windingDown(progress: Double)
        case night
        case waking(progress: Double)
    }

    public func phase(atMinute minute: Double) -> Phase {
        // Measure everything forwards from the start of the wind-down, so a night
        // that crosses midnight needs no special case.
        let sinceStart = Self.wrap(minute - Double(windDownStart))
        let nightLength = Self.wrap(Double(morning - windDownStart))
        let rampLength = min(Self.wrap(Double(fullyWarmBy - windDownStart)), nightLength)
        let wakeLength = min(Self.morningRampMinutes, Self.day - nightLength)

        if sinceStart < rampLength {
            return .windingDown(progress: sinceStart / rampLength)
        }
        if sinceStart < nightLength {
            return .night
        }
        if sinceStart < nightLength + wakeLength {
            return .waking(progress: (sinceStart - nightLength) / wakeLength)
        }
        return .day
    }

    public func kelvin(atMinute minute: Double) -> Double {
        let night = ColorTemperature.clamp(nightKelvin)
        switch phase(atMinute: minute) {
        case .day:
            return ColorTemperature.neutral
        case .windingDown(let progress):
            return ColorTemperature.mix(ColorTemperature.neutral, night, amount: progress)
        case .night:
            return night
        case .waking(let progress):
            return ColorTemperature.mix(night, ColorTemperature.neutral, amount: progress)
        }
    }

    public func phase(at date: Date, calendar: Calendar = .current) -> Phase {
        phase(atMinute: Self.minuteOfDay(date, calendar: calendar))
    }

    public func kelvin(at date: Date, calendar: Calendar = .current) -> Double {
        kelvin(atMinute: Self.minuteOfDay(date, calendar: calendar))
    }

    /// The next time the schedule changes direction: the start of the wind-down
    /// or the morning, whichever comes first after `date`.
    public func nextBoundary(after date: Date, calendar: Calendar = .current) -> Date {
        let candidates = [windDownStart, morning].compactMap { minutes in
            calendar.nextDate(
                after: date,
                matching: DateComponents(hour: minutes / 60, minute: minutes % 60, second: 0),
                matchingPolicy: .nextTime
            )
        }
        return candidates.min() ?? date.addingTimeInterval(12 * 3600)
    }

    public static func minuteOfDay(_ date: Date, calendar: Calendar = .current) -> Double {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return Double(parts.hour ?? 0) * 60 + Double(parts.minute ?? 0) + Double(parts.second ?? 0) / 60
    }

    private static func wrap(_ minutes: Double) -> Double {
        let m = minutes.truncatingRemainder(dividingBy: day)
        return m < 0 ? m + day : m
    }
}
