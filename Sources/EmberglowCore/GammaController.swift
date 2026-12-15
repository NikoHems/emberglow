import CoreGraphics

/// Tints and dims every connected display by rewriting its gamma table.
///
/// The table sits after the framebuffer, so the change covers everything on
/// screen (and never shows up in screenshots). macOS puts its own table back
/// when the process exits, so a crash cannot leave the screen tinted.
public final class GammaController {
    private struct Table {
        var r: [CGGammaValue]
        var g: [CGGammaValue]
        var b: [CGGammaValue]
    }

    /// Each display's own table, captured before the first write, so a
    /// calibrated display keeps its calibration underneath the tint.
    private var baselines: [CGDirectDisplayID: Table] = [:]

    /// The tint most recently written to every display.
    public private(set) var applied: Tint = .identity

    /// Extra dimming written to individual displays on top of `applied`.
    /// Only displays dimmed below full appear here.
    public private(set) var appliedGains: [CGDirectDisplayID: Double] = [:]

    public init() {}

    public static func displays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    /// Writes `tint` to every display, dimming the displays in `gains` further by their factor.
    /// With nothing to tint and nothing to dim, the displays go back to macOS.
    public func apply(_ tint: Tint, gains: [CGDirectDisplayID: Double] = [:]) {
        let ids = Self.displays()
        let gains = Self.effective(gains, among: ids)
        if tint.isIdentity && gains.isEmpty {
            restore()
            return
        }
        for id in ids {
            // A display seen for the first time still carries the system's table.
            let base = baselines[id] ?? Self.capture(id)
            baselines[id] = base
            Self.write(base, tint: tint.scaled(by: gains[id] ?? 1), to: id)
        }
        baselines = baselines.filter { ids.contains($0.key) }
        applied = tint
        appliedGains = gains
    }

    /// True when the last write already matches `tint` and `gains`.
    public func isShowing(_ tint: Tint, gains: [CGDirectDisplayID: Double] = [:]) -> Bool {
        let gains = Self.effective(gains, among: Self.displays())
        guard applied.isClose(to: tint), gains.count == appliedGains.count else { return false }
        return gains.allSatisfy { display, gain in
            appliedGains[display].map { abs($0 - gain) <= 0.0005 } ?? false
        }
    }

    /// Hands every display back to its ColorSync profile.
    public func restore() {
        if !baselines.isEmpty {
            CGDisplayRestoreColorSyncSettings()
            baselines.removeAll()
        }
        applied = .identity
        appliedGains = [:]
    }

    /// False when macOS has replaced a table since the last write, which it does
    /// after sleep, a display change or a profile switch.
    public func isIntact() -> Bool {
        guard !baselines.isEmpty else { return true }
        for id in Self.displays() {
            guard let measured = measuredTint(on: id) else { return false }
            let expected = applied.scaled(by: appliedGains[id] ?? 1)
            if !measured.isClose(to: expected, tolerance: 0.01) { return false }
        }
        return true
    }

    /// The tint a display is showing right now, its own dimming included,
    /// read back from its table. Nil for a display this controller has not written to.
    public func measuredTint(on id: CGDirectDisplayID) -> Tint? {
        guard let base = baselines[id], let now = Self.read(id), now.r.count == base.r.count else { return nil }
        // The top of the table is where the gains are easiest to read back.
        let i = base.r.count - 1
        guard base.r[i] > 0, base.g[i] > 0, base.b[i] > 0 else { return nil }
        return Tint(
            r: Double(now.r[i] / base.r[i]),
            g: Double(now.g[i] / base.g[i]),
            b: Double(now.b[i] / base.b[i])
        )
    }

    /// The top entry of a display's table as it stands: what full white is sent out as.
    public static func white(on id: CGDirectDisplayID) -> Tint? {
        guard let table = read(id), let r = table.r.last, let g = table.g.last, let b = table.b.last else { return nil }
        return Tint(r: Double(r), g: Double(g), b: Double(b))
    }

    /// Gains worth writing: online displays dimmed below full.
    private static func effective(_ gains: [CGDirectDisplayID: Double], among ids: [CGDirectDisplayID]) -> [CGDirectDisplayID: Double] {
        gains.filter { ids.contains($0.key) && $0.value < 0.9995 }
    }

    // MARK: Tables

    private static func read(_ id: CGDirectDisplayID) -> Table? {
        let capacity = CGDisplayGammaTableCapacity(id)
        guard capacity > 1 else { return nil }
        var r = [CGGammaValue](repeating: 0, count: Int(capacity))
        var g = r
        var b = r
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, capacity, &r, &g, &b, &count) == .success, count > 1 else {
            return nil
        }
        let n = Int(count)
        return Table(r: Array(r.prefix(n)), g: Array(g.prefix(n)), b: Array(b.prefix(n)))
    }

    private static func capture(_ id: CGDirectDisplayID) -> Table {
        if let table = read(id), min(table.r.last ?? 0, table.g.last ?? 0, table.b.last ?? 0) > 0.9 {
            return table
        }
        // No readable table, or one that already looks tinted: fall back to a plain ramp
        // rather than stacking a tint on a tint.
        let n = max(Int(CGDisplayGammaTableCapacity(id)), 256)
        let ramp = (0..<n).map { CGGammaValue($0) / CGGammaValue(n - 1) }
        return Table(r: ramp, g: ramp, b: ramp)
    }

    @discardableResult
    private static func write(_ base: Table, tint: Tint, to id: CGDirectDisplayID) -> Bool {
        let r = base.r.map { $0 * CGGammaValue(tint.r) }
        let g = base.g.map { $0 * CGGammaValue(tint.g) }
        let b = base.b.map { $0 * CGGammaValue(tint.b) }
        return CGSetDisplayTransferByTable(id, UInt32(r.count), r, g, b) == .success
    }
}
