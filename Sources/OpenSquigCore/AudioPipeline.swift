import Foundation

public struct ToneSettings: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable { case sine, pinkNoise }
    public enum Bandwidth: String, Codable, CaseIterable, Sendable {
        case full, octave, thirdOctave

        /// Band-pass Q for the band, nil for full range.
        var q: Double? {
            switch self {
            case .full: return nil
            case .octave: return 1.414
            case .thirdOctave: return 4.318
            }
        }
    }
    public enum Output: String, Codable, CaseIterable, Sendable { case left, both, right }

    public var isPlaying = false
    public var kind = Kind.sine
    public var frequency = 1000.0
    public var levelDB = -20.0
    public var bandwidth = Bandwidth.full
    public var output = Output.both

    public init() {}
}

/// Everything the render thread needs, prepared off the audio thread.
public final class RenderConfig: @unchecked Sendable {
    public let sampleRate: Double
    let left: [BiquadCoefficients]
    let right: [BiquadCoefficients]
    let gain: Double
    let tone: ToneSettings
    let toneBand: BiquadCoefficients?

    public static let maxFilters = 256

    /// - Parameters:
    ///   - bypass: pass audio through without EQ, for A/B comparison.
    ///   - levelMatchDB: extra gain on the bypassed signal so A/B is loudness matched
    ///     (see `Loudness.gainChangeDB`). Ignored when not bypassed.
    public init(
        preset: EQPreset, sampleRate: Double, volumeDB: Double = 0,
        bypass: Bool = false, levelMatchDB: Double = 0, tone: ToneSettings = ToneSettings()
    ) {
        self.sampleRate = sampleRate
        if bypass {
            left = []
            right = []
            gain = pow(10, (volumeDB + levelMatchDB) / 20)
        } else {
            left = Array(preset.effectiveFilters(for: .left).prefix(Self.maxFilters).map { $0.coefficients(sampleRate: sampleRate) })
            right = Array(preset.effectiveFilters(for: .right).prefix(Self.maxFilters).map { $0.coefficients(sampleRate: sampleRate) })
            gain = pow(10, (preset.effectivePreampDB + volumeDB) / 20) * (preset.invertPolarity ? -1 : 1)
        }
        self.tone = tone
        toneBand = tone.kind == .pinkNoise ? tone.bandwidth.q.map {
            BiquadCoefficients.bandPass(frequency: tone.frequency, q: $0, sampleRate: sampleRate)
        } : nil
    }
}

/// Real-time stereo EQ + tone generator.
///
/// Call `update(_:)` from any thread. `render` runs on the audio thread and
/// never blocks: it picks up a new config only if the lock is free.
public final class AudioPipeline: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: RenderConfig?
    private var config: RenderConfig

    private var leftStates = [BiquadState](repeating: BiquadState(), count: RenderConfig.maxFilters)
    private var rightStates = [BiquadState](repeating: BiquadState(), count: RenderConfig.maxFilters)
    private var currentGain: Double

    // Tone generator state.
    private var phase = 0.0
    private var rng: UInt64 = 0x9E3779B97F4A7C15
    private var pink = [Double](repeating: 0, count: 7)
    private var bandStates = [BiquadState](repeating: BiquadState(), count: 2)

    public init(config: RenderConfig) {
        self.config = config
        currentGain = config.gain
    }

    public func update(_ newConfig: RenderConfig) {
        lock.lock()
        pending = newConfig
        lock.unlock()
    }

    public var sampleRate: Double { config.sampleRate }

    /// Process `frames` samples in place (non-interleaved). Tone is mixed in before the EQ.
    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int) {
        if lock.try() {
            if let p = pending {
                if p.left.count != config.left.count || p.right.count != config.right.count || p.sampleRate != config.sampleRate {
                    for i in leftStates.indices { leftStates[i].reset(); rightStates[i].reset() }
                }
                if p.tone.kind != config.tone.kind || p.tone.bandwidth != config.tone.bandwidth {
                    bandStates[0].reset(); bandStates[1].reset()
                }
                config = p
                pending = nil
            }
            lock.unlock()
        }

        let c = config
        let targetGain = c.gain
        let startGain = currentGain
        let step = frames > 0 ? (targetGain - startGain) / Double(frames) : 0
        let tone = c.tone
        let toneAmp = tone.isPlaying ? pow(10, tone.levelDB / 20) : 0
        let phaseInc = 2 * Double.pi * tone.frequency / c.sampleRate

        for n in 0..<frames {
            var l = Double(left[n])
            var r = Double(right[n])

            if toneAmp > 0 {
                let s = toneAmp * nextToneSample(tone, phaseInc: phaseInc, band: c.toneBand)
                if tone.output != .right { l += s }
                if tone.output != .left { r += s }
            }

            for i in c.left.indices { l = leftStates[i].process(l, c.left[i]) }
            for i in c.right.indices { r = rightStates[i].process(r, c.right[i]) }

            let g = startGain + step * Double(n + 1)
            left[n] = Float(l * g)
            right[n] = Float(r * g)
        }
        currentGain = targetGain
    }

    @inline(__always)
    private func nextToneSample(_ tone: ToneSettings, phaseInc: Double, band: BiquadCoefficients?) -> Double {
        switch tone.kind {
        case .sine:
            let s = sin(phase)
            phase += phaseInc
            if phase > 2 * Double.pi { phase -= 2 * Double.pi }
            return s
        case .pinkNoise:
            // xorshift64* white noise in [-1, 1).
            rng ^= rng >> 12; rng ^= rng << 25; rng ^= rng >> 27
            let white = Double((rng &* 2685821657736338717) >> 11) / Double(1 << 53) * 2 - 1
            // Paul Kellet's refined pink filter.
            pink[0] = 0.99886 * pink[0] + white * 0.0555179
            pink[1] = 0.99332 * pink[1] + white * 0.0750759
            pink[2] = 0.96900 * pink[2] + white * 0.1538520
            pink[3] = 0.86650 * pink[3] + white * 0.3104856
            pink[4] = 0.55000 * pink[4] + white * 0.5329522
            pink[5] = -0.7616 * pink[5] - white * 0.0168980
            var p = (pink[0] + pink[1] + pink[2] + pink[3] + pink[4] + pink[5] + pink[6] + white * 0.5362) * 0.11
            pink[6] = white * 0.115926
            if let band {
                p = bandStates[1].process(bandStates[0].process(p, band), band) * 2
            }
            return p
        }
    }
}
