import CoreGraphics
import Foundation

/// The hardware brightness of displays whose backlight macOS can set:
/// the built-in display and Apple's own external displays.
public protocol BacklightDevice {
    /// Online displays whose backlight can be read and set.
    func controllableDisplays() -> [CGDirectDisplayID]
    /// 0...1, the same scale the brightness keys move along.
    func level(of display: CGDirectDisplayID) -> Double?
    @discardableResult
    func setLevel(_ level: Double, of display: CGDirectDisplayID) -> Bool
}

/// The real backlight, through the private DisplayServices framework.
/// These calls have been stable for years but are undocumented, so every
/// one is looked up at run time and the feature switches itself off if any is missing.
public struct SystemBacklight: BacklightDevice {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias Can = @convention(c) (CGDirectDisplayID) -> Bool

    private static let api: (get: Get, set: Set, can: Can)? = {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        guard let handle = dlopen(path, RTLD_LAZY),
            let get = dlsym(handle, "DisplayServicesGetBrightness"),
            let set = dlsym(handle, "DisplayServicesSetBrightness"),
            let can = dlsym(handle, "DisplayServicesCanChangeBrightness")
        else { return nil }
        return (
            unsafeBitCast(get, to: Get.self),
            unsafeBitCast(set, to: Set.self),
            unsafeBitCast(can, to: Can.self)
        )
    }()

    public init() {}

    public func controllableDisplays() -> [CGDirectDisplayID] {
        guard let api = Self.api else { return [] }
        return GammaController.displays().filter { api.can($0) }
    }

    public func level(of display: CGDirectDisplayID) -> Double? {
        guard let api = Self.api else { return nil }
        var level: Float = 0
        guard api.get(display, &level) == 0 else { return nil }
        return Double(level)
    }

    @discardableResult
    public func setLevel(_ level: Double, of display: CGDirectDisplayID) -> Bool {
        guard let api = Self.api else { return false }
        return api.set(display, Float(min(max(level, 0), 1))) == 0
    }
}

/// Flicker-free dimming: keeps a display's backlight at full and remembers
/// the level the picture should be dimmed to instead.
///
/// Many backlights dim by pulsing. Held at full they have nothing to pulse for,
/// and the dimming moves into the picture, which the gamma table carries.
///
/// This class only decides levels and moves the backlight. The caller dims
/// the picture, in this order, so the screen dips for a frame instead of flashing:
///
///     taking hold:  adopt()  →  dim the picture  →  raise()
///     letting go:   release()  →  undim the picture
public final class BacklightHold {
    /// The dimmest a held display may go. A lower level with the backlight at full is unreadable.
    public static let minimumLevel = 0.05
    /// At or above this the backlight counts as full.
    static let full = 0.98

    /// Displays being held, each with the level its picture is dimmed to.
    public private(set) var levels: [CGDirectDisplayID: Double] = [:]

    /// Every display whose backlight this left at full, with the level to put back.
    /// Outlives a hold when the display went offline first (a closed lid) or the
    /// app died mid-hold, so save it and pass it back in on the next launch.
    public private(set) var owed: [CGDirectDisplayID: Double]

    private let device: BacklightDevice

    public init(device: BacklightDevice, owed: [CGDirectDisplayID: Double] = [:]) {
        self.device = device
        self.owed = owed
    }

    public var isHolding: Bool { !levels.isEmpty }

    /// True when at least one online display has a backlight that can be held.
    public var isAvailable: Bool { !device.controllableDisplays().isEmpty }

    /// Takes on every controllable display not yet held and drops any that went offline.
    /// Returns true when the held displays or their levels changed.
    @discardableResult
    public func adopt() -> Bool {
        let online = device.controllableDisplays()
        var changed = false

        for display in levels.keys where !online.contains(display) {
            // Its backlight is still at full; `owed` keeps the level for when it returns.
            levels[display] = nil
            changed = true
        }
        for display in online where levels[display] == nil {
            guard let current = device.level(of: display) else { continue }
            // A full backlight with a level on record was left that way by an earlier hold,
            // so the record, not the backlight, says how bright the user wants it.
            let wanted = current >= Self.full ? (owed[display] ?? current) : current
            let level = Self.clamp(wanted)
            levels[display] = level
            owed[display] = level
            changed = true
        }
        return changed
    }

    /// Puts every held backlight at full, including any the brightness keys or
    /// automatic brightness have moved since.
    public func raise() {
        for display in levels.keys {
            if let current = device.level(of: display), current < 0.995 {
                device.setLevel(1, of: display)
            }
        }
    }

    public func setLevel(_ level: Double, for display: CGDirectDisplayID) {
        guard levels[display] != nil else { return }
        let level = Self.clamp(level)
        levels[display] = level
        owed[display] = level
    }

    /// Hands every held backlight back at its level. Returns true when anything was held.
    @discardableResult
    public func release() -> Bool {
        let wasHolding = isHolding
        for (display, level) in levels {
            // If the display has just gone offline this fails, and `owed` keeps its level.
            if device.setLevel(level, of: display) {
                owed[display] = nil
            }
        }
        levels.removeAll()
        return wasHolding
    }

    /// With no hold active, repairs displays left at full by an earlier one:
    /// a display that was offline at release, or a hold cut short by a crash.
    /// Returns true when the record changed.
    @discardableResult
    public func settle() -> Bool {
        guard !isHolding, !owed.isEmpty else { return false }
        var changed = false
        for display in device.controllableDisplays() {
            guard let level = owed[display] else { continue }
            // Below full, the user has already set it themselves; leave it.
            if let current = device.level(of: display), current >= Self.full {
                device.setLevel(level, of: display)
            }
            owed[display] = nil
            changed = true
        }
        return changed
    }

    private static func clamp(_ level: Double) -> Double {
        min(max(level, minimumLevel), 1)
    }
}
