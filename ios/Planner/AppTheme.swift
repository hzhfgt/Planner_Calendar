import SwiftUI

enum AppTheme {
    static let inset: CGFloat = 20
    static let bg = Color(red: 246 / 255, green: 246 / 255, blue: 244 / 255)
    static let panel = Color.white
    static let panelSubtle = Color(red: 247 / 255, green: 247 / 255, blue: 245 / 255)
    static let line = Color(red: 20 / 255, green: 24 / 255, blue: 22 / 255).opacity(0.08)
    static let lineStrong = Color(red: 20 / 255, green: 24 / 255, blue: 22 / 255).opacity(0.14)

    static let ink = Color(red: 24 / 255, green: 28 / 255, blue: 26 / 255)
    static let ink2 = Color(red: 92 / 255, green: 101 / 255, blue: 97 / 255)
    static let ink3 = Color(red: 140 / 255, green: 149 / 255, blue: 145 / 255)
    static let muted = Color(red: 101 / 255, green: 114 / 255, blue: 108 / 255)

    static let forest = Color(red: 20 / 255, green: 53 / 255, blue: 43 / 255)
    static let accent = Color(red: 34 / 255, green: 84 / 255, blue: 68 / 255)
    static let accentSoft = accent.opacity(0.09)
    static let moss = Color(red: 51 / 255, green: 115 / 255, blue: 93 / 255)
    static let amber = Color(red: 213 / 255, green: 141 / 255, blue: 51 / 255)
    static let olive = Color(red: 43 / 255, green: 117 / 255, blue: 87 / 255)
    static let gold = Color(red: 169 / 255, green: 106 / 255, blue: 40 / 255)
    static let goldSoft = gold.opacity(0.10)
    static let danger = Color(red: 196 / 255, green: 67 / 255, blue: 54 / 255)
    static let dangerSoft = danger.opacity(0.09)
}

struct SectionHeading: View {
    let title: String
    var detail: String? = nil
    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 18

    var body: some View {
        HStack(spacing: 9) {
            Text(title)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(AppTheme.ink)
            if let detail {
                Text(detail)
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.ink2)
            }
        }
    }
}

struct SectionRule: View {
    var body: some View {
        AppTheme.line.frame(height: 1).accessibilityHidden(true)
    }
}

extension View {
    func appCard(padding: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return self
            .padding(padding)
            .background(AppTheme.panel, in: shape)
            .overlay(shape.strokeBorder(AppTheme.line))
    }
}
