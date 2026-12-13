import SwiftUI
import SwiftData

extension Severity {
    var symbol: String {
        switch self {
        case .good: return "checkmark.circle.fill"
        case .watch: return "exclamationmark.triangle.fill"
        case .fault: return "xmark.octagon.fill"
        }
    }

    var color: Color {
        switch self {
        case .good: return .green
        case .watch: return .orange
        case .fault: return .red
        }
    }
}

extension PersonalBaseline.Standing {
    var symbol: String {
        switch self {
        case .better: return "arrow.down.right.circle.fill"
        case .usual: return "equal.circle.fill"
        case .worse: return "arrow.up.right.circle.fill"
        }
    }

    var label: String {
        switch self {
        case .better: return "Better than your usual"
        case .usual: return "About your usual"
        case .worse: return "Worse than your usual"
        }
    }
}

/// The body of a session summary: one takeaway, then each area across the whole session.
struct SessionSummaryContent: View {
    let summary: SessionSummary
    var title: String? = nil

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text(summary.headline).font(.title3.bold())
                Text(summary.detail).font(.subheadline).foregroundStyle(.secondary)
                if let comparison = summary.comparison {
                    Text(comparison).font(.subheadline.bold())
                }
            }
            .padding(.vertical, 4)
            if let drill = summary.drill {
                Label(drill, systemImage: "figure.golf")
                    .font(.subheadline)
            }
        } header: {
            Text(countLine)
        }

        if !summary.lines.isEmpty, summary.measuredCount >= 2 {
            Section {
                ForEach(summary.lines) { line in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Image(systemName: line.typical.severity.symbol)
                                .foregroundStyle(line.typical.severity.color)
                            Text(line.area.shortName)
                            Spacer()
                            Text(line.typical.value).font(.body.bold().monospacedDigit())
                        }
                        Text(caption(line)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Across the session")
            } footer: {
                Text("Each number is your middle swing of the session, so one odd swing doesn't move it. \"Usual\" compares you with your own recent swings, not with a tour player.")
            }
        }
    }

    private var countLine: String {
        var parts = ["\(summary.swingCount) swing\(summary.swingCount == 1 ? "" : "s")"]
        if summary.measuredCount < summary.swingCount { parts.append("\(summary.measuredCount) measured") }
        if summary.practiceCount > 0 { parts.append("\(summary.practiceCount) practice") }
        return ([title].compactMap { $0 } + parts).joined(separator: " · ")
    }

    private func caption(_ line: SessionSummary.Line) -> String {
        var parts: [String] = []
        parts.append(line.flagged == 0 ? "In range every swing" : "Off in \(line.flagged) of \(line.measured)")
        if let spread = line.spread {
            parts.append(String(format: line.area == .tempo ? "varied ± %.1f" : "varied ± %.0f", spread))
        }
        if let standing = line.standing { parts.append(standing.label.lowercased()) }
        return parts.joined(separator: " · ")
    }
}

/// Shown once, when a range session ends. Nothing here interrupts the session itself.
struct SessionSummarySheet: View {
    let summary: SessionSummary
    var onDone: () -> Void

    var body: some View {
        NavigationStack {
            List {
                SessionSummaryContent(summary: summary)
            }
            .navigationTitle("Session summary")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: onDone)
                }
            }
        }
    }
}

extension SessionSummary {
    /// The most recent session in the library, compared with the swings before it.
    /// `swings` must be oldest first.
    static func latest(in swings: [Swing]) -> (summary: SessionSummary, date: Date)? {
        guard let range = SessionMath.sessions(dates: swings.map { $0.date }).last, let first = swings[range].first else { return nil }
        let session = swings[range].map { $0.metrics ?? SwingMetrics() }
        let earlier = swings[..<range.lowerBound].reversed().prefix(PersonalBaseline.window).compactMap { $0.metrics }
        return (make(swings: session, baseline: PersonalBaseline.make(from: Array(earlier))), first.date)
    }
}
