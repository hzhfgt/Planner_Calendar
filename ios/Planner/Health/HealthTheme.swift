import SwiftUI

enum HealthTheme {
    static let bg = Color(red: 246 / 255, green: 246 / 255, blue: 244 / 255)
    static let panel = Color.white
    static let panelSubtle = Color(red: 247 / 255, green: 247 / 255, blue: 245 / 255)
    static let line = Color(red: 20 / 255, green: 24 / 255, blue: 22 / 255).opacity(0.08)
    static let lineStrong = Color(red: 20 / 255, green: 24 / 255, blue: 22 / 255).opacity(0.14)

    static let ink = Color(red: 24 / 255, green: 28 / 255, blue: 26 / 255)
    static let ink2 = Color(red: 92 / 255, green: 101 / 255, blue: 97 / 255)
    static let ink3 = Color(red: 140 / 255, green: 149 / 255, blue: 145 / 255)

    static let accent = Color(red: 34 / 255, green: 84 / 255, blue: 68 / 255)
    static let accentSoft = Color(red: 34 / 255, green: 84 / 255, blue: 68 / 255).opacity(0.09)
    static let olive = Color(red: 43 / 255, green: 117 / 255, blue: 87 / 255)
    static let gold = Color(red: 169 / 255, green: 106 / 255, blue: 40 / 255)
    static let goldSoft = Color(red: 169 / 255, green: 106 / 255, blue: 40 / 255).opacity(0.10)
    static let danger = Color(red: 196 / 255, green: 67 / 255, blue: 54 / 255)
    static let dangerSoft = Color(red: 196 / 255, green: 67 / 255, blue: 54 / 255).opacity(0.09)
}

struct HealthCardModifier: ViewModifier {
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(HealthTheme.panel)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(HealthTheme.line, lineWidth: 1)
            )
    }
}

extension View {
    func healthCard(padding: CGFloat = 16) -> some View {
        modifier(HealthCardModifier(padding: padding))
    }
}
