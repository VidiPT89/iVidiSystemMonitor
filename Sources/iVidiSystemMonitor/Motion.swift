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
            // Scale only: a permanent shadow on every card made the whole window re-render on each animation frame.
            .scaleEffect(hovering && motion ? 1.012 : 1)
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

/// Reports whether the hosting window is actually on screen (not closed, minimised or fully covered).
/// SwiftUI keeps a closed `Window` scene's views alive, so heavy content is skipped while hidden.
struct WindowVisibilityReader: NSViewRepresentable {
    @Binding var visible: Bool

    func makeNSView(context: Context) -> NSView { Probe(onChange: { visible = $0 }) }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Probe: NSView {
        let onChange: (Bool) -> Void
        private var tokens: [NSObjectProtocol] = []
        init(onChange: @escaping (Bool) -> Void) { self.onChange = onChange; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            tokens.forEach(NotificationCenter.default.removeObserver)
            tokens = []
            guard let window else { report(false); return }
            let names: [Notification.Name] = [NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification, NSWindow.didBecomeKeyNotification]
            for name in names {
                let closing = name == NSWindow.willCloseNotification
                tokens.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self, weak window] _ in
                    MainActor.assumeIsolated {
                        guard let self, let window else { return }
                        self.report(!closing && window.isVisible && window.occlusionState.contains(.visible))
                    }
                })
            }
            report(window.isVisible && window.occlusionState.contains(.visible))
        }

        private var last: Bool?
        private func report(_ value: Bool) {
            guard value != last else { return }
            last = value
            DispatchQueue.main.async { self.onChange(value) }
        }
    }
}

/// Lightweight area + line chart. Swift Charts re-layouts every mark on each update, which
/// cost a lot of CPU for small always-visible graphs; a single path is far cheaper.
struct Sparkline: View {
    let values: [Double]
    let maximum: Double
    let color: Color
    var body: some View {
        ZStack {
            SparkShape(values: values, maximum: maximum, closed: true)
                .fill(LinearGradient(colors: [color.opacity(0.28), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
            SparkShape(values: values, maximum: maximum, closed: false)
                .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }
}

struct SparkShape: Shape {
    let values: [Double]
    let maximum: Double
    let closed: Bool
    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1, maximum > 0 else { return path }
        let step = rect.width / CGFloat(values.count - 1)
        func point(_ i: Int) -> CGPoint {
            CGPoint(x: rect.minX + CGFloat(i) * step, y: rect.maxY - rect.height * CGFloat(min(1, max(0, values[i] / maximum))))
        }
        path.move(to: point(0))
        for i in 1..<values.count { path.addLine(to: point(i)) }
        if closed {
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
        return path
    }
}
