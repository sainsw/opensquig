import Foundation

/// Exports a preset as a stereo 32-bit float WAV impulse response, for
/// convolution engines (e.g. Roon, foobar2000, CamillaDSP, JamesDSP).
public enum WAVExport {
    /// Impulse response of the preset's IIR cascade (minimum phase by construction).
    public static func impulseResponse(
        _ preset: EQPreset, sampleRate: Double, length: Int = 16384
    ) -> (left: [Float], right: [Float]) {
        func render(_ channel: Channel) -> [Float] {
            let coeffs = preset.effectiveFilters(for: channel).map { $0.coefficients(sampleRate: sampleRate) }
            var states = [BiquadState](repeating: BiquadState(), count: coeffs.count)
            let gain = pow(10, preset.effectivePreampDB / 20) * (preset.invertPolarity ? -1 : 1)
            var out = [Float](repeating: 0, count: length)
            for n in 0..<length {
                var x = n == 0 ? gain : 0
                for i in coeffs.indices { x = states[i].process(x, coeffs[i]) }
                out[n] = Float(x)
            }
            return out
        }
        return (render(.left), render(.right))
    }

    public static func wavData(_ preset: EQPreset, sampleRate: Int = 48000, length: Int = 16384) -> Data {
        let ir = impulseResponse(preset, sampleRate: Double(sampleRate), length: length)
        return encode(left: ir.left, right: ir.right, sampleRate: sampleRate)
    }

    /// IEEE float, 2 channels, interleaved.
    public static func encode(left: [Float], right: [Float], sampleRate: Int) -> Data {
        let frames = min(left.count, right.count)
        let channels = 2, bytesPerSample = 4
        let dataSize = frames * channels * bytesPerSample
        var d = Data()
        func u32(_ v: Int) { var x = UInt32(v).littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: Int) { var x = UInt16(v).littleEndian; d.append(Data(bytes: &x, count: 2)) }
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + dataSize)
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16)
        u16(3) // WAVE_FORMAT_IEEE_FLOAT
        u16(channels); u32(sampleRate)
        u32(sampleRate * channels * bytesPerSample)
        u16(channels * bytesPerSample); u16(32)
        d.append(contentsOf: Array("data".utf8)); u32(dataSize)
        d.reserveCapacity(d.count + dataSize)
        for i in 0..<frames {
            for s in [left[i], right[i]] {
                var bits = s.bitPattern.littleEndian
                d.append(Data(bytes: &bits, count: 4))
            }
        }
        return d
    }
}
