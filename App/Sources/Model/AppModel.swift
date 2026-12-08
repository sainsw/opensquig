import Foundation
import Observation
import OpenSquigCore
import SwiftUI

struct GraphPoint: Hashable {
    let frequency: Double
    let db: Double
}

struct GraphSeries: Identifiable {
    enum Kind { case measurement, target, eq, result }
    let id: String
    let kind: Kind
    let color: Color
    let points: [GraphPoint]
}

@MainActor
@Observable
final class AppModel {
    // MARK: Presets

    var presets: [EQPreset] { didSet { persistAndApply() } }
    var selectedPresetID: UUID? { didSet { persistAndApply() } }

    var preset: EQPreset {
        get { presets.first { $0.id == selectedPresetID } ?? presets[0] }
        set {
            if let i = presets.firstIndex(where: { $0.id == newValue.id }) { presets[i] = newValue }
        }
    }

    // MARK: Measurement and target

    var measurement: HeadphoneMeasurement? { didSet { persist() } }
    var target: Target { didSet { persist() } }
    var targetAdjustments: TargetAdjustments { didSet { persist() } }
    var importedTargets: [Target] { didSet { persist() } }
    var graph: GraphSettings { didSet { persist() } }
    var autoEQSettings: AutoEQSettings { didSet { persist() } }

    // MARK: Audio

    @ObservationIgnored let engine = SystemAudioEngine()
    var outputDevices: [AudioDevice] = []
    var outputDeviceUID: String? { didSet { persist(); if isEnabled { restartEngine() } } }
    var isEnabled = false { didSet { isEnabled ? restartEngine() : stopEngine() } }
    var volumeDB: Double { didSet { persistAndApply() } }
    /// A/B: true plays the unprocessed signal, level matched.
    var isBypassed = false { didSet { applyToEngine() } }
    var weighting: LoudnessWeighting { didSet { persistAndApply() } }
    var tone = ToneSettings() { didSet { applyToEngine() } }

    // MARK: Status

    var headphoneIndex: [HeadphoneEntry] = []
    var isLoadingIndex = false
    var isRunningAutoEQ = false
    var lastAutoEQError: Double?
    var errorMessage: String?

    init() {
        let s = Persistence.load()
        presets = s.presets.isEmpty ? [EQPreset(name: "Default")] : s.presets
        selectedPresetID = s.selectedPresetID ?? s.presets.first?.id
        measurement = s.measurement
        target = s.target
        targetAdjustments = s.targetAdjustments
        importedTargets = s.importedTargets
        graph = s.graph
        autoEQSettings = s.autoEQ
        outputDeviceUID = s.outputDeviceUID
        volumeDB = s.volumeDB
        weighting = s.weighting
        if selectedPresetID == nil { selectedPresetID = presets.first?.id }
        refreshDevices()
    }

    @ObservationIgnored private var saveTask: Task<Void, Never>?

    /// Debounced so slider drags don't write to disk on every tick.
    private func persist() {
        let state = SavedState(
            presets: presets, selectedPresetID: selectedPresetID, measurement: measurement,
            target: target, targetAdjustments: targetAdjustments, importedTargets: importedTargets,
            graph: graph, autoEQ: autoEQSettings, outputDeviceUID: outputDeviceUID,
            volumeDB: volumeDB, weighting: weighting)
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            Persistence.save(state)
        }
    }

    private func persistAndApply() {
        persist()
        applyToEngine()
    }

    // MARK: Engine

    func refreshDevices() {
        outputDevices = AudioDevices.outputDevices()
    }

    var selectedOutputDevice: AudioDevice? {
        if let uid = outputDeviceUID, let d = outputDevices.first(where: { $0.uid == uid }) { return d }
        let def = AudioDevices.defaultOutputDevice()
        return outputDevices.first { $0.id == def } ?? outputDevices.first
    }

    private func restartEngine() {
        refreshDevices()
        guard let device = selectedOutputDevice else {
            errorMessage = "No output device found."
            isEnabled = false
            return
        }
        do {
            try engine.start(outputDevice: device)
            errorMessage = nil
            applyToEngine()
        } catch {
            errorMessage = "Couldn't start system EQ: \(error.localizedDescription). " +
                "Check System Settings › Privacy & Security › Screen & System Audio Recording."
            isEnabled = false
        }
    }

    private func stopEngine() {
        engine.stop()
        tone.isPlaying = false
    }

    /// Weighted loudness change the EQ (including preamp) causes. The bypassed
    /// side of an A/B gets this gain so both sides sound equally loud.
    var eqLoudnessChangeDB: Double {
        let grid = Curve.logGrid(pointsPerOctave: 12)
        let response = preset.response(for: .left, at: grid)
        return Loudness.gainChangeDB(eqResponseDB: response, frequencies: grid, weighting: weighting)
    }

    var levelMatchAB = true { didSet { applyToEngine() } }

    func applyToEngine() {
        let config = RenderConfig(
            preset: preset, sampleRate: engine.sampleRate, volumeDB: volumeDB,
            bypass: isBypassed, levelMatchDB: levelMatchAB ? eqLoudnessChangeDB : 0, tone: tone)
        engine.pipeline.update(config)
    }

    // MARK: Presets

    func addPreset(_ new: EQPreset = EQPreset(name: "New preset")) {
        presets.append(new)
        selectedPresetID = new.id
    }

    func duplicateSelected() {
        var copy = preset
        copy.id = UUID()
        copy.name += " copy"
        for i in copy.filters.indices { copy.filters[i].id = UUID() }
        addPreset(copy)
    }

    func deletePreset(_ id: UUID) {
        guard presets.count > 1 else { return }
        presets.removeAll { $0.id == id }
        if selectedPresetID == id { selectedPresetID = presets.first?.id }
    }

    func addFilter(frequency: Double = 1000) {
        preset.filters.append(EQFilter(type: .peak, frequency: frequency, gainDB: 0, q: 1.41))
    }

    func autoPreamp() {
        preset.preampDB = preset.recommendedPreampDB()
    }

    // MARK: Measurements and targets

    func loadIndexIfNeeded() async {
        guard headphoneIndex.isEmpty, !isLoadingIndex else { return }
        isLoadingIndex = true
        defer { isLoadingIndex = false }
        do {
            headphoneIndex = try await RemoteData.headphoneIndex()
        } catch {
            errorMessage = "Couldn't load headphone list: \(error.localizedDescription)"
        }
    }

    func load(_ entry: HeadphoneEntry) async {
        do {
            measurement = try await RemoteData.measurement(for: entry)
        } catch {
            errorMessage = "Couldn't load \(entry.name): \(error.localizedDescription)"
        }
    }

    func selectTarget(named name: String) async {
        if name == Target.flat.name { target = .flat; return }
        if name == Self.rigTargetName, let t = measurement?.suggestedTarget {
            target = Target(name: Self.rigTargetName, curve: t)
            return
        }
        if let t = importedTargets.first(where: { $0.name == name }) { target = t; return }
        do {
            target = try await RemoteData.target(named: name)
        } catch {
            errorMessage = "Couldn't load target \(name): \(error.localizedDescription)"
        }
    }

    static let rigTargetName = "Measurement's own target"

    var adjustedTarget: Curve { targetAdjustments.apply(to: target.curve) }

    // MARK: Auto-EQ

    func runAutoEQ(stereo: Bool, replace: Bool) async {
        guard let measurement else { return }
        isRunningAutoEQ = true
        defer { isRunningAutoEQ = false }
        let settings = autoEQSettings
        let targetCurve = adjustedTarget
        let result = await Task.detached(priority: .userInitiated) { () -> AutoEQResult? in
            if stereo { return AutoEQ.fitStereo(measurement: measurement, target: targetCurve, settings: settings) }
            guard let avg = measurement.average else { return nil }
            return AutoEQ.fit(measurement: avg, target: targetCurve, settings: settings)
        }.value
        guard let result else { return }
        var p = preset
        p.filters = (replace ? [] : p.filters) + result.filters
        p.preampDB = EQPreset(filters: p.filters, tilt: p.tilt).recommendedPreampDB()
        preset = p
        lastAutoEQError = result.rmsErrorDB
    }

    // MARK: Graph

    private var plotGrid: [Double] { Curve.logGrid(pointsPerOctave: 48) }

    private func prepare(_ curve: Curve) -> Curve {
        var c = curve.resampled(to: plotGrid)
        if graph.smoothing > 0 { c = c.smoothed(fraction: graph.smoothing) }
        return c.normalized(at: graph.normalizeFrequency, octaves: graph.normalizeOctaves)
    }

    var series: [GraphSeries] {
        let grid = plotGrid
        var out: [GraphSeries] = []
        func points(_ c: Curve) -> [GraphPoint] { zip(c.frequencies, c.values).map { GraphPoint(frequency: $0, db: $1) } }

        if graph.showTarget {
            out.append(GraphSeries(id: "Target: \(target.name)", kind: .target, color: .secondary, points: points(prepare(adjustedTarget))))
        }

        if let m = measurement {
            let channels: [(String, Channel?, Color)] = graph.showLeftRight && m.isStereo
                ? [("L", .left, .blue), ("R", .right, .red)]
                : [("", nil, .blue)]
            for (label, channel, color) in channels {
                guard let raw = channel.flatMap({ m.curve(for: $0) }) ?? m.average else { continue }
                let measured = prepare(raw)
                out.append(GraphSeries(id: "\(m.name) \(label)".trimmingCharacters(in: .whitespaces), kind: .measurement, color: color.opacity(0.6), points: points(measured)))
                if graph.showResult {
                    let eq = preset.filterResponse(for: channel ?? .left, at: grid)
                    let result = Curve(frequencies: grid, values: zip(measured.values, eq).map(+))
                        .normalized(at: graph.normalizeFrequency, octaves: graph.normalizeOctaves)
                    out.append(GraphSeries(id: "With EQ \(label)".trimmingCharacters(in: .whitespaces), kind: .result, color: channel == .right ? .orange : .green, points: points(result)))
                }
            }
        }

        if graph.showEQ {
            let eqChannels: [Channel] = preset.hasPerChannelFilters ? [.left, .right] : [.left]
            for ch in eqChannels {
                let label = preset.hasPerChannelFilters ? " \(ch == .left ? "L" : "R")" : ""
                let values = preset.response(for: ch, at: grid)
                out.append(GraphSeries(id: "EQ\(label)", kind: .eq, color: ch == .left ? .purple : .pink, points: zip(grid, values).map { GraphPoint(frequency: $0, db: $1) }))
            }
        }
        return out
    }
}
