import Foundation

/// Reads frequency-response text files: AutoEq CSV, squig.link / CrinGraph
/// `.txt`, REW exports and plain "frequency dB" columns.
public enum CurveFile {
    public struct ParseError: Error, CustomStringConvertible {
        public var description: String
    }

    /// Parse a curve. When a header row exists, `preferredColumn` (e.g. "raw")
    /// selects the value column; otherwise the second numeric column is used.
    public static func parse(_ text: String, preferredColumn: String? = nil) throws -> Curve {
        try parseColumns(text, preferredColumns: preferredColumn.map { [$0] } ?? []).first!
    }

    /// Parse several named columns from a CSV with a header row. Missing names are skipped.
    public static func parseNamedColumns(_ text: String, columns: [String]) throws -> [String: Curve] {
        let table = try table(from: text)
        var out: [String: Curve] = [:]
        for name in columns {
            if let idx = table.header?.firstIndex(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                out[name] = curve(table.rows, column: idx)
            }
        }
        return out
    }

    static func parseColumns(_ text: String, preferredColumns: [String]) throws -> [Curve] {
        let table = try table(from: text)
        var column = 1
        if let header = table.header {
            for name in preferredColumns {
                if let idx = header.firstIndex(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                    column = idx
                    break
                }
            }
        }
        let c = curve(table.rows, column: column)
        guard c.frequencies.count >= 2 else {
            throw ParseError(description: "Expected at least two rows of frequency and level")
        }
        return [c]
    }

    struct Table {
        var header: [String]?
        var rows: [[Double]]
    }

    static func table(from text: String) throws -> Table {
        var header: [String]?
        var rows: [[Double]] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("*") || line.hasPrefix("#") || line.hasPrefix("//") { continue }
            let fields = split(line)
            let numbers = fields.map { Double($0) }
            if numbers.count >= 2, let f = numbers[0], f > 0 {
                rows.append(numbers.map { $0 ?? .nan })
            } else if rows.isEmpty, header == nil {
                header = fields.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"' ")) }
            }
        }
        guard !rows.isEmpty else { throw ParseError(description: "No numeric rows found") }
        return Table(header: header, rows: rows)
    }

    static func split(_ line: String) -> [String] {
        let separators: Set<Character> = line.contains(",") ? [","] : (line.contains(";") ? [";"] : [" ", "\t"])
        return line.split(whereSeparator: { separators.contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    static func curve(_ rows: [[Double]], column: Int) -> Curve {
        let usable = rows.filter { $0.count > column && $0[column].isFinite }
        return Curve(frequencies: usable.map { $0[0] }, values: usable.map { $0[column] })
    }

    /// Write "frequency,raw" CSV.
    public static func export(_ curve: Curve, column: String = "raw") -> String {
        var out = "frequency,\(column)\n"
        for (f, v) in zip(curve.frequencies, curve.values) {
            out += String(format: "%.2f,%.2f\n", f, v)
        }
        return out
    }
}
