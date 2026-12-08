import Foundation

/// A frequency response: dB values at ascending frequencies.
public struct Curve: Codable, Equatable, Sendable {
    public var frequencies: [Double]
    public var values: [Double]

    public init(frequencies: [Double], values: [Double]) {
        precondition(frequencies.count == values.count, "frequency/value count mismatch")
        // Sort and drop non-positive frequencies so interpolation is well-defined.
        let pairs = zip(frequencies, values).filter { $0.0 > 0 && $0.1.isFinite }.sorted { $0.0 < $1.0 }
        self.frequencies = pairs.map(\.0)
        self.values = pairs.map(\.1)
    }

    public var isEmpty: Bool { frequencies.isEmpty }

    /// Log-spaced frequencies from `low` to `high` inclusive.
    public static func logGrid(from low: Double = 20, to high: Double = 20000, pointsPerOctave: Int = 48) -> [Double] {
        let octaves = log2(high / low)
        let n = max(2, Int((octaves * Double(pointsPerOctave)).rounded()) + 1)
        return (0..<n).map { low * pow(2, octaves * Double($0) / Double(n - 1)) }
    }

    public static func flat(on grid: [Double] = logGrid(), value: Double = 0) -> Curve {
        Curve(frequencies: grid, values: Array(repeating: value, count: grid.count))
    }

    /// Value at `f`, linear in log-frequency; clamps outside the measured range.
    public func value(at f: Double) -> Double {
        guard let first = frequencies.first, let last = frequencies.last else { return 0 }
        if f <= first { return values[0] }
        if f >= last { return values[values.count - 1] }
        var lo = 0, hi = frequencies.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if frequencies[mid] <= f { lo = mid } else { hi = mid }
        }
        let t = log(f / frequencies[lo]) / log(frequencies[hi] / frequencies[lo])
        return values[lo] + t * (values[hi] - values[lo])
    }

    public func resampled(to grid: [Double]) -> Curve {
        Curve(frequencies: grid, values: grid.map(value(at:)))
    }

    public func mapValues(_ transform: (Double, Double) -> Double) -> Curve {
        Curve(frequencies: frequencies, values: zip(frequencies, values).map(transform))
    }

    public static func + (lhs: Curve, rhs: Curve) -> Curve {
        lhs.mapValues { f, v in v + rhs.value(at: f) }
    }

    public static func - (lhs: Curve, rhs: Curve) -> Curve {
        lhs.mapValues { f, v in v - rhs.value(at: f) }
    }

    public func offset(by db: Double) -> Curve { mapValues { _, v in v + db } }

    /// Mean level within ±`octaves` of `centre`. Zero octaves means the single point.
    public func level(around centre: Double, octaves: Double) -> Double {
        guard octaves > 0 else { return value(at: centre) }
        let low = centre / pow(2, octaves), high = centre * pow(2, octaves)
        let grid = Curve.logGrid(from: low, to: high, pointsPerOctave: 24)
        return grid.map(value(at:)).reduce(0, +) / Double(grid.count)
    }

    /// Shift so the level around `centre` is 0 dB.
    public func normalized(at centre: Double = 630, octaves: Double = 2) -> Curve {
        offset(by: -level(around: centre, octaves: octaves))
    }

    /// Fractional-octave smoothing (e.g. `fraction: 3` = 1/3 octave), averaged in dB.
    public func smoothed(fraction: Double) -> Curve {
        guard fraction > 0, frequencies.count > 2 else { return self }
        let half = 0.5 / fraction
        let logF = frequencies.map { log2($0) }
        var out = [Double](repeating: 0, count: values.count)
        var lo = 0, hi = 0
        var sum = 0.0
        for i in values.indices {
            while hi < values.count && logF[hi] <= logF[i] + half { sum += values[hi]; hi += 1 }
            while lo < hi && logF[lo] < logF[i] - half { sum -= values[lo]; lo += 1 }
            out[i] = sum / Double(hi - lo)
        }
        return Curve(frequencies: frequencies, values: out)
    }

    /// Add a dB/octave tilt pivoting at `pivot`.
    public func tilted(dbPerOctave: Double, pivot: Double = 1000) -> Curve {
        guard dbPerOctave != 0 else { return self }
        return mapValues { f, v in v + dbPerOctave * log2(f / pivot) }
    }

    /// Average of several curves on a common grid (e.g. left and right).
    public static func average(_ curves: [Curve], on grid: [Double] = logGrid()) -> Curve? {
        guard !curves.isEmpty else { return nil }
        let values = grid.map { f in curves.map { $0.value(at: f) }.reduce(0, +) / Double(curves.count) }
        return Curve(frequencies: grid, values: values)
    }
}
