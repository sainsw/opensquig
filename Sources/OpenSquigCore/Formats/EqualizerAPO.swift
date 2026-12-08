import Foundation

/// Equalizer APO / AutoEq "ParametricEQ.txt" format.
///
///     Preamp: -6.1 dB
///     Filter 1: ON PK Fc 105 Hz Gain 6.4 dB Q 0.70
///
/// Per-ear filters are written in `Channel: L` / `Channel: R` sections.
public enum EqualizerAPO {
    public struct ParseError: Error, CustomStringConvertible {
        public var description: String
    }

    public static func export(_ preset: EQPreset) -> String {
        var lines = [String(format: "Preamp: %.1f dB", preset.effectivePreampDB)]
        var n = 0
        func write(_ filters: [EQFilter]) {
            for f in filters {
                n += 1
                var line = "Filter \(n): \(f.enabled ? "ON" : "OFF") \(f.type.rawValue) Fc \(formatFrequency(f.frequency)) Hz"
                if f.type.usesGain { line += String(format: " Gain %.1f dB", f.gainDB) }
                line += String(format: " Q %.2f", f.q)
                lines.append(line)
            }
        }
        let tilt = preset.tilt.realisation().filters
        if preset.hasPerChannelFilters {
            for (label, sel) in [("all", ChannelSelection.both), ("L", .left), ("R", .right)] {
                let group = preset.filters.filter { $0.channel == sel } + (sel == .both ? tilt : [])
                guard !group.isEmpty else { continue }
                lines.append("Channel: \(label)")
                write(group)
            }
            lines.append("Channel: all")
        } else {
            write(preset.filters + tilt)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func parse(_ text: String, name: String = "Imported") throws -> EQPreset {
        var preset = EQPreset(name: name)
        var channel = ChannelSelection.both
        var sawSomething = false

        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let lower = line.lowercased()

            if lower.hasPrefix("preamp:") {
                if let v = numbers(in: line).first { preset.preampDB = v; sawSomething = true }
            } else if lower.hasPrefix("channel:") {
                let value = line.dropFirst("channel:".count).trimmingCharacters(in: .whitespaces).uppercased()
                switch value {
                case "L", "1": channel = .left
                case "R", "2": channel = .right
                default: channel = .both
                }
            } else if lower.hasPrefix("filter") {
                if let f = parseFilter(line, channel: channel) {
                    preset.filters.append(f)
                    sawSomething = true
                }
            }
        }
        guard sawSomething else { throw ParseError(description: "No Preamp or Filter lines found") }
        return preset
    }

    static func parseFilter(_ line: String, channel: ChannelSelection) -> EQFilter? {
        guard let colon = line.firstIndex(of: ":") else { return nil }
        let tokens = line[line.index(after: colon)...].split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard !tokens.isEmpty else { return nil }

        let enabled = tokens.first?.uppercased() != "OFF"
        let typeToken = tokens.first { t in
            ["PK", "PEQ", "LSC", "LS", "HSC", "HS", "LPQ", "LP", "HPQ", "HP"].contains(t.uppercased())
        }?.uppercased()
        let type: FilterType
        switch typeToken {
        case "PK", "PEQ": type = .peak
        case "LSC", "LS": type = .lowShelf
        case "HSC", "HS": type = .highShelf
        case "LPQ", "LP": type = .lowPass
        case "HPQ", "HP": type = .highPass
        default: return nil
        }

        func value(after key: String) -> Double? {
            guard let i = tokens.firstIndex(where: { $0.caseInsensitiveCompare(key) == .orderedSame }),
                  i + 1 < tokens.count else { return nil }
            return Double(tokens[i + 1])
        }
        guard let fc = value(after: "Fc") else { return nil }
        let gain = value(after: "Gain") ?? 0
        let q = value(after: "Q") ?? (type == .peak ? 1.0 : 0.707)
        return EQFilter(enabled: enabled, type: type, frequency: fc, gainDB: gain, q: q, channel: channel)
    }

    static func numbers(in s: String) -> [Double] {
        s.split(whereSeparator: { !"0123456789.-+eE".contains($0) }).compactMap { Double($0) }
    }

    static func formatFrequency(_ f: Double) -> String {
        f >= 100 ? String(Int(f.rounded())) : String(format: "%.1f", f)
    }
}

/// AutoEq / Wavelet "GraphicEQ" format: `GraphicEQ: 20 -0.2; 21 -0.2; ...`.
public enum GraphicEQ {
    /// The 127-band grid Wavelet and AutoEq use.
    public static let frequencies: [Double] = {
        var out: [Double] = []
        var f = 20.0
        while f <= 20000 {
            let rounded = f < 1000 ? f.rounded() : (f / 10).rounded() * 10
            if out.last != rounded { out.append(rounded) }
            f *= 1.0563
        }
        if out.last != 20000 { out.append(20000) }
        return out
    }()

    public static func export(_ preset: EQPreset, channel: Channel = .left) -> String {
        let values = preset.response(for: channel, at: frequencies)
        let pairs = zip(frequencies, values).map { f, v in "\(Int(f)) \(String(format: "%.1f", v))" }
        return "GraphicEQ: " + pairs.joined(separator: "; ") + "\n"
    }
}
