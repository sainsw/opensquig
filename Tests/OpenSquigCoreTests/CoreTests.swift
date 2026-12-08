import XCTest
@testable import OpenSquigCore

final class BiquadTests: XCTestCase {
    func testPeakHasGainAtCentreAndUnityFarAway() {
        let c = BiquadCoefficients.design(type: .peak, frequency: 1000, gainDB: 6, q: 1, sampleRate: 48000)
        XCTAssertEqual(c.magnitudeDB(at: 1000, sampleRate: 48000), 6, accuracy: 0.01)
        XCTAssertEqual(c.magnitudeDB(at: 20, sampleRate: 48000), 0, accuracy: 0.05)
    }

    func testShelvesReachFullGain() {
        let ls = BiquadCoefficients.design(type: .lowShelf, frequency: 105, gainDB: 6, q: 0.707, sampleRate: 48000)
        XCTAssertEqual(ls.magnitudeDB(at: 10, sampleRate: 48000), 6, accuracy: 0.1)
        XCTAssertEqual(ls.magnitudeDB(at: 105, sampleRate: 48000), 3, accuracy: 0.1)
        XCTAssertEqual(ls.magnitudeDB(at: 10000, sampleRate: 48000), 0, accuracy: 0.05)
        let hs = BiquadCoefficients.design(type: .highShelf, frequency: 10000, gainDB: -4, q: 0.707, sampleRate: 48000)
        XCTAssertEqual(hs.magnitudeDB(at: 20000, sampleRate: 48000), -4, accuracy: 0.3)
    }

    func testTimeDomainMatchesMagnitude() {
        // Drive a 1 kHz sine through a +6 dB peak and measure the steady-state amplitude.
        let fs = 48000.0
        let c = BiquadCoefficients.design(type: .peak, frequency: 1000, gainDB: 6, q: 1, sampleRate: fs)
        var s = BiquadState()
        var peak = 0.0
        for n in 0..<9600 {
            let y = s.process(sin(2 * .pi * 1000 * Double(n) / fs), c)
            if n > 4800 { peak = max(peak, abs(y)) }
        }
        XCTAssertEqual(20 * log10(peak), 6, accuracy: 0.05)
    }
}

final class CurveTests: XCTestCase {
    func testInterpolationAndNormalisation() {
        let c = Curve(frequencies: [100, 1000, 10000], values: [10, 0, -10])
        XCTAssertEqual(c.value(at: 316.227766), 5, accuracy: 1e-6)
        XCTAssertEqual(c.value(at: 10), 10)
        XCTAssertEqual(c.normalized(at: 1000, octaves: 0).value(at: 1000), 0, accuracy: 1e-9)
        XCTAssertEqual(c.offset(by: 3).normalized(at: 1000, octaves: 1).level(around: 1000, octaves: 1), 0, accuracy: 1e-9)
    }

    func testSmoothingFlattensNoise() {
        let grid = Curve.logGrid()
        let noisy = Curve(frequencies: grid, values: grid.indices.map { $0 % 2 == 0 ? 1 : -1 })
        let smooth = noisy.smoothed(fraction: 3)
        XCTAssertLessThan(smooth.values[100...300].map(abs).max()!, 0.1)
    }

    func testTiltRealisationTracksIdealSlope() {
        for tilt in [TiltSettings(dbPerOctave: 1), TiltSettings(dbPerOctave: -0.8), TiltSettings(dbPerOctave: 1.5, excludeMidrange: true)] {
            let preset = EQPreset(tilt: tilt)
            let grid = Curve.logGrid(from: 30, to: 15000, pointsPerOctave: 12)
            let actual = preset.filterResponse(for: .left, at: grid)
            for (f, a) in zip(grid, actual) {
                XCTAssertEqual(a, tilt.idealDB(at: f), accuracy: tilt.excludeMidrange ? 0.75 : 0.5, "tilt \(tilt) at \(f) Hz")
            }
        }
    }
}

final class AutoEQTests: XCTestCase {
    func testRecoversKnownEQ() {
        // A measurement that is the inverse of a known EQ should be corrected to the target.
        let known = EQPreset(filters: [
            EQFilter(type: .peak, frequency: 60, gainDB: 5, q: 1.2),
            EQFilter(type: .peak, frequency: 300, gainDB: -4, q: 2),
            EQFilter(type: .peak, frequency: 3000, gainDB: 6, q: 2.5),
        ])
        let grid = Curve.logGrid()
        let measurement = Curve(frequencies: grid, values: known.filterResponse(for: .left, at: grid).map { -$0 })
        let result = AutoEQ.fit(
            measurement: measurement, target: .flat(),
            settings: AutoEQSettings(maxFilters: 6, highFrequency: 10000))
        XCTAssertLessThan(result.rmsErrorDB, 0.5)
        XCTAssertLessThanOrEqual(result.filters.count, 6)
        XCTAssertLessThanOrEqual(result.preampDB, 0)
    }

    func testRespectsFrequencyRange() {
        let grid = Curve.logGrid()
        let measurement = Curve(frequencies: grid, values: grid.map { $0 > 3000 ? -8 : 0 })
        let result = AutoEQ.fit(measurement: measurement, target: .flat(), settings: AutoEQSettings(maxFilters: 5, highFrequency: 1000))
        XCTAssertTrue(result.filters.allSatisfy { $0.frequency <= 1000 })
    }

    func testStereoFitTagsChannels() {
        let grid = Curve.logGrid()
        let l = Curve(frequencies: grid, values: grid.map { $0 < 100 ? -5 : 0 })
        let r = Curve(frequencies: grid, values: grid.map { $0 < 100 ? -2 : 0 })
        let m = HeadphoneMeasurement(name: "x", left: l, right: r)
        let result = AutoEQ.fitStereo(measurement: m, target: .flat())!
        XCTAssertTrue(result.filters.contains { $0.channel == .left })
        XCTAssertTrue(result.filters.contains { $0.channel == .right })
        XCTAssertFalse(result.filters.contains { $0.channel == .both })
    }
}

final class FormatTests: XCTestCase {
    let apo = """
    Preamp: -6.1 dB
    Filter 1: ON LSC Fc 105 Hz Gain 6.4 dB Q 0.70
    Filter 2: ON PK Fc 8800 Hz Gain 5.1 dB Q 1.42
    Filter 3: OFF HSC Fc 10000 Hz Gain -2.1 dB Q 0.70
    """

    func testParseAPO() throws {
        let p = try EqualizerAPO.parse(apo)
        XCTAssertEqual(p.preampDB, -6.1)
        XCTAssertEqual(p.filters.count, 3)
        XCTAssertEqual(p.filters[0].type, .lowShelf)
        XCTAssertEqual(p.filters[1].frequency, 8800)
        XCTAssertEqual(p.filters[1].q, 1.42)
        XCTAssertFalse(p.filters[2].enabled)
    }

    func testAPORoundTripWithChannels() throws {
        var p = try EqualizerAPO.parse(apo)
        p.filters.append(EQFilter(type: .peak, frequency: 500, gainDB: -3, q: 2, channel: .right))
        let text = EqualizerAPO.export(p)
        XCTAssertTrue(text.contains("Channel: R"))
        let back = try EqualizerAPO.parse(text)
        XCTAssertEqual(back.filters.count, 4)
        XCTAssertEqual(back.filters.last?.channel, .right)
        XCTAssertEqual(back.preampDB, -6.1)
    }

    func testCurveFileFormats() throws {
        let csv = "frequency,raw,target\n20,1.5,3\n1000,0,0\n20000,-4,-8\n"
        XCTAssertEqual(try CurveFile.parse(csv, preferredColumn: "raw").value(at: 20), 1.5)
        XCTAssertEqual(try CurveFile.parse(csv, preferredColumn: "target").value(at: 20000), -8)
        let rew = "* Measurement data\n* Freq(Hz) SPL(dB) Phase\n20.0 80.1 0\n40.0 81.0 0\n"
        XCTAssertEqual(try CurveFile.parse(rew).value(at: 40), 81)
        let squig = "20\t95.1\n20.5\t95.0\n"
        XCTAssertEqual(try CurveFile.parse(squig).frequencies.count, 2)
        XCTAssertThrowsError(try CurveFile.parse("hello"))
    }

    func testGraphicEQ() {
        let out = GraphicEQ.export(EQPreset(filters: [EQFilter(type: .peak, frequency: 1000, gainDB: 3, q: 1)]))
        XCTAssertTrue(out.hasPrefix("GraphicEQ: 20 "))
        XCTAssertTrue(out.contains("; 20000 "))
        XCTAssertEqual(GraphicEQ.frequencies.count, Set(GraphicEQ.frequencies).count)
    }

    func testWAVHeaderAndImpulse() {
        let data = WAVExport.wavData(EQPreset(preampDB: -6), sampleRate: 48000, length: 128)
        XCTAssertEqual(data.count, 44 + 128 * 2 * 4)
        XCTAssertEqual(String(decoding: data[0..<4], as: UTF8.self), "RIFF")
        let ir = WAVExport.impulseResponse(EQPreset(preampDB: -6), sampleRate: 48000, length: 4)
        XCTAssertEqual(Double(ir.left[0]), pow(10, -6.0 / 20), accuracy: 1e-6)
        XCTAssertEqual(ir.left[1], 0)
    }

    func testPresetJSONRoundTrip() throws {
        let p = EQPreset(name: "Test", filters: [EQFilter(frequency: 100, gainDB: 2)], tilt: TiltSettings(dbPerOctave: 0.5))
        let back = try JSONDecoder().decode(EQPreset.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(back, p)
    }
}

final class DatabaseTests: XCTestCase {
    func testParseIndex() {
        let md = """
        # Index
        - [1Custom SA02](./crinacle/711%20in-ear/1Custom%20SA02) by crinacle on 711
        - [1MORE Aero (ANC Off)](./HypetheSonics/GRAS%20RA0045%20in-ear/1MORE%20Aero%20(ANC%20Off)) by HypetheSonics on GRAS RA0045
        - [Sennheiser HD 650](./oratory1990/over-ear/Sennheiser%20HD%20650) by oratory1990
        """
        let entries = HeadphoneDatabase.parseIndex(md)
        XCTAssertEqual(entries.count, 3)
        XCTAssertEqual(entries[1].name, "1MORE Aero (ANC Off)")
        XCTAssertEqual(entries[1].rig, "GRAS RA0045")
        XCTAssertEqual(entries[2].rig, "")
        XCTAssertEqual(
            entries[1].csvURL()?.absoluteString,
            "https://raw.githubusercontent.com/jaakkopasanen/AutoEq/master/results/HypetheSonics/GRAS%20RA0045%20in-ear/1MORE%20Aero%20(ANC%20Off)/1MORE%20Aero%20(ANC%20Off).csv")
        XCTAssertTrue(entries[2].matches("hd 650 oratory"))
    }
}

final class LoudnessAndPipelineTests: XCTestCase {
    func testWeightings() {
        XCTAssertEqual(LoudnessWeighting.a.gainDB(at: 1000), 0, accuracy: 0.1)
        XCTAssertEqual(LoudnessWeighting.a.gainDB(at: 100), -19.1, accuracy: 0.2)
        XCTAssertEqual(LoudnessWeighting.k.gainDB(at: 1000), 0.69, accuracy: 0.05) // BS.1770 K-weighting is +0.69 dB at 1 kHz
        XCTAssertGreaterThan(LoudnessWeighting.k.gainDB(at: 10000), 3)
    }

    func testFlatGainChange() {
        let grid = Curve.logGrid()
        let change = Loudness.gainChangeDB(eqResponseDB: grid.map { _ in 3 }, frequencies: grid, weighting: .k)
        XCTAssertEqual(change, 3, accuracy: 1e-9)
    }

    func testPipelineAppliesPreampAndPolarity() {
        let preset = EQPreset(preampDB: -6, invertPolarity: true)
        let pipeline = AudioPipeline(config: RenderConfig(preset: preset, sampleRate: 48000))
        var l = [Float](repeating: 1, count: 64), r = [Float](repeating: 1, count: 64)
        pipeline.render(left: &l, right: &r, frames: 64)
        XCTAssertEqual(Double(l[63]), -pow(10, -6.0 / 20), accuracy: 1e-5)
    }

    func testToneGoesToSelectedEarOnly() {
        var tone = ToneSettings()
        tone.isPlaying = true
        tone.output = .left
        let pipeline = AudioPipeline(config: RenderConfig(preset: EQPreset(), sampleRate: 48000, tone: tone))
        var l = [Float](repeating: 0, count: 480), r = [Float](repeating: 0, count: 480)
        pipeline.render(left: &l, right: &r, frames: 480)
        XCTAssertGreaterThan(l.map(abs).max()!, 0.09)
        XCTAssertEqual(r.map(abs).max()!, 0)
    }
}
