import AppKit
import OpenSquigCore
import SwiftUI
import UniformTypeIdentifiers

/// Open/save panels for import and export.
@MainActor
enum FileActions {
    nonisolated static let textTypes: [UTType] = [.plainText, .commaSeparatedText, .json, .data]

    private static func open(_ title: String, types: [UTType] = textTypes) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    private static func save(_ title: String, name: String, type: UTType) -> URL? {
        let panel = NSSavePanel()
        panel.title = title
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [type]
        return panel.runModal() == .OK ? panel.url : nil
    }

    private static func read(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    private static func report(_ model: AppModel, _ error: Error) {
        model.errorMessage = error.localizedDescription
    }

    // MARK: Import

    static func importPreset(_ model: AppModel) {
        guard let url = open("Import Preset") else { return }
        do {
            let data = try Data(contentsOf: url)
            var preset: EQPreset
            if url.pathExtension.lowercased() == "json" {
                preset = try JSONDecoder().decode(EQPreset.self, from: data)
                preset.id = UUID()
            } else {
                preset = try EqualizerAPO.parse(String(decoding: data, as: UTF8.self), name: url.deletingPathExtension().lastPathComponent)
            }
            model.addPreset(preset)
        } catch { report(model, error) }
    }

    static func importMeasurement(_ model: AppModel) {
        guard let url = open("Import Measurement") else { return }
        do {
            let curve = try CurveFile.parse(read(url), preferredColumn: "raw")
            model.measurement = HeadphoneMeasurement(name: url.deletingPathExtension().lastPathComponent, source: url.lastPathComponent, curve: curve)
        } catch { report(model, error) }
    }

    static func importStereoMeasurement(_ model: AppModel) {
        guard let leftURL = open("Choose the LEFT ear measurement"),
              let rightURL = open("Choose the RIGHT ear measurement") else { return }
        do {
            let l = try CurveFile.parse(read(leftURL), preferredColumn: "raw")
            let r = try CurveFile.parse(read(rightURL), preferredColumn: "raw")
            var name = leftURL.deletingPathExtension().lastPathComponent
            for suffix in [" L", " Left", "_L", "-L"] where name.hasSuffix(suffix) {
                name = String(name.dropLast(suffix.count))
            }
            model.measurement = HeadphoneMeasurement(name: name, source: "\(leftURL.lastPathComponent) + \(rightURL.lastPathComponent)", left: l, right: r)
            model.graph.showLeftRight = true
        } catch { report(model, error) }
    }

    static func importTarget(_ model: AppModel) {
        guard let url = open("Import Target") else { return }
        do {
            let target = Target(name: url.deletingPathExtension().lastPathComponent, curve: try CurveFile.parse(read(url), preferredColumn: "raw"))
            model.importedTargets.removeAll { $0.name == target.name }
            model.importedTargets.append(target)
            model.target = target
        } catch { report(model, error) }
    }

    // MARK: Export

    static func exportAPO(_ model: AppModel) {
        let p = model.preset
        guard let url = save("Export Parametric EQ", name: "\(p.name) ParametricEQ.txt", type: .plainText) else { return }
        do { try EqualizerAPO.export(p).write(to: url, atomically: true, encoding: .utf8) } catch { report(model, error) }
    }

    static func exportGraphicEQ(_ model: AppModel) {
        let p = model.preset
        guard let url = save("Export GraphicEQ", name: "\(p.name) GraphicEQ.txt", type: .plainText) else { return }
        do { try GraphicEQ.export(p).write(to: url, atomically: true, encoding: .utf8) } catch { report(model, error) }
    }

    static func exportJSON(_ model: AppModel) {
        let p = model.preset
        guard let url = save("Export Preset", name: "\(p.name).json", type: .json) else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(p).write(to: url, options: .atomic)
        } catch { report(model, error) }
    }

    static func exportWAV(_ model: AppModel, sampleRate: Int) {
        let p = model.preset
        guard let url = save("Export Convolution WAV", name: "\(p.name) \(sampleRate)Hz.wav", type: .wav) else { return }
        do { try WAVExport.wavData(p, sampleRate: sampleRate).write(to: url, options: .atomic) } catch { report(model, error) }
    }

    static func exportGraphImage(_ model: AppModel, width: CGFloat, height: CGFloat) {
        let title = model.measurement?.name ?? model.preset.name
        let label = height >= 2160 ? "4K" : "1080p"
        guard let url = save("Export Graph", name: "OpenSquig - \(title) (\(label)).png", type: .png) else { return }

        let view = GraphView(series: model.series, yRange: model.graph.yRange, title: title)
            .padding(height / 30)
            .frame(width: width, height: height)
            .background(Color.white)
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        guard let png = rep.representation(using: NSBitmapImageRep.FileType.png, properties: [:]) else { return }
        do { try png.write(to: url, options: Data.WritingOptions.atomic) } catch { report(model, error) }
    }
}
