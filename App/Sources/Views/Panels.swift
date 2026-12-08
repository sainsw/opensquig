import OpenSquigCore
import SwiftUI

// MARK: - Filters

struct FilterPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                LabeledContent("Preamp") {
                    TextField("dB", value: $model.preset.preampDB, format: .number.precision(.fractionLength(1)))
                        .frame(width: 60)
                    Text("dB")
                }
                Button("Auto") { model.autoPreamp() }
                    .help("Lowest preamp that prevents clipping")
                Divider().frame(height: 18)
                LabeledContent("Tilt") {
                    Slider(value: $model.preset.tilt.dbPerOctave, in: -2...2, step: 0.05)
                        .frame(width: 140)
                    Text("\(model.preset.tilt.dbPerOctave, specifier: "%+.2f") dB/oct")
                        .monospacedDigit()
                        .frame(width: 90, alignment: .leading)
                }
                Toggle("Exclude mids", isOn: $model.preset.tilt.excludeMidrange)
                    .help("Keep 250 Hz–2 kHz flat; tilt only bass and treble")
                Toggle("Invert polarity", isOn: $model.preset.invertPolarity)
                Spacer()
                Button { model.addFilter() } label: { Label("Add Filter", systemImage: "plus") }
            }
            .padding(.horizontal)
            .padding(.bottom, 8)

            if model.preset.filters.isEmpty {
                ContentUnavailableView(
                    "No filters", systemImage: "slider.vertical.3",
                    description: Text("Add a filter, run Auto-EQ, or import an Equalizer APO preset."))
            } else {
                filterTable
            }
        }
    }

    private var filterTable: some View {
        @Bindable var model = model
        return Table($model.preset.filters) {
            TableColumn("On") { $f in Toggle("", isOn: $f.enabled).labelsHidden() }
                .width(30)
            TableColumn("Type") { $f in
                Picker("", selection: $f.type) {
                    ForEach(FilterType.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                .labelsHidden()
            }
            .width(110)
            TableColumn("Frequency (Hz)") { $f in
                TextField("Hz", value: $f.frequency, format: .number.precision(.fractionLength(0)))
            }
            TableColumn("Gain (dB)") { $f in
                HStack {
                    Slider(value: $f.gainDB, in: -20...20, step: 0.1)
                    TextField("dB", value: $f.gainDB, format: .number.precision(.fractionLength(1)))
                        .frame(width: 50)
                }
                .disabled(!f.type.usesGain)
            }
            .width(min: 160, ideal: 220)
            TableColumn("Q") { $f in
                TextField("Q", value: $f.q, format: .number.precision(.fractionLength(2)))
            }
            .width(60)
            TableColumn("Ear") { $f in
                Picker("", selection: $f.channel) {
                    Text("Both").tag(ChannelSelection.both)
                    Text("Left").tag(ChannelSelection.left)
                    Text("Right").tag(ChannelSelection.right)
                }
                .labelsHidden()
            }
            .width(80)
            TableColumn("") { $f in
                Button(role: .destructive) {
                    model.preset.filters.removeAll { $0.id == f.id }
                } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless)
            }
            .width(30)
        }
    }
}

// MARK: - Auto-EQ

struct AutoEQPanel: View {
    @Environment(AppModel.self) private var model
    @AppStorage("autoEQStereo") private var stereo = false
    @AppStorage("autoEQReplace") private var replace = true

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Stepper("Filters: \(model.autoEQSettings.maxFilters)", value: $model.autoEQSettings.maxFilters, in: 1...30)
                LabeledContent("Correct from") {
                    TextField("Hz", value: $model.autoEQSettings.lowFrequency, format: .number).frame(width: 70)
                    Text("Hz to")
                    TextField("Hz", value: $model.autoEQSettings.highFrequency, format: .number).frame(width: 70)
                    Text("Hz")
                    Menu("Presets") {
                        Button("Bass only (20–200 Hz)") { setRange(20, 200) }
                        Button("Up to 1 kHz (default)") { setRange(20, 1000) }
                        Button("Up to 5 kHz") { setRange(20, 5000) }
                        Button("Full range (20 Hz–16 kHz)") { setRange(20, 16000) }
                    }
                    .fixedSize()
                }
                LabeledContent("Q range") {
                    TextField("min", value: $model.autoEQSettings.minQ, format: .number).frame(width: 50)
                    Text("to")
                    TextField("max", value: $model.autoEQSettings.maxQ, format: .number).frame(width: 50)
                }
                LabeledContent("Max boost / cut") {
                    TextField("boost", value: $model.autoEQSettings.maxBoostDB, format: .number).frame(width: 50)
                    Text("/")
                    TextField("cut", value: $model.autoEQSettings.maxCutDB, format: .number).frame(width: 50)
                    Text("dB")
                }
                Toggle("Use shelf filters", isOn: $model.autoEQSettings.useShelves)
                Toggle("Fit each ear separately", isOn: $stereo)
                    .disabled(!(model.measurement?.isStereo ?? false))
                Toggle("Replace existing filters", isOn: $replace)
            } footer: {
                Text("Fits filters so the measurement matches the target (\(model.target.name)). Correcting only the bass and lower mids is the safest default: above ~1 kHz, fit and ear shape vary a lot between people.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button {
                    Task { await model.runAutoEQ(stereo: stereo, replace: replace) }
                } label: {
                    Label("Run Auto-EQ", systemImage: "wand.and.stars")
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.measurement == nil || model.isRunningAutoEQ)
                if model.isRunningAutoEQ { ProgressView().controlSize(.small) }
                if let err = model.lastAutoEQError {
                    Text("Residual error: \(err, specifier: "%.2f") dB RMS").foregroundStyle(.secondary)
                }
                if model.measurement == nil {
                    Text("Choose a headphone first.").foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func setRange(_ low: Double, _ high: Double) {
        model.autoEQSettings.lowFrequency = low
        model.autoEQSettings.highFrequency = high
    }
}

// MARK: - Target

struct TargetPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section("Target curve") {
                Picker("Target", selection: Binding(
                    get: { model.target.name },
                    set: { name in Task { await model.selectTarget(named: name) } }
                )) {
                    Text(Target.flat.name).tag(Target.flat.name)
                    if model.measurement?.suggestedTarget != nil {
                        Text(AppModel.rigTargetName).tag(AppModel.rigTargetName)
                    }
                    Divider()
                    ForEach(HeadphoneDatabase.curatedTargets, id: \.self) { Text($0).tag($0) }
                    if !model.importedTargets.isEmpty {
                        Divider()
                        ForEach(model.importedTargets) { Text($0.name).tag($0.name) }
                    }
                    if !isKnown(model.target.name) {
                        Text(model.target.name).tag(model.target.name)
                    }
                }
                Button("Import Target File…") { FileActions.importTarget(model) }
            }
            Section("Adjustments") {
                slider("Tilt", value: $model.targetAdjustments.tiltDBPerOctave, range: -2...2, step: 0.05, unit: "dB/oct")
                slider("Bass (105 Hz shelf)", value: $model.targetAdjustments.bassDB, range: -12...12, step: 0.5, unit: "dB")
                slider("Ear gain (3 kHz)", value: $model.targetAdjustments.earGainDB, range: -10...10, step: 0.5, unit: "dB")
                slider("Treble (10 kHz shelf)", value: $model.targetAdjustments.trebleDB, range: -12...12, step: 0.5, unit: "dB")
                Button("Reset Adjustments") { model.targetAdjustments = TargetAdjustments() }
                    .disabled(model.targetAdjustments.isNeutral)
            }
        }
        .formStyle(.grouped)
    }

    private func isKnown(_ name: String) -> Bool {
        name == Target.flat.name || name == AppModel.rigTargetName
            || HeadphoneDatabase.curatedTargets.contains(name)
            || model.importedTargets.contains { $0.name == name }
    }

    private func slider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, unit: String) -> some View {
        LabeledContent(label) {
            Slider(value: value, in: range, step: step)
            Text("\(value.wrappedValue, specifier: "%+.2f") \(unit)")
                .monospacedDigit()
                .frame(width: 100, alignment: .trailing)
        }
    }
}

// MARK: - Tone generator

struct TonePanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                HStack {
                    Button {
                        model.tone.isPlaying.toggle()
                    } label: {
                        Label(model.tone.isPlaying ? "Stop" : "Play", systemImage: model.tone.isPlaying ? "stop.fill" : "play.fill")
                            .frame(width: 70)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.isEnabled)
                    if !model.isEnabled {
                        Text("Turn System EQ on to play tones through the EQ.").foregroundStyle(.secondary)
                    }
                }
                Picker("Signal", selection: $model.tone.kind) {
                    Text("Sine").tag(ToneSettings.Kind.sine)
                    Text("Pink noise").tag(ToneSettings.Kind.pinkNoise)
                }
                .pickerStyle(.segmented)
                Picker("Bandwidth", selection: $model.tone.bandwidth) {
                    Text("Full range").tag(ToneSettings.Bandwidth.full)
                    Text("1 octave").tag(ToneSettings.Bandwidth.octave)
                    Text("1/3 octave").tag(ToneSettings.Bandwidth.thirdOctave)
                }
                .pickerStyle(.segmented)
                .disabled(model.tone.kind == .sine)
                LabeledContent("Frequency") {
                    Slider(value: Binding(
                        get: { log10(model.tone.frequency) },
                        set: { model.tone.frequency = (pow(10, $0)).rounded() }
                    ), in: log10(20)...log10(20000))
                    TextField("Hz", value: $model.tone.frequency, format: .number.precision(.fractionLength(0)))
                        .frame(width: 70)
                    Text("Hz")
                }
                LabeledContent("Level") {
                    Slider(value: $model.tone.levelDB, in: -60...0, step: 1)
                    Text("\(Int(model.tone.levelDB)) dBFS").monospacedDigit().frame(width: 70, alignment: .trailing)
                }
                Picker("Output", selection: $model.tone.output) {
                    Text("Left").tag(ToneSettings.Output.left)
                    Text("Both").tag(ToneSettings.Output.both)
                    Text("Right").tag(ToneSettings.Output.right)
                }
                .pickerStyle(.segmented)
            }
            Section("Quick actions") {
                HStack {
                    Button("Add filter at \(Int(model.tone.frequency)) Hz") { model.addFilter(frequency: model.tone.frequency) }
                    Button("−1 octave") { model.tone.frequency = max(20, model.tone.frequency / 2) }
                    Button("+1 octave") { model.tone.frequency = min(20000, model.tone.frequency * 2) }
                    Button("1 kHz reference") { model.tone.frequency = 1000 }
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Output

struct OutputPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Toggle("Apply EQ to all system audio", isOn: $model.isEnabled)
                Picker("Output device", selection: Binding(
                    get: { model.selectedOutputDevice?.uid ?? "" },
                    set: { model.outputDeviceUID = $0 }
                )) {
                    ForEach(model.outputDevices) { Text($0.name).tag($0.uid) }
                }
                Button("Refresh Devices") { model.refreshDevices() }
                LabeledContent("Volume") {
                    Slider(value: $model.volumeDB, in: -60...0, step: 0.5)
                    Text("\(model.volumeDB, specifier: "%.1f") dB").monospacedDigit().frame(width: 70, alignment: .trailing)
                }
                if model.isEnabled {
                    LabeledContent("Sample rate", value: "\(Int(model.engine.sampleRate)) Hz")
                }
            } footer: {
                Text("OpenSquig captures system audio with a Core Audio process tap, processes it in 64-bit floating point, and plays it on the chosen device. macOS asks for System Audio Recording permission the first time.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("A/B comparison") {
                Toggle("Bypass EQ", isOn: $model.isBypassed)
                Toggle("Loudness-match the bypassed signal", isOn: $model.levelMatchAB)
                Picker("Weighting", selection: $model.weighting) {
                    ForEach(LoudnessWeighting.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                LabeledContent("EQ loudness change", value: String(format: "%+.1f dB", model.eqLoudnessChangeDB))
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Settings window

struct SettingsView: View {
    var body: some View {
        Form {
            LabeledContent("Measurements", value: "AutoEq results (downloaded on demand)")
            LabeledContent("Data folder", value: Persistence.directory.path)
            Button("Clear Download Cache") {
                try? FileManager.default.removeItem(at: Persistence.cacheDirectory)
            }
        }
        .padding()
        .frame(width: 460)
    }
}
