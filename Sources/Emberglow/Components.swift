import EmberglowCore
import SwiftUI

enum Palette {
    /// Panel background: near-black with a little warmth, so it stays calm under a red tint.
    static let ink = Color(red: 0.071, green: 0.059, blue: 0.055)
    static let text = Color(red: 0.96, green: 0.93, blue: 0.89)
    static let muted = Color(red: 0.96, green: 0.93, blue: 0.89).opacity(0.52)
    static let raised = Color.white.opacity(0.065)
    static let line = Color.white.opacity(0.09)
    /// Control accent. The readout and swatches use the live light color instead.
    static let amber = Color(red: 0.97, green: 0.60, blue: 0.24)
}

extension Tint {
    var color: Color { Color(red: r, green: g, blue: b) }
}

extension ColorTemperature {
    /// The color white turns into at this temperature.
    static func color(kelvin: Double) -> Color { tint(kelvin: kelvin).color }
}

struct SectionLabel: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.9)
            .foregroundStyle(Palette.muted)
    }
}

/// A slider whose track is a picture of what it controls. `value` runs 0...1.
struct TrackSlider<Track: View>: View {
    @Binding var value: Double
    let label: String
    let valueText: String
    @ViewBuilder var track: Track

    private let height: CGFloat = 22
    private let step = 0.02

    var body: some View {
        GeometryReader { geometry in
            let travel = max(geometry.size.width - height, 1)
            ZStack(alignment: .leading) {
                track
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
                Circle()
                    .fill(Color.white)
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.28), lineWidth: 1))
                    .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                    .padding(3)
                    .frame(width: height, height: height)
                    .offset(x: travel * value)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    value = min(max((drag.location.x - height / 2) / travel, 0), 1)
                }
            )
        }
        .frame(height: height)
        .focusable()
        .onKeyPress(.leftArrow) { nudge(-step) }
        .onKeyPress(.rightArrow) { nudge(step) }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(valueText)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: _ = nudge(step)
            case .decrement: _ = nudge(-step)
            @unknown default: break
            }
        }
    }

    private func nudge(_ delta: Double) -> KeyPress.Result {
        value = min(max(value + delta, 0), 1)
        return .handled
    }
}

struct PresetChip: View {
    let preset: Preset
    let isCurrent: Bool
    let action: () -> Void

    var body: some View {
        let light = ColorTemperature.color(kelvin: preset.kelvin)
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(light)
                    .frame(width: 8, height: 8)
                Text(preset.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 8).fill(isCurrent ? Color.white.opacity(0.13) : Palette.raised))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(isCurrent ? light.opacity(0.85) : .clear, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(preset.name), \(Int(preset.kelvin)) kelvin")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// The schedule drawn across one day, midnight to midnight, with a marker for now.
struct DayStrip: View {
    let schedule: Schedule
    let now: Date

    var body: some View {
        VStack(spacing: 5) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(LinearGradient(stops: stops, startPoint: .leading, endPoint: .trailing))
                        .frame(height: 8)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 1).frame(height: 8))
                    Capsule()
                        .fill(Color.white)
                        .overlay(Capsule().strokeBorder(Color.black.opacity(0.35), lineWidth: 1))
                        .frame(width: 4, height: 16)
                        .offset(x: (geometry.size.width - 4) * Schedule.minuteOfDay(now) / 1440)
                }
                .frame(height: 16)
            }
            .frame(height: 16)

            HStack {
                ForEach(["00", "06", "12", "18", "24"], id: \.self) { hour in
                    Text(hour)
                    if hour != "24" { Spacer() }
                }
            }
            .font(.system(size: 9, weight: .medium).monospacedDigit())
            .foregroundStyle(Palette.muted)
        }
        .accessibilityHidden(true)
    }

    private var stops: [Gradient.Stop] {
        (0...96).map { quarter in
            let minute = Double(quarter) * 15
            return Gradient.Stop(
                color: ColorTemperature.color(kelvin: schedule.kelvin(atMinute: minute)),
                location: minute / 1440
            )
        }
    }
}
