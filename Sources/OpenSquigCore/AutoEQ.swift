import Foundation

/// Settings for automatic parametric EQ fitting.
public struct AutoEQSettings: Codable, Equatable, Sendable {
    public var maxFilters: Int = 10
    /// Correct only inside this range. Defaults to the bass and lower mids,
    /// where measurements are most reliable across rigs and listeners.
    public var lowFrequency: Double = 20
    public var highFrequency: Double = 1000
    public var minQ: Double = 0.5
    public var maxQ: Double = 6
    public var maxBoostDB: Double = 10
    public var maxCutDB: Double = 15
    /// Allow a low shelf (and a high shelf when correcting above 8 kHz).
    public var useShelves: Bool = true
    /// Pre-smooth the error curve, in 1/N octave.
    public var smoothing: Double = 12
    /// Remove a filter if dropping it raises the RMS error by less than this (dB).
    public var pruneThresholdDB: Double = 0.05

    public init() {}

    public init(maxFilters: Int, lowFrequency: Double = 20, highFrequency: Double) {
        self.maxFilters = maxFilters
        self.lowFrequency = lowFrequency
        self.highFrequency = highFrequency
    }
}

public struct AutoEQResult: Sendable {
    public var filters: [EQFilter]
    public var preampDB: Double
    /// RMS error (dB) between corrected measurement and target inside the range.
    public var rmsErrorDB: Double
}

/// Fits peaking/shelf filters so that `measurement + eq ≈ target`.
///
/// 1. Desired correction = target − measurement, normalised in the correction band.
/// 2. Greedy seeding: repeatedly place a filter on the largest remaining error,
///    estimating Q from the width of that error bump.
/// 3. Coordinate-descent refinement of every filter's frequency, gain and Q.
public enum AutoEQ {
    static let grid = Curve.logGrid(from: 20, to: 20000, pointsPerOctave: 48)
    static let fs = EQPreset.analysisSampleRate

    public static func fit(
        measurement: Curve, target: Curve, settings: AutoEQSettings = AutoEQSettings(),
        channel: ChannelSelection = .both
    ) -> AutoEQResult {
        let lowF = max(20, settings.lowFrequency)
        let highF = min(20000, max(settings.highFrequency, lowF * 2))
        let inRange = grid.map { $0 >= lowF && $0 <= highF }
        let weights = zip(grid, inRange).map { f, inside -> Double in
            guard inside else { return 0 }
            // De-emphasise the top octave, where seal and placement dominate.
            return f > 10000 ? 0.5 : 1
        }

        // Desired correction, aligned so its mean in range is ~0 (overall level is the preamp's job).
        var desired = (target.resampled(to: grid) - measurement.resampled(to: grid)).smoothed(fraction: settings.smoothing).values
        let weightSum = max(weights.reduce(0, +), 1e-9)
        let mean = zip(desired, weights).reduce(0) { $0 + $1.0 * $1.1 } / weightSum
        desired = desired.map { $0 - mean }

        var filters: [EQFilter] = []
        var responses: [[Double]] = []

        func total(excluding index: Int? = nil) -> [Double] {
            var sum = [Double](repeating: 0, count: grid.count)
            for (i, r) in responses.enumerated() where i != index {
                for j in sum.indices { sum[j] += r[j] }
            }
            return sum
        }

        func response(_ filter: EQFilter) -> [Double] {
            let c = filter.coefficients(sampleRate: fs)
            return grid.map { c.magnitudeDB(at: $0, sampleRate: fs) }
        }

        func error(_ eq: [Double]) -> Double {
            var e = 0.0
            for j in grid.indices where weights[j] > 0 {
                let d = desired[j] - eq[j]
                e += weights[j] * d * d
            }
            return e / weightSum
        }

        func clamp(_ f: EQFilter) -> EQFilter {
            var f = f
            f.frequency = min(max(f.frequency, lowF), highF)
            f.q = min(max(f.q, f.type == .peak ? settings.minQ : 0.4), f.type == .peak ? settings.maxQ : 1.0)
            f.gainDB = min(max(f.gainDB, -settings.maxCutDB), settings.maxBoostDB)
            return f
        }

        // Seed shelves from the average error at the band edges.
        if settings.useShelves {
            let bassIdx = grid.indices.filter { grid[$0] >= lowF && grid[$0] <= min(60, highF) }
            if lowF < 60, !bassIdx.isEmpty {
                let g = bassIdx.map { desired[$0] }.reduce(0, +) / Double(bassIdx.count)
                if abs(g) > 0.5 {
                    filters.append(clamp(EQFilter(type: .lowShelf, frequency: 105, gainDB: g, q: 0.7, channel: channel)))
                }
            }
            let trebleIdx = grid.indices.filter { grid[$0] >= 10000 && grid[$0] <= highF }
            if highF > 8000, !trebleIdx.isEmpty {
                let g = trebleIdx.map { desired[$0] }.reduce(0, +) / Double(trebleIdx.count)
                if abs(g) > 0.5 {
                    filters.append(clamp(EQFilter(type: .highShelf, frequency: 10000, gainDB: g, q: 0.7, channel: channel)))
                }
            }
            responses = filters.map(response)
        }

        // Greedy seeding of peaking filters.
        while filters.count < settings.maxFilters {
            let eq = total()
            let residual = zip(desired, eq).map { $0 - $1 }
            var best = -1
            var bestScore = 0.0
            for j in grid.indices where weights[j] > 0 {
                let score = abs(residual[j]) * weights[j]
                if score > bestScore { bestScore = score; best = j }
            }
            guard best >= 0, bestScore > 0.3 else { break }

            // Q from the half-height width of the bump around `best`.
            let peak = residual[best]
            var lo = best, hi = best
            while lo > 0 && residual[lo - 1] * peak > 0 && abs(residual[lo - 1]) > abs(peak) / 2 { lo -= 1 }
            while hi < grid.count - 1 && residual[hi + 1] * peak > 0 && abs(residual[hi + 1]) > abs(peak) / 2 { hi += 1 }
            let bwOctaves = max(log2(grid[hi] / grid[lo]), 1.0 / 24)
            let q = pow(2, bwOctaves / 2) / (pow(2, bwOctaves) - 1)

            let f = clamp(EQFilter(type: .peak, frequency: grid[best], gainDB: peak, q: q, channel: channel))
            filters.append(f)
            responses.append(response(f))
        }

        // Coordinate-descent refinement.
        func refine() {
            var steps = (logF: 0.1, gain: 1.0, logQ: 0.2)
            var current = error(total())
            for _ in 0..<60 {
                var improved = false
                for i in filters.indices {
                    let others = total(excluding: i)
                    func trial(_ candidate: EQFilter) -> Bool {
                        let c = clamp(candidate)
                        let r = response(c)
                        let e = error(zip(others, r).map { $0 + $1 })
                        if e < current - 1e-9 {
                            filters[i] = c
                            responses[i] = r
                            current = e
                            return true
                        }
                        return false
                    }
                    for sign in [1.0, -1.0] {
                        var f = filters[i]; f.frequency *= pow(2, sign * steps.logF)
                        if trial(f) { improved = true }
                        f = filters[i]; f.gainDB += sign * steps.gain
                        if trial(f) { improved = true }
                        f = filters[i]; f.q *= pow(2, sign * steps.logQ)
                        if trial(f) { improved = true }
                    }
                }
                if !improved {
                    steps = (steps.logF / 2, steps.gain / 2, steps.logQ / 2)
                    if steps.gain < 0.02 { break }
                }
            }
        }
        refine()

        // Prune filters whose removal barely changes the fit (overfitting, edge stacking).
        var pruned = true
        while pruned && filters.count > 1 {
            pruned = false
            let base = error(total()).squareRoot()
            var cheapest: (index: Int, cost: Double)?
            for i in filters.indices {
                let cost = error(total(excluding: i)).squareRoot() - base
                if cost < (cheapest?.cost ?? .infinity) { cheapest = (i, cost) }
            }
            if let c = cheapest, c.cost < settings.pruneThresholdDB {
                filters.remove(at: c.index)
                responses.remove(at: c.index)
                pruned = true
            }
        }
        refine()

        // Round for presentation, sort by frequency.
        let rounded = filters
            .filter { abs($0.gainDB) >= 0.2 }
            .map { f -> EQFilter in
                var f = f
                f.frequency = f.frequency.rounded()
                f.gainDB = (f.gainDB * 10).rounded() / 10
                f.q = (f.q * 100).rounded() / 100
                return f
            }
            .sorted { $0.frequency < $1.frequency }

        let preset = EQPreset(filters: rounded)
        var finalEQ = [Double](repeating: 0, count: grid.count)
        for r in rounded.map(response) { for j in finalEQ.indices { finalEQ[j] += r[j] } }
        let rms = error(finalEQ).squareRoot()
        return AutoEQResult(filters: rounded, preampDB: preset.recommendedPreampDB(), rmsErrorDB: rms)
    }

    /// Fit each ear separately and tag the filters with their channel.
    public static func fitStereo(
        measurement: HeadphoneMeasurement, target: Curve, settings: AutoEQSettings = AutoEQSettings()
    ) -> AutoEQResult? {
        guard measurement.isStereo, let l = measurement.left, let r = measurement.right else {
            guard let avg = measurement.average else { return nil }
            return fit(measurement: avg, target: target, settings: settings)
        }
        let left = fit(measurement: l, target: target, settings: settings, channel: .left)
        let right = fit(measurement: r, target: target, settings: settings, channel: .right)
        let preset = EQPreset(filters: left.filters + right.filters)
        return AutoEQResult(
            filters: preset.filters,
            preampDB: preset.recommendedPreampDB(),
            rmsErrorDB: max(left.rmsErrorDB, right.rmsErrorDB))
    }
}
