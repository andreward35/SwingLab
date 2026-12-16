import SwiftUI
import SwiftData
import Charts

enum TrendMetric: String, CaseIterable, Identifiable {
    case tempo, pause, spine, posture, hips, head, handPath, steepening, sway, shift
    var id: String { rawValue }

    var title: String {
        switch self {
        case .tempo: return "Tempo ratio"
        case .pause: return "Pause at the top (share of the swing)"
        case .handPath: return "Hand path coming down"
        case .spine: return "Spine angle at address"
        case .posture: return "Posture change at impact"
        case .hips: return "Hips toward ball"
        case .head: return "Head movement to impact"
        case .steepening: return "Club steepening (experimental)"
        case .sway: return "Sway in backswing (face-on)"
        case .shift: return "Hip shift at impact (face-on)"
        }
    }

    var short: String {
        switch self {
        case .tempo: return "Tempo"
        case .pause: return "Pause"
        case .handPath: return "Hands"
        case .spine: return "Spine"
        case .posture: return "Posture"
        case .hips: return "Hips"
        case .head: return "Head"
        case .steepening: return "Club"
        case .sway: return "Sway"
        case .shift: return "Shift"
        }
    }

    var unit: String {
        switch self {
        case .tempo: return ":1"
        case .spine, .posture, .steepening: return "°"
        case .hips, .head, .sway, .shift, .pause, .handPath: return "%"
        }
    }

    /// Whether there is a professional range to draw. Club steepening has none yet.
    var judged: Bool { self != .steepening }

    /// The band the feedback treats as "good".
    var target: ClosedRange<Double> {
        switch self {
        case .tempo: return Reference.tempo.range(openLow: 0, openHigh: 10)
        case .pause: return Reference.topPauseShare.range(openLow: 0, openHigh: 30)
        case .handPath: return Reference.handPathOutside.range(openLow: -24, openHigh: 40)
        case .spine: return Reference.spineAtAddress.range(openLow: 0, openHigh: 60)
        case .posture: return Reference.postureChange.range(openLow: -11, openHigh: 8)
        case .hips: return Reference.hipsTowardBall.range(openLow: -12, openHigh: 12)
        case .head: return Reference.headTravel.range(openLow: 0, openHigh: 38)
        case .steepening: return Reference.clubSteepening.range(openLow: -15, openHigh: 8)
        case .sway: return Reference.sway.range(openLow: -10, openHigh: 18)
        case .shift: return Reference.hipShiftAtImpact.range(openLow: 0, openHigh: 30)
        }
    }

    func value(_ m: SwingMetrics) -> Double? {
        switch self {
        case .tempo: return m.tempoRatio
        case .pause: return m.topPauseShare
        case .handPath: return m.handPathShiftPct
        case .spine: return m.spineAngleAddress
        case .posture: return m.postureChange
        case .hips: return m.hipDriftPct
        case .head: return m.headMoveImpactPct
        case .steepening: return m.shaftSteepeningDeg
        case .sway: return m.swayPct
        case .shift: return m.hipShiftImpactPct
        }
    }
}

struct TrendsView: View {
    @Query(sort: \Swing.date) private var swings: [Swing]
    @State private var metric: TrendMetric = .tempo
    @State private var club = "All clubs"
    // Launch argument used by the automated screenshot run: -showTrainer YES.
    @State private var showTrainer = UserDefaults.standard.bool(forKey: "showTrainer")

    private struct Point: Identifiable {
        let id: Int
        let value: Double
    }

    var body: some View {
        let filtered = swings.filter { club == "All clubs" || $0.club == club }
        let decoded = filtered.compactMap { $0.metrics }
        let values = decoded.compactMap { metric.value($0) }
        let points = values.enumerated().map { Point(id: $0.offset + 1, value: $0.element) }
        let clubsUsed = ["All clubs"] + Swing.clubs.filter { c in swings.contains { $0.club == c } }

        NavigationStack {
            List {
                Section {
                    Picker("Club", selection: $club) {
                        ForEach(clubsUsed, id: \.self) { Text($0) }
                    }
                    Picker("Metric", selection: $metric) {
                        ForEach(TrendMetric.allCases) { Text($0.title).tag($0) }
                    }
                }

                if let latest = SessionSummary.latest(in: swings), latest.summary.measuredCount >= 2 {
                    SessionSummaryContent(summary: latest.summary,
                                          title: "Last session, \(latest.date.formatted(date: .abbreviated, time: .omitted))")
                }

                Section(metric.title) {
                    if points.count < 2 {
                        Text("Import a few more swings to see a trend.")
                            .foregroundStyle(.secondary)
                    } else {
                        Chart {
                            if metric.judged {
                                RuleMark(y: .value("Low", metric.target.lowerBound))
                                    .foregroundStyle(Theme.good.opacity(0.7))
                                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                                RuleMark(y: .value("High", metric.target.upperBound))
                                    .foregroundStyle(Theme.good.opacity(0.7))
                                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            }
                            ForEach(points) { p in
                                LineMark(x: .value("Swing", p.id), y: .value(metric.short, p.value))
                                PointMark(x: .value("Swing", p.id), y: .value(metric.short, p.value))
                            }
                        }
                        .chartXAxisLabel("Swing number, oldest to newest")
                        .frame(height: 220)
                        .padding(.vertical, 6)
                        Text("Dashed lines mark the range the feedback treats as good.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section {
                    let recent = Array(decoded.suffix(10))
                    if recent.count < 3 {
                        Text("Needs at least three swings.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(TrendMetric.allCases) { m in
                            let vals = recent.compactMap { m.value($0) }
                            if vals.count >= 3 {
                                let mean = vals.reduce(0, +) / Double(vals.count)
                                let variance = vals.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(vals.count - 1)
                                HStack {
                                    Text(m.short)
                                    Spacer()
                                    Text(String(format: "%.1f%@  ± %.1f", mean, m.unit, variance.squareRoot()))
                                        .font(.body.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Consistency, last 10 swings")
                } footer: {
                    Text("Average ± spread. A smaller ± means you're repeating that part of the swing more closely.")
                }
            }
            .themedList()
            .navigationTitle("Trends")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showTrainer = true } label: {
                        Label("Tempo trainer", systemImage: "metronome")
                    }
                }
            }
            .sheet(isPresented: $showTrainer) {
                TempoTrainerSheet()
            }
        }
    }
}
