import EmberglowCore
import SwiftUI

struct PanelView: View {
    @EnvironmentObject private var model: AppModel

    private var light: Color { ColorTemperature.color(kelvin: model.kelvin) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            readout
            warmthSlider
            brightnessSlider
            ForEach(model.heldBacklights) { held in
                backlightSlider(held)
            }
            rule
            presets
            rule
            scheduleSection
            rule
            footer
        }
        .padding(16)
        .frame(width: 320)
        .background(backdrop)
        .foregroundStyle(Palette.text)
        .font(.system(size: 12))
        .tint(Palette.amber)
        .environment(\.colorScheme, .dark)
    }

    // MARK: Header and readout

    private var header: some View {
        HStack(spacing: 7) {
            Image(systemName: "sun.horizon.fill")
                .foregroundStyle(Palette.amber)
            Text("Emberglow")
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            Toggle("Emberglow", isOn: Binding(get: { model.isOn }, set: { model.setOn($0) }))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }

    private var readout: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(String(Int(ColorTemperature.rounded(model.kelvin))))
                    .font(.system(size: 46, weight: .semibold, design: .rounded).monospacedDigit())
                Text("K")
                    .font(.system(size: 20, weight: .medium, design: .rounded))
                    .opacity(0.6)
                Spacer()
                Text(Preset.name(for: model.kelvin))
                    .font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(light)
            .opacity(model.isOn ? 1 : 0.35)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(Int(ColorTemperature.rounded(model.kelvin))) kelvin, \(Preset.name(for: model.kelvin))")

            status
        }
    }

    @ViewBuilder
    private var status: some View {
        HStack(spacing: 6) {
            Text(statusText)
                .foregroundStyle(Palette.muted)
            if model.isOn, model.schedule.isOn, model.pausedUntil != nil {
                Button("Resume") { model.resumeSchedule() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.amber)
            }
        }
        .font(.system(size: 11.5))
    }

    private var statusText: String {
        guard model.isOn else { return "Off. Your screen is unchanged." }
        if let until = model.pausedUntil, model.schedule.isOn {
            return "Schedule paused until \(Self.clock(until))."
        }
        guard model.schedule.isOn else {
            return model.isFiltering ? "Stays here until you change it." : "No filter. Drag Warmth to begin."
        }
        switch model.schedule.phase(at: model.now) {
        case .day: return "Daylight until \(Self.clock(minutes: model.schedule.windDownStart))."
        case .windingDown: return "Warming until \(Self.clock(minutes: model.schedule.fullyWarmBy))."
        case .night: return "Night warmth until \(Self.clock(minutes: model.schedule.morning))."
        case .waking: return "Returning to daylight."
        }
    }

    // MARK: Sliders

    private var warmthSlider: some View {
        VStack(spacing: 6) {
            HStack {
                SectionLabel("Warmth")
                Spacer()
                Text(verbatim: "\(Int(ColorTemperature.rounded(model.kelvin)))K")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Palette.muted)
            }
            TrackSlider(
                value: Binding(
                    get: { ColorTemperature.warmth(forKelvin: model.kelvin) },
                    set: { model.setKelvin(ColorTemperature.kelvin(forWarmth: $0)) }
                ),
                label: "Warmth",
                valueText: "\(Int(ColorTemperature.rounded(model.kelvin))) kelvin"
            ) {
                LinearGradient(stops: Self.warmthStops, startPoint: .leading, endPoint: .trailing)
            }
        }
    }

    private var brightnessSlider: some View {
        let floor = AppModel.brightnessFloor
        let percent = "\(Int((model.brightness * 100).rounded()))%"
        return VStack(spacing: 6) {
            HStack {
                SectionLabel("Brightness")
                Spacer()
                Text(percent)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Palette.muted)
            }
            TrackSlider(
                value: Binding(
                    get: { (model.brightness - floor) / (1 - floor) },
                    set: { model.setBrightness(floor + $0 * (1 - floor)) }
                ),
                label: "Brightness",
                valueText: percent
            ) {
                LinearGradient(
                    colors: [Color.white.opacity(0.07), Palette.text.opacity(0.9)],
                    startPoint: .leading, endPoint: .trailing
                )
            }
        }
    }

    /// Stands in for the brightness keys of a display whose backlight is held at full.
    private func backlightSlider(_ held: HeldBacklight) -> some View {
        let floor = BacklightHold.minimumLevel
        let percent = "\(Int((held.level * 100).rounded()))%"
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionLabel(held.name)
                Spacer()
                Text(percent)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Palette.muted)
            }
            TrackSlider(
                value: Binding(
                    get: { (held.level - floor) / (1 - floor) },
                    set: { model.setBacklightLevel(floor + $0 * (1 - floor), for: held.id) }
                ),
                label: "\(held.name) level",
                valueText: percent
            ) {
                LinearGradient(
                    colors: [Color.white.opacity(0.07), Palette.text.opacity(0.9)],
                    startPoint: .leading, endPoint: .trailing
                )
            }
            Text("Backlight held at full. This slider replaces the brightness keys.")
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The warmth track shows the real color at each slider position.
    private static let warmthStops: [Gradient.Stop] = (0...24).map { step in
        let position = Double(step) / 24
        return Gradient.Stop(
            color: ColorTemperature.color(kelvin: ColorTemperature.kelvin(forWarmth: position)),
            location: position
        )
    }

    // MARK: Presets

    private var presets: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionLabel("Presets")
                Spacer()
                Button {
                    model.saveCurrentAsPreset()
                } label: {
                    Label("Save current", systemImage: "plus")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.plain)
                .foregroundStyle(model.canSaveCurrentAsPreset ? Palette.amber : Palette.muted.opacity(0.6))
                .disabled(!model.canSaveCurrentAsPreset)
                .help("Save this warmth and brightness as a preset")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(Preset.builtIn) { preset in
                    PresetChip(preset: preset, isCurrent: model.isCurrent(preset)) { model.use(preset) }
                }
                ForEach(model.customPresets) { preset in
                    PresetChip(preset: preset, isCurrent: model.isCurrent(preset)) { model.use(preset) }
                        .contextMenu {
                            Button("Remove preset") { model.remove(preset) }
                        }
                }
            }
        }
    }

    // MARK: Schedule

    private var scheduleSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel("Evening schedule")
                Spacer()
                Toggle(
                    "Evening schedule",
                    isOn: Binding(
                        get: { model.schedule.isOn },
                        set: { on in model.updateSchedule { $0.isOn = on } }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
            }

            if model.schedule.isOn {
                DayStrip(schedule: model.schedule, now: model.now)
                    .padding(.bottom, 2)
                timeRow("Start warming", \.windDownStart)
                timeRow("Fully warm by", \.fullyWarmBy)
                timeRow("Back to daylight", \.morning)
                HStack {
                    Text("Night warmth")
                    Spacer()
                    Picker(
                        "Night warmth",
                        selection: Binding(
                            get: { model.schedule.nightKelvin },
                            set: { kelvin in model.updateSchedule { $0.nightKelvin = kelvin } }
                        )
                    ) {
                        ForEach(Preset.builtIn.dropFirst()) { preset in
                            Text(verbatim: "\(preset.name) · \(Int(preset.kelvin))K").tag(preset.kelvin)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
                }
            } else {
                Text("Warm the screen gradually each evening and return to daylight in the morning.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func timeRow(_ title: String, _ field: WritableKeyPath<Schedule, Int>) -> some View {
        HStack {
            Text(title)
            Spacer()
            DatePicker(
                title,
                selection: Binding(
                    get: {
                        let minutes = model.schedule[keyPath: field]
                        return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
                    },
                    set: { date in
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                        model.updateSchedule { $0[keyPath: field] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0) }
                    }
                ), displayedComponents: .hourAndMinute
            )
            .labelsHidden()
            .datePickerStyle(.field)
            .controlSize(.small)
            .fixedSize()
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 9) {
            Toggle(
                "Open at login",
                isOn: Binding(
                    get: { model.launchesAtLogin },
                    set: { model.setLaunchesAtLogin($0) }
                ))
            if let problem = model.loginItemProblem {
                Text(problem)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Toggle(
                "Flicker-free dimming",
                isOn: Binding(
                    get: { model.flickerFree },
                    set: { model.setFlickerFree($0) }
                )
            )
            .disabled(!model.canHoldBacklight && !model.flickerFree)
            .help(
                "Holds the backlight at full and dims the picture instead, for displays that pulse their backlight to dim. Uses more battery, and very low levels lose some color depth. Works best with automatic brightness turned off."
            )
            if !model.canHoldBacklight {
                Text(
                    model.flickerFree
                        ? "Waiting for a display whose backlight macOS controls."
                        : "Needs a display whose backlight macOS controls, such as the built-in one."
                )
                .font(.system(size: 11))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 20)
                .padding(.top, -4)
            }
            if model.canReduceDithering {
                Toggle(
                    "Reduce dithering",
                    isOn: Binding(
                        get: { model.reducesDithering },
                        set: { model.setReducesDithering($0) }
                    )
                )
                .help("Stops the display pipeline flickering pixels between shades to fake extra colors. Fine gradients may show slight banding.")
            }
            HStack {
                Text("⌃⌥⌘D turns Emberglow on or off")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .controlSize(.small)
            }
            .padding(.top, 1)
        }
        .toggleStyle(.checkbox)
    }

    // MARK: Chrome

    private var rule: some View {
        Rectangle()
            .fill(Palette.line)
            .frame(height: 1)
    }

    /// A glow in the color the screen is being lit with, fading into the panel.
    private var backdrop: some View {
        ZStack {
            Palette.ink
            RadialGradient(
                colors: [light.opacity(model.isOn ? 0.20 : 0), .clear],
                center: UnitPoint(x: 0.2, y: 0),
                startRadius: 0,
                endRadius: 260
            )
        }
    }

    // MARK: Formatting

    private static func clock(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    private static func clock(minutes: Int) -> String {
        let date = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
        return clock(date)
    }
}
