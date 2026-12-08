import OpenSquigCore
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var panel: Panel = .filters
    @State private var showingHeadphones = false
    @State private var showingGraphSettings = false

    enum Panel: String, CaseIterable, Identifiable {
        case filters = "Filters", autoEQ = "Auto-EQ", target = "Target", tone = "Tone Generator", output = "Output"
        var id: String { rawValue }
    }

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            PresetSidebar()
                .navigationSplitViewColumnWidth(min: 180, ideal: 210)
        } detail: {
            VSplitView {
                VStack(alignment: .leading, spacing: 8) {
                    header
                    GraphView(series: model.series, yRange: model.graph.yRange)
                        .padding(.horizontal, 4)
                }
                .padding()
                .frame(minHeight: 300)

                VStack(spacing: 0) {
                    Picker("Panel", selection: $panel) {
                        ForEach(Panel.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .padding([.horizontal, .top])
                    .padding(.bottom, 8)

                    Group {
                        switch panel {
                        case .filters: FilterPanel()
                        case .autoEQ: AutoEQPanel()
                        case .target: TargetPanel()
                        case .tone: TonePanel()
                        case .output: OutputPanel()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(minHeight: 240)
            }
        }
        .toolbar { toolbar }
        .sheet(isPresented: $showingHeadphones) { HeadphonePicker() }
        .alert("Something went wrong", isPresented: Binding(
            get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.measurement?.name ?? "No headphone selected")
                    .font(.title2.weight(.semibold))
                Text(model.measurement.map { "\($0.source) · target: \(model.target.name)" } ?? "Choose a headphone or import a measurement to see its response.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.isEnabled {
                Label(model.isBypassed ? "Bypassed (A/B)" : "EQ active", systemImage: model.isBypassed ? "pause.circle" : "waveform")
                    .foregroundStyle(model.isBypassed ? .orange : .green)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        @Bindable var model = model
        ToolbarItemGroup(placement: .navigation) {
            Button { showingHeadphones = true } label: {
                Label("Headphones", systemImage: "headphones")
            }
            .help("Choose a headphone measurement")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Toggle(isOn: $model.isBypassed) { Label("A/B", systemImage: "arrow.left.arrow.right") }
                .help("Bypass the EQ (loudness matched) to compare")
                .disabled(!model.isEnabled)
            Button { showingGraphSettings.toggle() } label: {
                Label("Graph", systemImage: "chart.xyaxis.line")
            }
            .popover(isPresented: $showingGraphSettings) { GraphSettingsView().padding().frame(width: 320) }
            Menu {
                ExportMenuItems(model: model)
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            Toggle(isOn: $model.isEnabled) { Label("System EQ", systemImage: "power") }
                .toggleStyle(.switch)
                .help("Apply this preset to all system audio")
        }
    }
}

struct GraphSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Picker("Y scale", selection: $model.graph.yRange) {
                ForEach(Array(stride(from: 5.0, through: 60, by: 5)), id: \.self) { Text("±\(Int($0)) dB").tag($0) }
            }
            Picker("Smoothing", selection: $model.graph.smoothing) {
                Text("Off").tag(0.0)
                Text("1/48 oct").tag(48.0)
                Text("1/24 oct").tag(24.0)
                Text("1/12 oct").tag(12.0)
                Text("1/6 oct").tag(6.0)
                Text("1/3 oct").tag(3.0)
            }
            LabeledContent("Normalize at") {
                TextField("Hz", value: $model.graph.normalizeFrequency, format: .number)
                    .frame(width: 70)
                Text("Hz")
            }
            Stepper("± \(model.graph.normalizeOctaves, specifier: "%.0f") octaves", value: $model.graph.normalizeOctaves, in: 0...5)
            Toggle("Show left and right separately", isOn: $model.graph.showLeftRight)
            Toggle("Show target", isOn: $model.graph.showTarget)
            Toggle("Show EQ curve", isOn: $model.graph.showEQ)
            Toggle("Show result with EQ", isOn: $model.graph.showResult)
        }
    }
}
