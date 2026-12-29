import Charts
import LiftLogCore
import SwiftUI

enum Theme {
    static func dynamic(_ dark: UInt32, _ light: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
    static let background = dynamic(0x0B0D10, 0xF3F4F6)
    static let card = dynamic(0x161B22, 0xFFFFFF)
    static let raised = dynamic(0x232B35, 0xEBEDF1)
    static let accent = dynamic(0xFF6B1A, 0xE4540A)
    static let accentSoft = dynamic(0xFFC08A, 0xF7A878)
    static let onAccent = dynamic(0x160A02, 0xFFFFFF)
    static let good = dynamic(0x34C77B, 0x1C8F52)
    static let bad = dynamic(0xFF5A52, 0xD0312A)

    /// Nil, so changes happen at once, when the person has turned on Reduce Motion.
    @MainActor static func motion(_ animation: Animation = .default) -> Animation? {
        UIAccessibility.isReduceMotionEnabled ? nil : animation
    }

    static func recovery(_ r: Recovery) -> Color {
        switch r {
        case .recovering: dynamic(0xFF4D3D, 0xE5402F)
        case .mostly: dynamic(0xFF8C2A, 0xF07C16)
        case .nearly: dynamic(0xF5C542, 0xE0AC1E)
        case .ready: dynamic(0x34C77B, 0x2BAF69)
        }
    }

    static func paint(_ p: Paint) -> Color {
        switch p {
        case .body: dynamic(0xAEB7C2, 0x97A1AE)
        case .far: dynamic(0x6D7784, 0xC3CAD3)
        case .primary: accent
        case .secondary: accentSoft
        case .prop: dynamic(0x465262, 0xD3D9E0)
        case .load: dynamic(0xE9EDF2, 0x2E3742)
        case .cable: dynamic(0x7D8895, 0x9AA4B0)
        case .floor: dynamic(0x2B343F, 0xE1E5EA)
        case .edge: card
        }
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title { Text(title).font(.headline) }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct Stat: View {
    let value: String
    let label: String

    init(_ value: String, _ label: String) { self.value = value; self.label = label }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title2.weight(.bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(Theme.onAccent)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Theme.motion(.snappy(duration: 0.15)), value: configuration.isPressed)
    }
}

struct QuietButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14).frame(minHeight: 44)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension View {
    /// About four dates along the bottom, leaving out one too close to the right edge to fit.
    func dateLabels(_ dates: [Date]) -> some View {
        let first = dates.min() ?? Date(), length = max((dates.max() ?? first).timeIntervalSince(first), 1)
        let marks = length < 4 * 86400 ? [first] : (0...3).map { first.addingTimeInterval(length * Double($0) * 0.27) }
        return chartXAxis {
            AxisMarks(values: marks) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
            }
        }
    }
}

/// A scrolling page with the app's background and spacing.
struct Page<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) { content }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24)
        }
        .background(Theme.background)
    }
}

struct ChangeLabel: View {
    let comparison: Comparison
    /// What it is compared with, such as "last week".
    let than: String

    var body: some View {
        if let c = comparison.volumeChange {
            Label("\(abs(c))% \(c >= 0 ? "more" : "less") weight than \(than)\(comparison.partial ? " by this day" : "")",
                  systemImage: c >= 0 ? "arrow.up.right" : "arrow.down.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(c >= 0 ? Theme.good : Theme.bad)
        }
    }
}
