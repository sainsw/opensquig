import Foundation

/// Frequency weightings used to loudness-match A/B comparisons.
public enum LoudnessWeighting: String, Codable, CaseIterable, Sendable {
    /// ITU-R BS.1770 K-weighting (pre-filter + RLB high-pass).
    case k
    /// IEC 61672 A-weighting.
    case a
    case unweighted

    public var displayName: String {
        switch self {
        case .k: return "K-weighting"
        case .a: return "A-weighting"
        case .unweighted: return "Unweighted"
        }
    }

    /// Weighting gain in dB at `f`.
    public func gainDB(at f: Double) -> Double {
        switch self {
        case .unweighted:
            return 0
        case .a:
            let f2 = f * f
            let num = 12194.0 * 12194.0 * f2 * f2
            let den = (f2 + 20.6 * 20.6)
                * ((f2 + 107.7 * 107.7) * (f2 + 737.9 * 737.9)).squareRoot()
                * (f2 + 12194.0 * 12194.0)
            return 20 * log10(num / den) + 2.0
        case .k:
            // BS.1770-4 coefficients, defined at 48 kHz.
            let fs = 48000.0
            let stage1 = BiquadCoefficients(
                b0: 1.53512485958697, b1: -2.69169618940638, b2: 1.19839281085285,
                a1: -1.69065929318241, a2: 0.73248077421585)
            let stage2 = BiquadCoefficients(
                b0: 1, b1: -2, b2: 1, a1: -1.99004745483398, a2: 0.99007225036621)
            return stage1.magnitudeDB(at: f, sampleRate: fs) + stage2.magnitudeDB(at: f, sampleRate: fs)
        }
    }
}

public enum Loudness {
    /// Change in weighted loudness (dB) caused by `eqResponseDB`, assuming a
    /// pink-noise programme (equal energy per octave, i.e. per log-grid point).
    ///
    /// Subtract this from the EQ'd signal (or add it to the bypassed one) for a
    /// level-matched A/B.
    public static func gainChangeDB(
        eqResponseDB: [Double], frequencies: [Double], weighting: LoudnessWeighting
    ) -> Double {
        var reference = 0.0, equalised = 0.0
        for (f, eq) in zip(frequencies, eqResponseDB) {
            let w = pow(10, weighting.gainDB(at: f) / 10)
            reference += w
            equalised += w * pow(10, eq / 10)
        }
        guard reference > 0, equalised > 0 else { return 0 }
        return 10 * log10(equalised / reference)
    }
}
