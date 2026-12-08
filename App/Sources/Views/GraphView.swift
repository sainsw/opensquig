import Charts
import SwiftUI

/// Log-frequency response graph, 20 Hz – 20 kHz.
struct GraphView: View {
    let series: [GraphSeries]
    let yRange: Double
    var title: String? = nil

    static let ticks: [Double] = [20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000]
    static let bands: [(String, ClosedRange<Double>)] = [
        ("Bass", 20...200), ("Midrange", 200...2000), ("Treble", 2000...20000),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title).font(.title2.weight(.semibold))
            }
            Chart {
                ForEach(Self.bands, id: \.0) { band in
                    RectangleMark(
                        xStart: .value("Hz", band.1.lowerBound), xEnd: .value("Hz", band.1.upperBound),
                        yStart: .value("dB", -yRange), yEnd: .value("dB", -yRange * 0.92))
                    .foregroundStyle(.gray.opacity(band.0 == "Midrange" ? 0.12 : 0.06))
                    .annotation(position: .overlay) {
                        Text(band.0).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                // Ear-gain region.
                RectangleMark(
                    xStart: .value("Hz", 2000), xEnd: .value("Hz", 4000),
                    yStart: .value("dB", -yRange), yEnd: .value("dB", yRange))
                .foregroundStyle(.orange.opacity(0.04))

                RuleMark(y: .value("dB", 0))
                    .foregroundStyle(.gray.opacity(0.4))
                    .lineStyle(StrokeStyle(lineWidth: 1))

                ForEach(series) { s in
                    ForEach(s.points, id: \.frequency) { p in
                        LineMark(x: .value("Hz", p.frequency), y: .value("dB", p.db), series: .value("Series", s.id))
                            .foregroundStyle(s.color)
                            .lineStyle(style(for: s.kind))
                            .interpolationMethod(.linear)
                    }
                }
            }
            .chartXScale(domain: 20...20000, type: .log)
            .chartYScale(domain: -yRange...yRange)
            .chartXAxis {
                AxisMarks(values: Self.ticks) { value in
                    AxisGridLine()
                    AxisTick()
                    AxisValueLabel {
                        if let hz = value.as(Double.self) {
                            Text(hz >= 1000 ? "\(Int(hz / 1000))k" : "\(Int(hz))")
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .stride(by: yRange > 30 ? 10 : 5)) { value in
                    AxisGridLine()
                    AxisValueLabel { if let db = value.as(Double.self) { Text("\(Int(db)) dB") } }
                }
            }
            .chartPlotStyle { $0.clipped() }
            .chartLegend(.hidden)

            legend
        }
    }

    private func style(for kind: GraphSeries.Kind) -> StrokeStyle {
        switch kind {
        case .target: return StrokeStyle(lineWidth: 2, dash: [6, 4])
        case .eq: return StrokeStyle(lineWidth: 1.5, dash: [2, 3])
        case .measurement: return StrokeStyle(lineWidth: 1.5)
        case .result: return StrokeStyle(lineWidth: 2.5)
        }
    }

    private var legend: some View {
        HStack(spacing: 14) {
            ForEach(series) { s in
                HStack(spacing: 5) {
                    Capsule().fill(s.color).frame(width: 16, height: 3)
                    Text(s.id).font(.caption).lineLimit(1)
                }
            }
        }
    }
}
