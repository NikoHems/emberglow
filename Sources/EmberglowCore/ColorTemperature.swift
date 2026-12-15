import Foundation

/// Per-channel gains applied to the display, in its gamma-encoded space.
/// `(1, 1, 1)` leaves the picture alone; `(1, 0, 0)` leaves only red.
public struct Tint: Equatable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double

    public static let identity = Tint(r: 1, g: 1, b: 1)

    public init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    public var isIdentity: Bool { min(r, g, b) > 0.9995 }

    /// Dims every channel by the same factor.
    public func scaled(by factor: Double) -> Tint {
        Tint(r: r * factor, g: g * factor, b: b * factor)
    }

    /// Straight-line blend towards `other`. `amount` 0 is `self`, 1 is `other`.
    public func mixed(with other: Tint, amount: Double) -> Tint {
        let t = min(max(amount, 0), 1)
        return Tint(
            r: r + (other.r - r) * t,
            g: g + (other.g - g) * t,
            b: b + (other.b - b) * t
        )
    }

    public func isClose(to other: Tint, tolerance: Double = 0.0005) -> Bool {
        abs(r - other.r) <= tolerance && abs(g - other.g) <= tolerance && abs(b - other.b) <= tolerance
    }
}

public enum ColorTemperature {
    /// The screen's own white. Nothing is filtered here.
    public static let neutral = 6500.0
    /// Deep red: green and blue are fully removed.
    public static let warmest = 500.0

    /// Channel gains for a color temperature, relative to `neutral`.
    public static func tint(kelvin: Double) -> Tint {
        let white = blackbody(neutral)
        let light = blackbody(clamp(kelvin))
        return Tint(
            r: min(light.r / white.r, 1),
            g: min(light.g / white.g, 1),
            b: min(light.b / white.b, 1)
        )
    }

    public static func clamp(_ kelvin: Double) -> Double {
        min(max(kelvin, warmest), neutral)
    }

    /// Kelvin rounded to the 50 K steps the interface shows.
    public static func rounded(_ kelvin: Double) -> Double {
        (clamp(kelvin) / 50).rounded() * 50
    }

    /// Blends two temperatures evenly as the eye sees them (in reciprocal kelvin),
    /// so a slow ramp doesn't rush through the cool end and crawl through the warm end.
    public static func mix(_ from: Double, _ to: Double, amount: Double) -> Double {
        let t = min(max(amount, 0), 1)
        return 1 / ((1 - t) / from + t / to)
    }

    // MARK: Slider mapping

    // Most of the visible change happens below 3000 K, so a slider that is linear in
    // kelvin crams it into the last third. This curve puts lamplight near the middle.
    private static let sliderCurve = 1.6

    /// `warmth` 0 is neutral, 1 is the warmest setting.
    public static func kelvin(forWarmth warmth: Double) -> Double {
        let w = min(max(warmth, 0), 1)
        return warmest + (neutral - warmest) * pow(1 - w, sliderCurve)
    }

    public static func warmth(forKelvin kelvin: Double) -> Double {
        let fraction = (clamp(kelvin) - warmest) / (neutral - warmest)
        return 1 - pow(fraction, 1 / sliderCurve)
    }

    // MARK: Black-body color

    /// sRGB color of a black body, from Tanner Helland's curve fit to the CIE data.
    /// Only the branch at or below 6600 K is needed, where red is always full.
    static func blackbody(_ kelvin: Double) -> Tint {
        let t = kelvin / 100
        let green = (99.4708025861 * log(t) - 161.1195681661) / 255
        let blue = t <= 19 ? 0 : (138.5177312231 * log(t - 10) - 305.0447927307) / 255
        return Tint(r: 1, g: min(max(green, 0), 1), b: min(max(blue, 0), 1))
    }
}
