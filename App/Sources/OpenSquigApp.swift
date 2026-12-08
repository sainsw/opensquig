import SwiftUI

@main
struct OpenSquigApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(model)
                .frame(minWidth: 980, minHeight: 680)
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Preset") { model.addPreset() }
                    .keyboardShortcut("n")
                Button("Duplicate Preset") { model.duplicateSelected() }
                    .keyboardShortcut("d")
            }
            CommandGroup(after: .importExport) {
                FileCommands(model: model)
            }
            CommandMenu("EQ") {
                Toggle("System EQ On", isOn: $model.isEnabled)
                    .keyboardShortcut("e")
                Toggle("A/B: Bypass EQ", isOn: $model.isBypassed)
                    .keyboardShortcut("b")
                Divider()
                Button("Add Filter") { model.addFilter() }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                Button("Auto Preamp") { model.autoPreamp() }
            }
        }

        Settings {
            SettingsView()
                .environment(model)
        }
    }
}

struct FileCommands: View {
    let model: AppModel

    var body: some View {
        Button("Import Preset…") { FileActions.importPreset(model) }
            .keyboardShortcut("i")
        Button("Import Measurement…") { FileActions.importMeasurement(model) }
        Button("Import Left/Right Measurements…") { FileActions.importStereoMeasurement(model) }
        Button("Import Target…") { FileActions.importTarget(model) }
        Divider()
        Menu("Export Preset") { ExportMenuItems(model: model) }
    }
}

struct ExportMenuItems: View {
    let model: AppModel

    var body: some View {
        Button("Equalizer APO / Parametric (.txt)…") { FileActions.exportAPO(model) }
        Button("GraphicEQ / Wavelet (.txt)…") { FileActions.exportGraphicEQ(model) }
        Button("OpenSquig preset (.json)…") { FileActions.exportJSON(model) }
        Divider()
        ForEach([44100, 48000, 96000], id: \.self) { rate in
            Button("Convolution WAV, \(rate / 1000) kHz…") { FileActions.exportWAV(model, sampleRate: rate) }
        }
        Divider()
        Button("Graph Image, 1080p…") { FileActions.exportGraphImage(model, width: 1920, height: 1080) }
        Button("Graph Image, 4K…") { FileActions.exportGraphImage(model, width: 3840, height: 2160) }
    }
}
