import Foundation
import OpenSquigCore

/// What gets restored on launch. Stored as JSON in Application Support.
struct SavedState: Codable {
    var presets: [EQPreset] = [EQPreset(name: "Default")]
    var selectedPresetID: UUID?
    var measurement: HeadphoneMeasurement?
    var target: Target = .flat
    var targetAdjustments = TargetAdjustments()
    var importedTargets: [Target] = []
    var graph = GraphSettings()
    var autoEQ = AutoEQSettings()
    var outputDeviceUID: String?
    var volumeDB: Double = 0
    var weighting: LoudnessWeighting = .k

    init() {}

    init(
        presets: [EQPreset], selectedPresetID: UUID?, measurement: HeadphoneMeasurement?, target: Target,
        targetAdjustments: TargetAdjustments, importedTargets: [Target], graph: GraphSettings,
        autoEQ: AutoEQSettings, outputDeviceUID: String?, volumeDB: Double, weighting: LoudnessWeighting
    ) {
        self.presets = presets
        self.selectedPresetID = selectedPresetID
        self.measurement = measurement
        self.target = target
        self.targetAdjustments = targetAdjustments
        self.importedTargets = importedTargets
        self.graph = graph
        self.autoEQ = autoEQ
        self.outputDeviceUID = outputDeviceUID
        self.volumeDB = volumeDB
        self.weighting = weighting
    }

    /// Field-by-field so a schema change in one setting never wipes the user's presets.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func field<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        let d = SavedState()
        presets = field(.presets, d.presets)
        selectedPresetID = field(.selectedPresetID, d.selectedPresetID)
        measurement = field(.measurement, d.measurement)
        target = field(.target, d.target)
        targetAdjustments = field(.targetAdjustments, d.targetAdjustments)
        importedTargets = field(.importedTargets, d.importedTargets)
        graph = field(.graph, d.graph)
        autoEQ = field(.autoEQ, d.autoEQ)
        outputDeviceUID = field(.outputDeviceUID, d.outputDeviceUID)
        volumeDB = field(.volumeDB, d.volumeDB)
        weighting = field(.weighting, d.weighting)
    }
}

struct GraphSettings: Codable, Equatable {
    var normalizeFrequency: Double = 630
    var normalizeOctaves: Double = 2
    var yRange: Double = 20
    /// 1/N octave; 0 = off.
    var smoothing: Double = 0
    var showLeftRight = false
    var showTarget = true
    var showEQ = true
    var showResult = true
}

enum Persistence {
    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("OpenSquig", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var stateURL: URL { directory.appendingPathComponent("state.json") }
    static var cacheDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("OpenSquig", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func load() -> SavedState {
        guard let data = try? Data(contentsOf: stateURL),
              let state = try? JSONDecoder().decode(SavedState.self, from: data)
        else { return SavedState() }
        return state
    }

    static func save(_ state: SavedState) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(state) else { return }
        try? data.write(to: stateURL, options: .atomic)
    }
}

/// Downloads from the AutoEq repository, with an on-disk cache.
enum RemoteData {
    static func text(from url: URL, cacheName: String, maxAge: TimeInterval = 7 * 24 * 3600) async throws -> String {
        let cached = Persistence.cacheDirectory.appendingPathComponent(cacheName)
        if let attrs = try? FileManager.default.attributesOfItem(atPath: cached.path),
           let modified = attrs[.modificationDate] as? Date,
           Date().timeIntervalSince(modified) < maxAge,
           let text = try? String(contentsOf: cached, encoding: .utf8) {
            return text
        }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: "HTTP \(http.statusCode) for \(url.lastPathComponent)"])
            }
            let text = String(decoding: data, as: UTF8.self)
            try? data.write(to: cached, options: .atomic)
            return text
        } catch {
            // Offline: fall back to a stale cache if we have one.
            if let text = try? String(contentsOf: cached, encoding: .utf8) { return text }
            throw error
        }
    }

    static func headphoneIndex() async throws -> [HeadphoneEntry] {
        let md = try await text(from: HeadphoneDatabase.indexURL, cacheName: "INDEX.md")
        return HeadphoneDatabase.parseIndex(md)
    }

    static func measurement(for entry: HeadphoneEntry) async throws -> HeadphoneMeasurement {
        guard let url = entry.csvURL() else { throw URLError(.badURL) }
        let safe = entry.path.replacingOccurrences(of: "/", with: "_")
        let csv = try await text(from: url, cacheName: "m_\(safe).csv", maxAge: 30 * 24 * 3600)
        return try HeadphoneDatabase.measurement(from: csv, entry: entry)
    }

    static func target(named name: String) async throws -> Target {
        let url = HeadphoneDatabase.targetURL(named: name)
        let csv = try await text(from: url, cacheName: "t_\(name).csv", maxAge: 30 * 24 * 3600)
        return Target(name: name, curve: try CurveFile.parse(csv, preferredColumn: "raw"))
    }
}
