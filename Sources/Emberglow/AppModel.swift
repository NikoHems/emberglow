import AppKit
import EmberglowCore
import ServiceManagement

struct Preset: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var kelvin: Double
    /// Nil leaves the brightness where it is.
    var brightness: Double?

    static let builtIn: [Preset] = [
        Preset(id: "daylight", name: "Daylight", kelvin: 6500),
        Preset(id: "sunset", name: "Sunset", kelvin: 4200),
        Preset(id: "lamplight", name: "Lamplight", kelvin: 2700),
        Preset(id: "candle", name: "Candle", kelvin: 1900),
        Preset(id: "ember", name: "Ember", kelvin: 1200),
        Preset(id: "darkroom", name: "Darkroom", kelvin: 500),
    ]

    /// The everyday name for a color temperature.
    static func name(for kelvin: Double) -> String {
        switch kelvin {
        case 5400...: return "Daylight"
        case 3400..<5400: return "Sunset"
        case 2250..<3400: return "Lamplight"
        case 1500..<2250: return "Candle"
        case 800..<1500: return "Ember"
        default: return "Darkroom"
        }
    }
}

/// A display whose backlight Emberglow is holding at full, dimmed in the picture instead.
struct HeldBacklight: Identifiable, Equatable {
    let id: CGDirectDisplayID
    var name: String
    var level: Double
}

/// Everything the panel shows and everything that reaches the display.
@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    /// Software dimming stops here so the screen can't be made unreadable.
    static let brightnessFloor = 0.15
    static let maxCustomPresets = 6

    @Published private(set) var isOn: Bool
    /// The warmth the user set by hand. The schedule, when it is driving, ignores it.
    @Published private(set) var manualKelvin: Double
    @Published private(set) var brightness: Double
    @Published private(set) var schedule: Schedule
    /// While set, a manual change is holding the schedule off until this time.
    @Published private(set) var pausedUntil: Date?
    @Published private(set) var customPresets: [Preset]
    @Published private(set) var reducesDithering: Bool
    /// The user's wish for flicker-free dimming. It only takes effect while Emberglow is on
    /// and a display with a controllable backlight is connected.
    @Published private(set) var flickerFree: Bool
    @Published private(set) var heldBacklights: [HeldBacklight] = []
    /// True when a connected display has a backlight Emberglow can hold.
    @Published private(set) var canHoldBacklight = false
    @Published private(set) var launchesAtLogin = false
    @Published private(set) var loginItemProblem: String?
    @Published private(set) var now = Date()

    let canReduceDithering: Bool

    private let gamma = GammaController()
    private let hold: BacklightHold
    private let defaults: UserDefaults
    /// False for previews and snapshots, which must not touch the screen or saved settings.
    private let isLive: Bool
    private var heartbeat: Timer?
    private var fade: Timer?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var hotKey: HotKey?

    init(isLive: Bool = true, defaults: UserDefaults = .standard, backlight: BacklightDevice = SystemBacklight()) {
        self.isLive = isLive
        self.defaults = defaults

        isOn = defaults.object(forKey: Key.isOn) as? Bool ?? true
        manualKelvin = ColorTemperature.clamp(defaults.object(forKey: Key.kelvin) as? Double ?? ColorTemperature.neutral)
        brightness = Self.clampBrightness(defaults.object(forKey: Key.brightness) as? Double ?? 1)
        schedule = Self.decode(Schedule.self, defaults.data(forKey: Key.schedule)) ?? .standard
        customPresets = Self.decode([Preset].self, defaults.data(forKey: Key.customPresets)) ?? []
        canReduceDithering = Dithering.isSupported
        reducesDithering = canReduceDithering && defaults.bool(forKey: Key.reducesDithering)
        flickerFree = defaults.bool(forKey: Key.flickerFree)

        let saved = defaults.dictionary(forKey: Key.backlightOwed) as? [String: Double] ?? [:]
        var owed: [CGDirectDisplayID: Double] = [:]
        for (key, level) in saved {
            if let id = CGDirectDisplayID(key) { owed[id] = level }
        }
        hold = BacklightHold(device: backlight, owed: owed)

        if isLive {
            launchesAtLogin = SMAppService.mainApp.status == .enabled
            canHoldBacklight = hold.isAvailable
        }
    }

    // MARK: What the screen shows

    /// True when the schedule, not the slider, decides the warmth.
    var followsSchedule: Bool { isOn && schedule.isOn && pausedUntil == nil }

    var kelvin: Double {
        followsSchedule ? schedule.kelvin(at: now) : manualKelvin
    }

    var targetTint: Tint {
        isOn ? ColorTemperature.tint(kelvin: kelvin).scaled(by: brightness) : .identity
    }

    /// True when the screen differs from its normal picture.
    var isFiltering: Bool { !targetTint.isIdentity || !heldBacklights.isEmpty }

    /// Extra dimming for each held display, standing in for its backlight.
    /// Kept from stacking with Brightness into an unreadable picture.
    private var gains: [CGDirectDisplayID: Double] {
        hold.levels.mapValues { level in
            min(1, max(level, BacklightHold.minimumLevel / brightness))
        }
    }

    // MARK: Intents

    func setOn(_ on: Bool) {
        isOn = on
        save()
        syncBacklight()
        show(animated: true)
    }

    func toggle() { setOn(!isOn) }

    func setKelvin(_ kelvin: Double, animated: Bool = false) {
        manualKelvin = ColorTemperature.clamp(kelvin)
        if schedule.isOn {
            pausedUntil = schedule.nextBoundary(after: Date())
        }
        wake()
        save()
        show(animated: animated)
    }

    func setBrightness(_ value: Double, animated: Bool = false) {
        brightness = Self.clampBrightness(value)
        wake()
        save()
        show(animated: animated)
    }

    /// Changing a setting while Emberglow is off turns it on.
    private func wake() {
        guard !isOn else { return }
        isOn = true
        syncBacklight()
    }

    func use(_ preset: Preset) {
        if let level = preset.brightness {
            brightness = Self.clampBrightness(level)
        }
        setKelvin(preset.kelvin, animated: true)
    }

    func isCurrent(_ preset: Preset) -> Bool {
        guard isOn, abs(preset.kelvin - kelvin) < 25 else { return false }
        guard let level = preset.brightness else { return true }
        return abs(level - brightness) < 0.005
    }

    var canSaveCurrentAsPreset: Bool {
        customPresets.count < Self.maxCustomPresets
            && !(Preset.builtIn + customPresets).contains { isCurrent($0) && ($0.brightness != nil || brightness == 1) }
    }

    func saveCurrentAsPreset() {
        guard canSaveCurrentAsPreset else { return }
        let rounded = ColorTemperature.rounded(kelvin)
        let name = "\(Int(rounded))K · \(Int((brightness * 100).rounded()))%"
        customPresets.append(Preset(id: UUID().uuidString, name: name, kelvin: rounded, brightness: brightness))
        save()
    }

    func remove(_ preset: Preset) {
        customPresets.removeAll { $0.id == preset.id }
        save()
    }

    func updateSchedule(_ change: (inout Schedule) -> Void) {
        let shown = kelvin
        var edited = schedule
        change(&edited)
        if schedule.isOn && !edited.isOn {
            // Turning the schedule off keeps whatever is on screen.
            manualKelvin = shown
        }
        schedule = edited
        pausedUntil = nil
        save()
        show(animated: true)
    }

    func resumeSchedule() {
        pausedUntil = nil
        show(animated: true)
    }

    func setReducesDithering(_ on: Bool) {
        guard canReduceDithering else { return }
        reducesDithering = on
        if isLive { Dithering.setEnabled(!on) }
        save()
    }

    func setFlickerFree(_ on: Bool) {
        flickerFree = on
        save()
        syncBacklight()
    }

    /// Sets how bright a held display's picture is, in place of its brightness keys.
    func setBacklightLevel(_ level: Double, for display: CGDirectDisplayID) {
        guard isLive else { return }
        hold.setLevel(level, for: display)
        publishBacklights()
        save()
        gamma.apply(gamma.applied, gains: gains)
    }

    func setLaunchesAtLogin(_ on: Bool) {
        guard isLive else { return }
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginItemProblem = nil
        } catch {
            loginItemProblem = "Couldn't change the login item. Move Emberglow to Applications, open it from there and try again."
        }
        launchesAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: Lifecycle

    func start() {
        guard isLive, heartbeat == nil else { return }
        syncBacklight()
        show(animated: true)
        if reducesDithering { Dithering.setEnabled(false) }

        // Follows the schedule and puts the tint back if macOS has replaced it.
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.beat() }
        }
        RunLoop.main.add(timer, forMode: .common)
        heartbeat = timer

        // macOS resets gamma tables after these; put ours back.
        let workspace = NSWorkspace.shared.notificationCenter
        watch(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification)
        watch(workspace, NSWorkspace.didWakeNotification)
        watch(workspace, NSWorkspace.screensDidWakeNotification)
        watch(workspace, NSWorkspace.sessionDidBecomeActiveNotification)

        hotKey = HotKey.controlOptionCommandD { [weak self] in self?.toggle() }
    }

    func shutdown() {
        // A copy that never started has nothing of its own to undo.
        guard isLive, heartbeat != nil else { return }
        heartbeat?.invalidate()
        fade?.invalidate()
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        // Backlights go back down before the picture is undimmed.
        hold.release()
        save()
        gamma.restore()
        if reducesDithering { Dithering.setEnabled(true) }
    }

    /// Sets state for an offscreen render of the panel. Never reaches the display.
    func stage(kelvin: Double, brightness: Double, schedule: Schedule, at date: Date, held: [HeldBacklight] = [], canHold: Bool = false) {
        precondition(!isLive)
        isOn = true
        manualKelvin = kelvin
        self.brightness = brightness
        self.schedule = schedule
        pausedUntil = nil
        now = date
        heldBacklights = held
        flickerFree = !held.isEmpty
        canHoldBacklight = canHold || !held.isEmpty
    }

    // MARK: Driving the display

    private func show(animated: Bool) {
        guard isLive else { return }
        fade?.invalidate()
        fade = nil

        let from = gamma.applied
        guard animated, !from.isClose(to: targetTint, tolerance: 0.01) else {
            gamma.apply(targetTint, gains: gains)
            return
        }

        let started = Date()
        let duration = 0.6
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else {
                    timer.invalidate()
                    return
                }
                let t = min(Date().timeIntervalSince(started) / duration, 1)
                let eased = t * t * (3 - 2 * t)
                self.gamma.apply(from.mixed(with: self.targetTint, amount: eased), gains: self.gains)
                if t >= 1 {
                    timer.invalidate()
                    self.fade = nil
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        fade = timer
    }

    private func beat() {
        now = Date()
        if let until = pausedUntil, until <= now {
            pausedUntil = nil
            show(animated: true)
            return
        }
        syncBacklight()
        guard fade == nil else { return }
        let target = targetTint
        if !gamma.isShowing(target, gains: gains) || !gamma.isIntact() {
            gamma.apply(target, gains: gains)
        }
        if reducesDithering, Dithering.isEnabled == true {
            Dithering.setEnabled(false)
        }
    }

    // MARK: Flicker-free dimming

    /// Brings the backlights in line with what the user asked for: held at full while
    /// Emberglow is on with flicker-free dimming, otherwise handed back at their level.
    private func syncBacklight() {
        guard isLive else { return }
        if isOn && flickerFree {
            if hold.adopt() {
                // Dim the picture before the backlight rises, so the screen never flashes.
                gamma.apply(gamma.applied, gains: gains)
                save()
            }
            hold.raise()
        } else if hold.release() {
            // The backlight is back down; now the picture can come back up.
            gamma.apply(gamma.applied, gains: gains)
            save()
        } else if hold.settle() {
            save()
        }
        publishBacklights()
    }

    private func publishBacklights() {
        let held = hold.levels
            .map { HeldBacklight(id: $0.key, name: Self.displayName($0.key), level: $0.value) }
            .sorted { $0.id < $1.id }
        if held != heldBacklights { heldBacklights = held }
        let available = hold.isAvailable
        if available != canHoldBacklight { canHoldBacklight = available }
    }

    private static func displayName(_ display: CGDirectDisplayID) -> String {
        if CGDisplayIsBuiltin(display) != 0 { return "Built-in display" }
        let screen = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == display
        }
        return screen?.localizedName ?? "Display"
    }

    private func watch(_ center: NotificationCenter, _ name: Notification.Name) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reassert() }
        }
        observers.append((center, token))
    }

    /// The reset can land a moment after the notification, so write more than once.
    private func reassert() {
        for delay in [0.2, 1.5, 4.0] {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard let self else { return }
                self.syncBacklight()
                guard self.fade == nil else { return }
                self.gamma.apply(self.targetTint, gains: self.gains)
                if self.reducesDithering { Dithering.setEnabled(false) }
            }
        }
    }

    // MARK: Saved settings

    private enum Key {
        static let isOn = "isOn"
        static let kelvin = "kelvin"
        static let brightness = "brightness"
        static let schedule = "schedule"
        static let customPresets = "customPresets"
        static let reducesDithering = "reducesDithering"
        static let flickerFree = "flickerFree"
        static let backlightOwed = "backlightOwed"
    }

    private func save() {
        guard isLive else { return }
        defaults.set(isOn, forKey: Key.isOn)
        defaults.set(manualKelvin, forKey: Key.kelvin)
        defaults.set(brightness, forKey: Key.brightness)
        defaults.set(try? JSONEncoder().encode(schedule), forKey: Key.schedule)
        defaults.set(try? JSONEncoder().encode(customPresets), forKey: Key.customPresets)
        defaults.set(reducesDithering, forKey: Key.reducesDithering)
        defaults.set(flickerFree, forKey: Key.flickerFree)
        // Saved on every change so a crash mid-hold can be picked up on the next launch.
        var owed: [String: Double] = [:]
        for (display, level) in hold.owed { owed[String(display)] = level }
        defaults.set(owed, forKey: Key.backlightOwed)
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ data: Data?) -> T? {
        data.flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private static func clampBrightness(_ value: Double) -> Double {
        min(max(value, brightnessFloor), 1)
    }
}
