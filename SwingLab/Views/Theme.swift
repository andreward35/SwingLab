import SwiftUI
import UIKit

/// The app's look, taken from the "Night" app icon: near-black ground, off-white type, a lime
/// accent and a cyan for the spine line. Every colour has a light-theme partner, so the theme
/// switch keeps working. Screens take their colours and building blocks from here.
enum Theme {
    private static func adaptive(dark: UInt32, light: UInt32) -> Color {
        Color(uiColor: UIColor(dynamicProvider: { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }))
    }

    /// The page behind everything.
    static let background = adaptive(dark: 0x0B0D0F, light: 0xF3F4F1)
    /// Cards and list rows.
    static let surface = adaptive(dark: 0x15181B, light: 0xFFFFFF)
    /// Chips and wells that sit on a card.
    static let raised = adaptive(dark: 0x20252A, light: 0xECEEEA)
    /// Thin outlines and dividers.
    static let line = adaptive(dark: 0x2A3036, light: 0xDCDFDA)

    static let text = adaptive(dark: 0xF2F4F5, light: 0x0B0D0F)
    static let secondaryText = adaptive(dark: 0x9BA4AC, light: 0x59626A)

    /// Lime on dark, deep green on light: buttons, switches, the thing to tap.
    static let accent = adaptive(dark: 0xC6F432, light: 0x176639)
    /// Type that sits on the accent colour.
    static let onAccent = adaptive(dark: 0x0B0D0F, light: 0xFFFFFF)
    /// Tips and drills.
    static let info = adaptive(dark: 0x39C8F0, light: 0x0E7FA8)

    static let good = adaptive(dark: 0xC6F432, light: 0x1F8A4C)
    static let watch = adaptive(dark: 0xFFB547, light: 0xB26A00)
    static let fault = adaptive(dark: 0xFF6259, light: 0xC62828)

    static let corner: CGFloat = 18
}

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
        case .good: return Theme.good
        case .watch: return Theme.watch
        case .fault: return Theme.fault
        }
    }
}

extension View {
    /// A rounded panel on the page.
    func card(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
    }

    /// Gives a system list or form the app's page colour instead of the stock grey.
    func themedList() -> some View {
        self.scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
    }

    /// Small capital label above a group of things.
    func eyebrow() -> some View {
        self.font(.caption.weight(.semibold))
            .tracking(1.2)
            .textCase(.uppercase)
            .foregroundStyle(Theme.secondaryText)
    }
}

/// The one big button on a screen.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// A quieter button that sits beside or under the big one.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// A pill that is either on (filled with the accent) or off.
struct ChipToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            configuration.label
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(configuration.isOn ? Theme.onAccent : Theme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(configuration.isOn ? Theme.accent : Theme.raised, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// A small pill button, for jumps and one-tap actions.
struct ChipButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Theme.raised, in: Capsule())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// A plain pill, for small actions and menus.
struct Chip: View {
    let text: String
    var symbol: String? = nil

    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Theme.raised, in: Capsule())
    }
}

/// One setting shown as "name ... current choice", opening a menu when tapped.
struct MenuRow<Content: View>: View {
    let title: String
    let value: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        Menu {
            content()
        } label: {
            HStack(spacing: 8) {
                Text(title).foregroundStyle(Theme.secondaryText)
                Spacer(minLength: 12)
                Text(value)
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.trailing)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
            .font(.subheadline)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
    }
}

/// The verdict on a swing: one big line for what the golfer is working on, a short line for each
/// other area, and the full feedback on request.
struct ScorecardCard: View {
    let metrics: SwingMetrics
    let focus: FocusArea
    var standing: String? = nil
    /// For a golfer working on a miss: how the verdict ties to it.
    var note: String? = nil
    @Binding var expanded: Bool

    var body: some View {
        let card = metrics.scorecard(focus: focus)
        VStack(alignment: .leading, spacing: 14) {
            if let top = card.headline {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: top.severity.symbol)
                        .font(.system(size: 34))
                        .foregroundStyle(top.severity.color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(top.name).eyebrow()
                        Text(top.headline)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Theme.text)
                        if let standing {
                            Text(standing).font(.footnote.weight(.semibold)).foregroundStyle(Theme.secondaryText)
                        }
                    }
                    Spacer(minLength: 8)
                    Text(top.value)
                        .font(.system(size: 30, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Theme.text)
                }
                if let note {
                    Text(note).font(.footnote).foregroundStyle(Theme.text)
                }
                if expanded {
                    Text(top.note).font(.footnote).foregroundStyle(Theme.secondaryText)
                }
            } else if metrics.tempoRatio == nil {
                Label("No full swing found", systemImage: "questionmark.circle")
                    .font(.headline)
                    .foregroundStyle(Theme.text)
            }

            if !card.rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(card.rows) { row in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 10) {
                                Circle().fill(row.severity.color).frame(width: 9, height: 9)
                                Text(row.name).foregroundStyle(Theme.text)
                                Spacer(minLength: 8)
                                Text(row.value)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(row.severity == .good ? Theme.text : row.severity.color)
                            }
                            .font(.subheadline.monospacedDigit())
                            if row.severity != .good {
                                Text(row.headline).font(.caption.weight(.semibold))
                                    .foregroundStyle(row.severity.color)
                                    .padding(.leading, 19)
                            }
                            if expanded {
                                Text(row.note).font(.caption).foregroundStyle(Theme.secondaryText)
                                    .padding(.leading, 19)
                            }
                        }
                        .padding(.vertical, 9)
                        if row.id != card.rows.last?.id {
                            Rectangle().fill(Theme.line).frame(height: 1)
                        }
                    }
                }
            }

            Button {
                withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text(expanded ? "Show less" : "Full feedback and drills")
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.top, 2)
            }
            .buttonStyle(.plain)
        }
        .card()
    }
}
