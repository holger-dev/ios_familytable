import SwiftUI

// Liquid Glass (iOS 26). Auf älteren Systemen bleibt das bisherige Aussehen.
// Standardelemente (Tab-Leiste, Navigationsleisten, Blätter, Menüs) bekommen Glas automatisch,
// sobald mit dem iOS-26-SDK gebaut wird. Diese Helfer sind für eigene Elemente.

extension View {
    /// Glasfläche in einer Form, optional eingefärbt und auf Berührung reagierend.
    @ViewBuilder
    func glassSurface<S: Shape>(_ shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.tint(tint).interactive(interactive), in: shape)
        } else {
            self.background(tint.map { AnyShapeStyle($0.opacity(0.18)) } ?? AnyShapeStyle(.thinMaterial), in: shape)
        }
    }

    /// Knopf im Glas-Stil (iOS 26) bzw. umrandet.
    @ViewBuilder
    func glassButton() -> some View {
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.bordered)
        }
    }

    /// Hervorgehobener Knopf im Glas-Stil (iOS 26) bzw. gefüllt.
    @ViewBuilder
    func glassProminentButton() -> some View {
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self.buttonStyle(.borderedProminent)
        }
    }

    /// Tab-Leiste beim Scrollen nach unten verkleinern (iOS 26).
    @ViewBuilder
    func minimizingTabBar() -> some View {
        if #available(iOS 26.0, *) {
            self.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }
}

/// Fasst mehrere Glaselemente zusammen, damit sie ineinanderfließen (iOS 26).
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 8
    @ViewBuilder var content: Content

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}
