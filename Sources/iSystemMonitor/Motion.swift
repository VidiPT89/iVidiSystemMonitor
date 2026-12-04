import SwiftUI

private struct MotionKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// False when the user turned on "Reduce motion" in the app or in macOS.
    var motion: Bool {
        get { self[MotionKey.self] }
        set { self[MotionKey.self] = newValue }
    }
}

extension View {
    /// Fades and lifts a view in, staggered by its position on the page.
    func reveal(_ index: Int = 0) -> some View { modifier(Reveal(index: index)) }
    func hoverLift() -> some View { modifier(HoverLift()) }
    func motionAware(_ preferences: Preferences) -> some View { modifier(MotionAware(preferences: preferences)) }
}

private struct MotionAware: ViewModifier {
    @ObservedObject var preferences: Preferences
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    func body(content: Content) -> some View {
        content.environment(\.motion, !(preferences.reduceMotion || systemReduceMotion))
    }
}

private struct Reveal: ViewModifier {
    let index: Int
    @Environment(\.motion) private var motion
    @State private var shown = false
    func body(content: Content) -> some View {
        content
            .opacity(shown || !motion ? 1 : 0)
            .offset(y: shown || !motion ? 0 : 18)
            .scaleEffect(shown || !motion ? 1 : 0.98)
            .onAppear {
                guard motion else { return }
                withAnimation(.spring(response: 0.5, dampingFraction: 0.82).delay(Double(index) * 0.06)) { shown = true }
            }
    }
}

private struct HoverLift: ViewModifier {
    @Environment(\.motion) private var motion
    @State private var hovering = false
    func body(content: Content) -> some View {
        content
            .scaleEffect(hovering && motion ? 1.012 : 1)
            .shadow(color: .black.opacity(hovering && motion ? 0.16 : 0), radius: 18, y: 8)
            .animation(.spring(response: 0.35, dampingFraction: 0.75), value: hovering)
            .onHover { hovering = $0 }
    }
}

/// Gentle press feedback for plain buttons.
struct PressableStyle: ButtonStyle {
    @Environment(\.motion) private var motion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && motion ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}
