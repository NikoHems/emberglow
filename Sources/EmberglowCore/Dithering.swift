import Foundation
import IOKit

/// Temporal dithering: on Apple silicon the display pipeline flickers pixels
/// between neighbouring shades to fake extra color depth. Each framebuffer
/// exposes an `enableDither` switch for it.
///
/// The switch is undocumented. It resets on restart and can reset when a
/// display reconnects, so callers re-assert it.
public enum Dithering {
    private static let key = "enableDither" as CFString

    /// True when at least one framebuffer exposes the switch.
    public static var isSupported: Bool { isEnabled != nil }

    /// True when any framebuffer is dithering, false when all are off,
    /// nil when no framebuffer exposes the switch.
    public static var isEnabled: Bool? {
        var states: [Bool] = []
        forEachFramebuffer { service in
            let value = IORegistryEntryCreateCFProperty(service, key, kCFAllocatorDefault, 0)?.takeRetainedValue()
            if let on = value as? Bool { states.append(on) }
        }
        return states.isEmpty ? nil : states.contains(true)
    }

    /// Returns true when every framebuffer accepted the change.
    @discardableResult
    public static func setEnabled(_ enabled: Bool) -> Bool {
        var accepted = true
        var found = false
        forEachFramebuffer { service in
            found = true
            let value: CFBoolean = enabled ? kCFBooleanTrue : kCFBooleanFalse
            if IORegistryEntrySetCFProperty(service, key, value) != KERN_SUCCESS { accepted = false }
        }
        return found && accepted
    }

    private static func forEachFramebuffer(_ body: (io_service_t) -> Void) {
        // The switch lives on the framebuffer shim; AppleCLCD2 is its concrete class
        // on current hardware, kept as a fallback in case the base class is renamed.
        for className in ["IOMobileFramebufferShim", "AppleCLCD2"] {
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS else {
                continue
            }
            defer { IOObjectRelease(iterator) }

            var matched = false
            while true {
                let service = IOIteratorNext(iterator)
                guard service != 0 else { break }
                defer { IOObjectRelease(service) }
                guard let value = IORegistryEntryCreateCFProperty(service, key, kCFAllocatorDefault, 0) else { continue }
                value.release()
                matched = true
                body(service)
            }
            if matched { return }
        }
    }
}
