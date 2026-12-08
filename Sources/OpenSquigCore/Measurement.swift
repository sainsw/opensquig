import Foundation

/// A headphone frequency response measurement, optionally per ear.
public struct HeadphoneMeasurement: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    /// Where it came from, e.g. "oratory1990 · GRAS 43AG-7" or a file name.
    public var source: String
    public var left: Curve?
    public var right: Curve?
    /// A target published alongside the measurement (e.g. the rig's AutoEq target).
    public var suggestedTarget: Curve?

    public init(
        id: UUID = UUID(), name: String, source: String = "",
        left: Curve?, right: Curve?, suggestedTarget: Curve? = nil
    ) {
        self.id = id
        self.name = name
        self.source = source
        self.left = left
        self.right = right
        self.suggestedTarget = suggestedTarget
    }

    /// A single-curve measurement used for both ears.
    public init(name: String, source: String = "", curve: Curve, suggestedTarget: Curve? = nil) {
        self.init(name: name, source: source, left: curve, right: curve, suggestedTarget: suggestedTarget)
    }

    public var isStereo: Bool {
        guard let left, let right else { return false }
        return left != right
    }

    public func curve(for channel: Channel) -> Curve? {
        channel == .left ? (left ?? right) : (right ?? left)
    }

    public var average: Curve? {
        Curve.average([left, right].compactMap { $0 })
    }
}

/// User adjustments applied on top of a target curve.
public struct TargetAdjustments: Codable, Equatable, Sendable {
    public var tiltDBPerOctave: Double = 0
    /// Low shelf at 105 Hz.
    public var bassDB: Double = 0
    /// High shelf at 10 kHz.
    public var trebleDB: Double = 0
    /// Peak around 3 kHz (pinna/ear-gain region).
    public var earGainDB: Double = 0

    public init(tiltDBPerOctave: Double = 0, bassDB: Double = 0, trebleDB: Double = 0, earGainDB: Double = 0) {
        self.tiltDBPerOctave = tiltDBPerOctave
        self.bassDB = bassDB
        self.trebleDB = trebleDB
        self.earGainDB = earGainDB
    }

    public var isNeutral: Bool { self == TargetAdjustments() }

    var shapingFilters: [EQFilter] {
        [
            EQFilter(type: .lowShelf, frequency: 105, gainDB: bassDB, q: 0.707),
            EQFilter(type: .highShelf, frequency: 10000, gainDB: trebleDB, q: 0.707),
            EQFilter(type: .peak, frequency: 3000, gainDB: earGainDB, q: 1.0),
        ].filter { $0.gainDB != 0 }
    }

    public func apply(to curve: Curve) -> Curve {
        let filters = shapingFilters
        return curve
            .tilted(dbPerOctave: tiltDBPerOctave)
            .mapValues { f, v in v + filters.reduce(0) { $0 + $1.responseDB(at: f) } }
    }
}

/// A named target curve.
public struct Target: Codable, Equatable, Identifiable, Sendable {
    public var id: String { name }
    public var name: String
    public var curve: Curve

    public init(name: String, curve: Curve) {
        self.name = name
        self.curve = curve
    }

    public static let flat = Target(name: "Flat", curve: .flat())
}
