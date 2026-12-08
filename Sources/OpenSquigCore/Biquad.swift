import Foundation

/// Filter shapes supported by the EQ.
public enum FilterType: String, Codable, CaseIterable, Sendable {
    case peak = "PK"
    case lowShelf = "LSC"
    case highShelf = "HSC"
    case lowPass = "LPQ"
    case highPass = "HPQ"

    public var displayName: String {
        switch self {
        case .peak: return "Peak"
        case .lowShelf: return "Low shelf"
        case .highShelf: return "High shelf"
        case .lowPass: return "Low pass"
        case .highPass: return "High pass"
        }
    }

    /// Whether the gain parameter affects this shape.
    public var usesGain: Bool {
        switch self {
        case .peak, .lowShelf, .highShelf: return true
        case .lowPass, .highPass: return false
        }
    }
}

/// Normalised biquad coefficients (a0 == 1).
public struct BiquadCoefficients: Equatable, Sendable {
    public var b0: Double, b1: Double, b2: Double
    public var a1: Double, a2: Double

    public init(b0: Double, b1: Double, b2: Double, a0: Double = 1, a1: Double, a2: Double) {
        self.b0 = b0 / a0
        self.b1 = b1 / a0
        self.b2 = b2 / a0
        self.a1 = a1 / a0
        self.a2 = a2 / a0
    }

    public static let identity = BiquadCoefficients(b0: 1, b1: 0, b2: 0, a1: 0, a2: 0)

    /// RBJ Audio EQ Cookbook designs.
    public static func design(
        type: FilterType, frequency: Double, gainDB: Double, q: Double, sampleRate: Double
    ) -> BiquadCoefficients {
        // Keep the corner safely below Nyquist so high-rate designs stay stable.
        let f0 = min(max(frequency, 1), sampleRate * 0.49)
        let q = max(q, 0.01)
        let a = pow(10, gainDB / 40)
        let w0 = 2 * Double.pi * f0 / sampleRate
        let cosw = cos(w0)
        let alpha = sin(w0) / (2 * q)

        switch type {
        case .peak:
            return BiquadCoefficients(
                b0: 1 + alpha * a, b1: -2 * cosw, b2: 1 - alpha * a,
                a0: 1 + alpha / a, a1: -2 * cosw, a2: 1 - alpha / a)
        case .lowShelf:
            let s = 2 * a.squareRoot() * alpha
            return BiquadCoefficients(
                b0: a * ((a + 1) - (a - 1) * cosw + s),
                b1: 2 * a * ((a - 1) - (a + 1) * cosw),
                b2: a * ((a + 1) - (a - 1) * cosw - s),
                a0: (a + 1) + (a - 1) * cosw + s,
                a1: -2 * ((a - 1) + (a + 1) * cosw),
                a2: (a + 1) + (a - 1) * cosw - s)
        case .highShelf:
            let s = 2 * a.squareRoot() * alpha
            return BiquadCoefficients(
                b0: a * ((a + 1) + (a - 1) * cosw + s),
                b1: -2 * a * ((a - 1) + (a + 1) * cosw),
                b2: a * ((a + 1) + (a - 1) * cosw - s),
                a0: (a + 1) - (a - 1) * cosw + s,
                a1: 2 * ((a - 1) - (a + 1) * cosw),
                a2: (a + 1) - (a - 1) * cosw - s)
        case .lowPass:
            return BiquadCoefficients(
                b0: (1 - cosw) / 2, b1: 1 - cosw, b2: (1 - cosw) / 2,
                a0: 1 + alpha, a1: -2 * cosw, a2: 1 - alpha)
        case .highPass:
            return BiquadCoefficients(
                b0: (1 + cosw) / 2, b1: -(1 + cosw), b2: (1 + cosw) / 2,
                a0: 1 + alpha, a1: -2 * cosw, a2: 1 - alpha)
        }
    }

    /// Constant 0 dB peak gain band-pass (used by the tone generator).
    public static func bandPass(frequency: Double, q: Double, sampleRate: Double) -> BiquadCoefficients {
        let f0 = min(max(frequency, 1), sampleRate * 0.49)
        let w0 = 2 * Double.pi * f0 / sampleRate
        let alpha = sin(w0) / (2 * max(q, 0.01))
        return BiquadCoefficients(
            b0: alpha, b1: 0, b2: -alpha,
            a0: 1 + alpha, a1: -2 * cos(w0), a2: 1 - alpha)
    }

    /// Magnitude response in dB at `frequency`.
    public func magnitudeDB(at frequency: Double, sampleRate: Double) -> Double {
        let w = 2 * Double.pi * frequency / sampleRate
        let c1 = cos(w), s1 = sin(w)
        let c2 = cos(2 * w), s2 = sin(2 * w)
        let numRe = b0 + b1 * c1 + b2 * c2
        let numIm = -(b1 * s1 + b2 * s2)
        let denRe = 1 + a1 * c1 + a2 * c2
        let denIm = -(a1 * s1 + a2 * s2)
        let num = numRe * numRe + numIm * numIm
        let den = denRe * denRe + denIm * denIm
        return 10 * log10(max(num, 1e-30) / max(den, 1e-30))
    }
}

/// Transposed direct form II biquad state, in Double precision.
public struct BiquadState: Sendable {
    public var z1: Double = 0
    public var z2: Double = 0
    public init() {}

    @inline(__always)
    public mutating func process(_ x: Double, _ c: BiquadCoefficients) -> Double {
        let y = c.b0 * x + z1
        z1 = c.b1 * x - c.a1 * y + z2
        z2 = c.b2 * x - c.a2 * y
        return y
    }

    public mutating func reset() { z1 = 0; z2 = 0 }
}
