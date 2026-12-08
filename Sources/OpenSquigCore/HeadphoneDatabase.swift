import Foundation

/// An entry in the AutoEq results index (github.com/jaakkopasanen/AutoEq).
///
/// OpenSquig ships no measurement data. Measurements belong to the people who
/// made them; the app downloads them on demand from the public AutoEq repo.
public struct HeadphoneEntry: Codable, Hashable, Identifiable, Sendable {
    public var id: String { path }
    public var name: String
    /// Who measured it, e.g. "oratory1990".
    public var source: String
    /// Measurement rig, e.g. "GRAS 43AG-7". May be empty.
    public var rig: String
    /// Percent-encoded path relative to `results/`, e.g. "oratory1990/over-ear/Sennheiser%20HD%20650".
    public var path: String

    public init(name: String, source: String, rig: String, path: String) {
        self.name = name
        self.source = source
        self.rig = rig
        self.path = path
    }

    public var subtitle: String { rig.isEmpty ? source : "\(source) · \(rig)" }

    /// URL of the results CSV containing `raw` and `target` columns.
    public func csvURL(base: URL = HeadphoneDatabase.resultsBase) -> URL? {
        guard let last = path.split(separator: "/").last else { return nil }
        return URL(string: base.absoluteString + path + "/" + last + ".csv")
    }

    public func matches(_ query: String) -> Bool {
        let terms = query.lowercased().split(separator: " ")
        let haystack = "\(name) \(source) \(rig)".lowercased()
        return terms.allSatisfy { haystack.contains($0) }
    }
}

public enum HeadphoneDatabase {
    public static let resultsBase = URL(string: "https://raw.githubusercontent.com/jaakkopasanen/AutoEq/master/results/")!
    public static let indexURL = resultsBase.appendingPathComponent("INDEX.md")
    public static let targetsBase = URL(string: "https://raw.githubusercontent.com/jaakkopasanen/AutoEq/master/targets/")!

    /// Commonly used targets from the AutoEq repo's `targets/` folder.
    public static let curatedTargets = [
        "Harman over-ear 2018",
        "Harman over-ear 2018 without bass",
        "Harman in-ear 2019",
        "Harman in-ear 2019 without bass",
        "AutoEq in-ear",
        "Diffuse field 5128",
        "Diffuse field 5128 -1dB per octave",
        "Diffuse field GRAS KEMAR",
        "Diffuse field ISO 11904-1",
    ]

    public static func targetURL(named name: String) -> URL {
        targetsBase.appendingPathComponent(name + ".csv")
    }

    /// Parse lines like
    /// `- [1MORE Aero (ANC Off)](./HypetheSonics/GRAS%20RA0045%20in-ear/1MORE%20Aero%20(ANC%20Off)) by HypetheSonics on GRAS RA0045`.
    public static func parseIndex(_ markdown: String) -> [HeadphoneEntry] {
        var out: [HeadphoneEntry] = []
        for line in markdown.split(whereSeparator: \.isNewline) {
            guard line.hasPrefix("- ["), let mid = line.range(of: "](./") else { continue }
            let name = String(line[line.index(line.startIndex, offsetBy: 3)..<mid.lowerBound])
            let rest = line[mid.upperBound...]
            guard let by = rest.range(of: ") by ", options: .backwards) else { continue }
            let path = String(rest[..<by.lowerBound])
            let tail = rest[by.upperBound...]
            let source: String, rig: String
            if let on = tail.range(of: " on ") {
                source = String(tail[..<on.lowerBound])
                rig = String(tail[on.upperBound...])
            } else {
                source = String(tail)
                rig = ""
            }
            out.append(HeadphoneEntry(name: name, source: source, rig: rig, path: path))
        }
        return out
    }

    /// Turn an AutoEq results CSV into a measurement (raw response + rig target).
    public static func measurement(from csv: String, entry: HeadphoneEntry) throws -> HeadphoneMeasurement {
        let cols = try CurveFile.parseNamedColumns(csv, columns: ["raw", "target"])
        guard let raw = cols["raw"] else {
            throw CurveFile.ParseError(description: "CSV has no 'raw' column")
        }
        return HeadphoneMeasurement(name: entry.name, source: entry.subtitle, curve: raw, suggestedTarget: cols["target"])
    }
}
