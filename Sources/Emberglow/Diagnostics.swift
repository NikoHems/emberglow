import AppKit
import EmberglowCore
import SwiftUI

/// Command-line checks for development. None of them start the menu bar app.
///
///     Emberglow --selftest              write a faint tint, read it back, restore
///     Emberglow --selftest --dithering  also flip the dithering switch off and back on
///     Emberglow --selftest --backlight  also nudge each controllable backlight by 3% and put it back
///     Emberglow --selftest --hold       also run flicker-free dimming on the real picture with a
///                                  pretend backlight (dims the screen by up to 20% for a moment)
///     Emberglow --snapshot out.png [--kelvin 2700] [--brightness 0.8] [--schedule] [--time 20:45]
///                         [--held 0.6] [--off]
///                                  render the panel to a PNG without showing it
@MainActor
enum Diagnostics {
    /// Returns an exit status when `arguments` asked for a check, nil to launch the app.
    static func run(arguments: [String]) -> Int32? {
        if arguments.contains("--selftest") {
            var passed = displaySelfTest()
            if arguments.contains("--dithering") {
                passed = ditheringSelfTest() && passed
            }
            if arguments.contains("--backlight") {
                passed = backlightSelfTest() && passed
            }
            if arguments.contains("--hold") {
                passed = holdSimulation() && passed
            }
            return passed ? 0 : 1
        }
        if let path = value(after: "--snapshot", in: arguments) {
            return snapshot(to: path, arguments: arguments) ? 0 : 1
        }
        return nil
    }

    // MARK: Display round trip

    private static func displaySelfTest() -> Bool {
        let displays = GammaController.displays()
        print("displays online: \(displays.count)")
        guard !displays.isEmpty else {
            print("FAIL  no display to test")
            return false
        }

        // Faint on purpose: enough to read back, hard to notice for a quarter of a second.
        let wanted = ColorTemperature.tint(kelvin: 5600).scaled(by: 0.97)
        let before = displays.map { GammaController.white(on: $0) }

        let gamma = GammaController()
        gamma.apply(wanted)
        Thread.sleep(forTimeInterval: 0.25)
        let measured = displays.map { gamma.measuredTint(on: $0) }
        let intact = gamma.isIntact()
        gamma.restore()
        Thread.sleep(forTimeInterval: 0.1)
        let after = displays.map { GammaController.white(on: $0) }

        var passed = true
        for (index, id) in displays.enumerated() {
            let wrote = measured[index]?.isClose(to: wanted, tolerance: 0.01) ?? false
            let restored: Bool
            if let was = before[index], let now = after[index] {
                restored = was.isClose(to: now, tolerance: 0.005)
            } else {
                restored = false
            }
            print("display \(id): wanted \(describe(wanted)), read back \(measured[index].map(describe) ?? "nothing")")
            print("  \(wrote ? "PASS" : "FAIL")  tint written and read back")
            print("  \(restored ? "PASS" : "FAIL")  table restored afterwards")
            passed = passed && wrote && restored
        }
        print("\(intact ? "PASS" : "FAIL")  controller reports its tables intact while applied")
        return passed && intact
    }

    private static func ditheringSelfTest() -> Bool {
        guard let original = Dithering.isEnabled else {
            print("dithering: no framebuffer exposes the switch on this Mac")
            return true
        }
        print("dithering: currently \(original ? "on" : "off")")
        let acceptedOff = Dithering.setEnabled(false)
        let readsOff = Dithering.isEnabled == false
        let acceptedOn = Dithering.setEnabled(true)
        let readsOn = Dithering.isEnabled == true
        Dithering.setEnabled(original)
        print("  \(acceptedOff && readsOff ? "PASS" : "FAIL")  switched off and read back off")
        print("  \(acceptedOn && readsOn ? "PASS" : "FAIL")  switched on and read back on")
        return acceptedOff && readsOff && acceptedOn && readsOn
    }

    private static func backlightSelfTest() -> Bool {
        let device = SystemBacklight()
        let displays = device.controllableDisplays()
        guard !displays.isEmpty else {
            print("backlight: no connected display has a backlight macOS controls, nothing to test")
            return true
        }
        var passed = true
        for id in displays {
            guard let original = device.level(of: id) else {
                print("backlight \(id): FAIL  could not read the level")
                passed = false
                continue
            }
            // A small step, towards whichever end has room.
            let probe = original > 0.5 ? original - 0.03 : original + 0.03
            let accepted = device.setLevel(probe, of: id)
            Thread.sleep(forTimeInterval: 0.25)
            let moved = device.level(of: id).map { abs($0 - probe) < 0.01 } ?? false
            device.setLevel(original, of: id)
            Thread.sleep(forTimeInterval: 0.25)
            let restored = device.level(of: id).map { abs($0 - original) < 0.01 } ?? false
            print(String(format: "backlight %d: level %.3f, probe %.3f", id, original, probe))
            print("  \(accepted && moved ? "PASS" : "FAIL")  level set and read back")
            print("  \(restored ? "PASS" : "FAIL")  level restored afterwards")
            passed = passed && accepted && moved && restored
        }
        return passed
    }

    // MARK: Flicker-free dimming, end to end

    /// A backlight that only exists in memory, attached to a real display. It notes what
    /// the real picture looked like each time it was moved, which is how the order is checked.
    private final class PretendBacklight: BacklightDevice {
        let display: CGDirectDisplayID
        var level: Double
        var pictureWhenLastMoved: Double?

        init(display: CGDirectDisplayID, level: Double) {
            self.display = display
            self.level = level
        }

        func controllableDisplays() -> [CGDirectDisplayID] { [display] }
        func level(of display: CGDirectDisplayID) -> Double? { display == self.display ? level : nil }

        func setLevel(_ level: Double, of display: CGDirectDisplayID) -> Bool {
            guard display == self.display else { return false }
            pictureWhenLastMoved = GammaController.white(on: display)?.r
            self.level = level
            return true
        }
    }

    /// Drives the real app model and the real gamma table with a pretend backlight.
    /// Everything is exercised except the three system calls that move a real backlight.
    private static func holdSimulation() -> Bool {
        guard let display = GammaController.displays().first, let normal = GammaController.white(on: display)?.r, normal > 0 else {
            print("hold: FAIL  no display to test")
            return false
        }
        let suite = "emberglow.selftest"
        UserDefaults.standard.removePersistentDomain(forName: suite)
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        guard let defaults = UserDefaults(suiteName: suite) else { return false }

        let backlight = PretendBacklight(display: display, level: 0.9)
        let model = AppModel(isLive: true, defaults: defaults, backlight: backlight)
        defer { model.setFlickerFree(false) }

        var passed = true
        func check(_ ok: Bool, _ what: String) {
            print("  \(ok ? "PASS" : "FAIL")  \(what)")
            passed = passed && ok
        }
        func picture() -> Double { (GammaController.white(on: display)?.r ?? 0) / normal }
        func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 0.01 } ?? false }

        print("hold: pretend backlight at 0.90 on display \(display)")
        model.setFlickerFree(true)
        check(near(picture(), 0.9), "taking hold dims the picture to the backlight's level")
        check(backlight.level == 1, "and raises the backlight to full")
        check(near(backlight.pictureWhenLastMoved.map { $0 / normal }, 0.9), "the picture was dimmed before the backlight rose")
        check(model.heldBacklights.map(\.level) == [0.9], "the panel lists the held display")

        model.setBacklightLevel(0.8, for: display)
        check(near(picture(), 0.8), "the level slider dims the picture")
        check(backlight.level == 1, "and leaves the backlight at full")

        backlight.level = 0.6  // as if the brightness keys had been pressed
        model.setBrightness(1)
        model.setOn(false)
        check(near(backlight.level, 0.8), "turning Emberglow off hands the backlight back at the chosen level")
        check(near(backlight.pictureWhenLastMoved.map { $0 / normal }, 0.8), "the backlight came down before the picture came back up")
        check(near(picture(), 1), "and the picture returns to normal")
        check(model.heldBacklights.isEmpty, "nothing is listed as held")

        model.setOn(true)
        check(near(picture(), 0.8) && backlight.level == 1, "turning Emberglow on takes hold again at the same level")

        model.setBrightness(0.5)
        check(near(picture(), 0.4), "Brightness and the display's level multiply")
        model.setBrightness(1)

        model.setFlickerFree(false)
        check(near(backlight.level, 0.8) && near(picture(), 1), "switching the mode off restores backlight and picture")
        check((defaults.dictionary(forKey: "backlightOwed") ?? [:]).isEmpty, "no backlight is left on record as held")
        return passed
    }

    private static func describe(_ tint: Tint) -> String {
        String(format: "(%.3f, %.3f, %.3f)", tint.r, tint.g, tint.b)
    }

    // MARK: Panel snapshot

    private static func snapshot(to path: String, arguments: [String]) -> Bool {
        let model = AppModel(isLive: false, defaults: UserDefaults(suiteName: "emberglow.snapshot") ?? .standard)
        var schedule = Schedule.standard
        schedule.isOn = arguments.contains("--schedule")

        var date = Date()
        if let time = value(after: "--time", in: arguments) {
            let parts = time.split(separator: ":").compactMap { Int($0) }
            if parts.count == 2, let staged = Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: date) {
                date = staged
            }
        }
        let held = value(after: "--held", in: arguments).flatMap(Double.init).map {
            [HeldBacklight(id: 1, name: "Built-in display", level: $0)]
        }
        model.stage(
            kelvin: value(after: "--kelvin", in: arguments).flatMap(Double.init) ?? 2700,
            brightness: value(after: "--brightness", in: arguments).flatMap(Double.init) ?? 1,
            schedule: schedule,
            at: date,
            held: held ?? [],
            canHold: arguments.contains("--can-hold")
        )
        if arguments.contains("--off") { model.setOn(false) }

        _ = NSApplication.shared
        let host = NSHostingView(rootView: PanelView().environmentObject(model))
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)

        // The window is never put on screen; it only gives the controls somewhere to draw.
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))

        // Render at 2x so the image stays sharp on Retina displays.
        let scale = 2
        guard
            let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: Int(host.bounds.width) * scale, pixelsHigh: Int(host.bounds.height) * scale,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            )
        else { return false }
        bitmap.size = host.bounds.size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return false }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            print("wrote \(path) (\(Int(host.bounds.width))×\(Int(host.bounds.height)) pt)")
            return true
        } catch {
            print("could not write \(path): \(error.localizedDescription)")
            return false
        }
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }
}
