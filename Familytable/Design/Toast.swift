import SwiftUI

extension View {
    /// Kurze Meldung unten, verschwindet nach drei Sekunden.
    func toast(_ message: Binding<String?>) -> some View { modifier(ToastModifier(message: message)) }
}

private struct ToastModifier: ViewModifier {
    @Binding var message: String?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let text = message {
                    Label(text, systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .glassSurface(Capsule())
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .onTapGesture { message = nil }
                        .task(id: text) {
                            try? await Task.sleep(nanoseconds: 3_000_000_000)
                            withAnimation { message = nil }
                        }
                        .accessibilityAddTraits(.isStaticText)
                }
            }
            .animation(.snappy, value: message)
            .sensoryFeedback(.success, trigger: message) { _, new in new != nil }
    }
}
