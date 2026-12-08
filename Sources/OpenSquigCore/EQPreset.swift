import Foundation

/// Which ear a filter applies to.
public enum ChannelSelection: String, Codable, CaseIterable, Sendable {
    case both, left, right

    public func includes(_ channel: Channel) -> Bool {
        switch self {
        case .both: return true
        case .left: return channel == .left
        case .right: return channel == .right
        }
    }
}

public enum Channel: String, Codable, CaseIterable, Sendable {
    case left, right
}

/// One parametric EQ band.
public struct EQFilter: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var enabled: Bool
    public var type: FilterType
    public var frequency: Double
    public var gainDB: Double
    public var q: Double
    public var channel: ChannelSelection

    public init(
        id: UUID = UUID(), enabled: Bool = true, type: FilterType = .peak,
        frequency: Double, gainDB: Double = 0, q: Double = 0.707, channel: ChannelSelection = .both
    ) {
        self.id = id
        self.enabled = enabled
        self.type = type
        self.frequency = frequency
        self.gainDB = gainDB
        self.q = q
        self.channel = channel
    }

    public func coefficients(sampleRate: Double) -> BiquadCoefficients {
        BiquadCoefficients.design(type: type, frequency: frequency, gainDB: gainDB, q: q, sampleRate: sampleRate)
    }

    public func responseDB(at frequency: Double, sampleRate: Double = EQPreset.analysisSampleRate) -> Double {
        guard enabled else { return 0 }
        return coefficients(sampleRate: sampleRate).magnitudeDB(at: frequency, sampleRate: sampleRate)
    }
}

/// Broadband dB/octave tilt, realised as a cascade of octave-spaced shelves.
public struct TiltSettings: Codable, Equatable, Sendable {
    public var dbPerOctave: Double
    /// Leave 250 Hz–2 kHz flat and tilt only the bass and treble.
    public var excludeMidrange: Bool

    public init(dbPerOctave: Double = 0, excludeMidrange: Bool = false) {
        self.dbPerOctave = dbPerOctave
        self.excludeMidrange = excludeMidrange
    }

    public static let pivot = 1000.0
    public static let midrange: ClosedRange<Double> = 250...2000

    /// The ideal tilt curve, 0 dB at the pivot (or across the midrange when excluded).
    public func idealDB(at f: Double) -> Double {
        if excludeMidrange {
            if f < Self.midrange.lowerBound { return dbPerOctave * log2(f / Self.midrange.lowerBound) }
            if f > Self.midrange.upperBound { return dbPerOctave * log2(f / Self.midrange.upperBound) }
            return 0
        }
        return dbPerOctave * log2(f / Self.pivot)
    }

    /// Shelf cascade plus a broadband gain offset that reproduces `idealDB`.
    ///
    /// Each high shelf adds one octave's worth of slope, centred half way between
    /// octave nodes. The staircase ripple is well under 0.5 dB for slopes up to
    /// ±2 dB/octave.
    public func realisation() -> (filters: [EQFilter], offsetDB: Double) {
        guard dbPerOctave != 0 else { return ([], 0) }
        var filters: [EQFilter] = []
        var lo = 10.0
        while lo < 20000 {
            let hi = lo * 2
            // Each shelf contributes the ideal curve's rise across its octave,
            // so the midrange exclusion (zero rise) falls out naturally.
            let step = idealDB(at: hi) - idealDB(at: lo)
            if abs(step) > 1e-6 {
                filters.append(EQFilter(type: .highShelf, frequency: lo * 2.0.squareRoot(), gainDB: step, q: 0.6))
            }
            lo = hi
        }
        // Broadband offset: least-squares fit of cascade to ideal over 20 Hz–20 kHz.
        let grid = Curve.logGrid(pointsPerOctave: 12)
        let residual = grid.map { f in idealDB(at: f) - filters.reduce(0) { $0 + $1.responseDB(at: f) } }
        let offset = residual.reduce(0, +) / Double(residual.count)
        return (filters, offset)
    }
}

/// A complete EQ preset: filters, preamp and tilt.
public struct EQPreset: Codable, Equatable, Identifiable, Sendable {
    /// Sample rate used for drawing curves and auto-EQ. 48 kHz is the
    /// convention used by Equalizer APO / AutoEq exports.
    public static let analysisSampleRate = 48000.0

    public var id: UUID
    public var name: String
    public var filters: [EQFilter]
    public var preampDB: Double
    public var tilt: TiltSettings
    /// Invert polarity of the output.
    public var invertPolarity: Bool

    public init(
        id: UUID = UUID(), name: String = "Untitled", filters: [EQFilter] = [],
        preampDB: Double = 0, tilt: TiltSettings = TiltSettings(), invertPolarity: Bool = false
    ) {
        self.id = id
        self.name = name
        self.filters = filters
        self.preampDB = preampDB
        self.tilt = tilt
        self.invertPolarity = invertPolarity
    }

    /// User filters plus the tilt cascade, for one channel.
    public func effectiveFilters(for channel: Channel) -> [EQFilter] {
        filters.filter { $0.enabled && $0.channel.includes(channel) } + tilt.realisation().filters
    }

    /// Preamp plus the tilt cascade's gain offset.
    public var effectivePreampDB: Double { preampDB + tilt.realisation().offsetDB }

    /// Filter response in dB (no preamp) on the given frequencies.
    public func filterResponse(for channel: Channel, at frequencies: [Double]) -> [Double] {
        let fs = Self.analysisSampleRate
        let coeffs = effectiveFilters(for: channel).map { $0.coefficients(sampleRate: fs) }
        let offset = tilt.realisation().offsetDB
        return frequencies.map { f in coeffs.reduce(offset) { $0 + $1.magnitudeDB(at: f, sampleRate: fs) } }
    }

    /// Full response in dB, including preamp.
    public func response(for channel: Channel, at frequencies: [Double]) -> [Double] {
        filterResponse(for: channel, at: frequencies).map { $0 + preampDB }
    }

    /// Preamp that keeps the loudest channel's peak boost at 0 dB, avoiding clipping.
    public func recommendedPreampDB() -> Double {
        let grid = Curve.logGrid()
        let peak = Channel.allCases
            .flatMap { filterResponse(for: $0, at: grid) }
            .max() ?? 0
        return -max(0, (peak * 10).rounded(.up) / 10)
    }

    public var hasPerChannelFilters: Bool { filters.contains { $0.channel != .both } }
}
