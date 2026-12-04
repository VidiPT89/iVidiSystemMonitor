import SwiftUI

let violetAccent = Color(red: 0.60, green: 0.48, blue: 0.93)
let pinkAccent = Color(red: 0.93, green: 0.42, blue: 0.78)

/// Animated memory ring: shows memory in use, spins while cleaning, bursts on success.
struct CleanerOrb: View {
    @ObservedObject var cleaner = MemoryCleaner.shared
    var fraction: Double
    var size: CGFloat = 120
    @Environment(\.motion) private var motion
    @State private var spin = false
    @State private var breathe = false
    @State private var burst = false
    @State private var shake: CGFloat = 0

    var body: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [violetAccent.opacity(breathe ? 0.28 : 0.14), .clear], center: .center, startRadius: 0, endRadius: size * 0.62))
                .scaleEffect(breathe ? 1.08 : 0.94)
            Circle().stroke(violetAccent.opacity(0.13), lineWidth: size * 0.075)
            Circle().trim(from: 0, to: max(0.02, fraction))
                .stroke(AngularGradient(colors: [violetAccent, pinkAccent, violetAccent], center: .center), style: StrokeStyle(lineWidth: size * 0.075, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(motion ? .spring(response: 0.9, dampingFraction: 0.8) : nil, value: fraction)
            if cleaner.running {
                Circle().trim(from: 0, to: 0.28)
                    .stroke(AngularGradient(colors: [.clear, .white.opacity(0.9)], center: .center), style: StrokeStyle(lineWidth: size * 0.075, lineCap: .round))
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .transition(.opacity)
            }
            ForEach(0..<14, id: \.self) { i in
                Circle().fill(i.isMultiple(of: 2) ? violetAccent : pinkAccent)
                    .frame(width: size * 0.05, height: size * 0.05)
                    .offset(y: burst ? -size * 0.72 : -size * 0.4)
                    .rotationEffect(.degrees(Double(i) / 14 * 360))
                    .opacity(burst ? 0 : (isSuccess ? 1 : 0))
            }
            center.offset(x: shake)
        }
        .frame(width: size, height: size)
        .onAppear { startIdleMotion() }
        .onChange(of: cleaner.phase) { _, phase in react(to: phase) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(Int(fraction * 100))%"))
    }

    private var isSuccess: Bool { if case .success = cleaner.phase { return true } else { return false } }

    @ViewBuilder private var center: some View {
        switch cleaner.phase {
        case .cleaning:
            Image(systemName: "sparkles").font(.system(size: size * 0.28, weight: .semibold)).foregroundStyle(violetAccent)
                .symbolEffect(.variableColor.iterative, isActive: motion)
                .transition(.scale.combined(with: .opacity))
        case .success:
            Image(systemName: "checkmark").font(.system(size: size * 0.3, weight: .bold)).foregroundStyle(violetAccent)
                .transition(.scale(scale: 0.3).combined(with: .opacity))
        case .failed, .cancelled:
            Image(systemName: cleaner.phase == .failed ? "exclamationmark.triangle.fill" : "xmark").font(.system(size: size * 0.26, weight: .bold)).foregroundStyle(.orange)
                .transition(.scale.combined(with: .opacity))
        case .idle:
            Text("\(Int((fraction * 100).rounded()))%").font(.system(size: size * 0.22, weight: .bold, design: .rounded)).monospacedDigit()
                .contentTransition(.numericText()).animation(motion ? .easeInOut : nil, value: Int(fraction * 100))
                .transition(.scale.combined(with: .opacity))
        }
    }

    private func startIdleMotion() {
        guard motion else { return }
        withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) { breathe = true }
    }

    private func react(to phase: MemoryCleaner.Phase) {
        guard motion else { return }
        switch phase {
        case .cleaning:
            spin = false
            withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { spin = true }
        case .success:
            burst = false
            withAnimation(.easeOut(duration: 0.9)) { burst = true }
        case .failed, .cancelled:
            withAnimation(.spring(response: 0.12, dampingFraction: 0.2)) { shake = 8 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { withAnimation(.spring(response: 0.3, dampingFraction: 0.3)) { shake = 0 } }
        case .idle: break
        }
    }
}

/// One-tap cleaning with an inline confirmation step, used everywhere the action appears.
struct CleanButton: View {
    @ObservedObject var cleaner = MemoryCleaner.shared
    @EnvironmentObject var p: Preferences
    @Environment(\.motion) private var motion
    var fullWidth = false
    @State private var confirming = false

    var body: some View {
        HStack(spacing: 8) {
            if confirming {
                Button { confirming = false; cleaner.clean() } label: {
                    Label(p.t("Confirmar", "Confirm"), systemImage: "checkmark").frame(maxWidth: fullWidth ? .infinity : nil)
                }.buttonStyle(.borderedProminent).tint(violetAccent)
                Button { confirming = false } label: { Image(systemName: "xmark") }.buttonStyle(.bordered).help(p.t("Cancelar", "Cancel"))
            } else {
                Button(action: start) {
                    Label(title, systemImage: symbol).frame(maxWidth: fullWidth ? .infinity : nil)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.borderedProminent).tint(violetAccent).disabled(cleaner.running)
            }
        }
        .controlSize(fullWidth ? .large : .regular)
        .animation(motion ? .spring(response: 0.35, dampingFraction: 0.8) : nil, value: confirming)
        .animation(motion ? .spring(response: 0.35, dampingFraction: 0.8) : nil, value: cleaner.phase)
        .task(id: confirming) {
            guard confirming else { return }
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            confirming = false
        }
    }

    private func start() { if p.confirmBeforeCleaning { confirming = true } else { cleaner.clean() } }

    private var title: String {
        switch cleaner.phase {
        case .cleaning: return p.t("A limpar…", "Cleaning…")
        case .success(let freed): return freed > 0 ? "+" + Display.bytes(freed) : p.t("Cache limpa", "Cache cleared")
        default: return p.t("Limpar memória", "Clean memory")
        }
    }
    private var symbol: String {
        switch cleaner.phase {
        case .cleaning: return "hourglass"
        case .success: return "checkmark.circle.fill"
        default: return "sparkles"
        }
    }
}

/// Short status line under the button, shared by every entry point.
struct CleanStatus: View {
    @ObservedObject var cleaner = MemoryCleaner.shared
    @EnvironmentObject var p: Preferences
    var body: some View {
        Group {
            switch cleaner.phase {
            case .idle where !cleaner.passwordless:
                VStack(alignment: .leading, spacing: 4) {
                    Button { cleaner.cleanAndRemember() } label: {
                        Label(p.t("Limpar e deixar de pedir a password", "Clean and stop asking for the password"), systemImage: "key.fill")
                    }.buttonStyle(.link).disabled(cleaner.configuring)
                    if cleaner.setupFailed {
                        Text(p.t("Não foi possível guardar a autorização. Tenta novamente.", "Could not save the authorization. Please try again.")).foregroundStyle(.orange)
                    }
                }
            case .idle:
                Label(p.t("Sem password · atalho ", "No password · shortcut ") + GlobalHotKey.label, systemImage: "checkmark.shield.fill").foregroundStyle(.secondary)
            case .cleaning:
                Text(cleaner.passwordless ? p.t("A limpar a cache…", "Clearing the cache…") : p.t("À espera da autorização do macOS…", "Waiting for macOS authorization…")).foregroundStyle(.secondary)
            case .success(let freed):
                Text(freed > 0 ? p.t("Libertados \(Display.bytes(freed)) de cache.", "Freed \(Display.bytes(freed)) of cache.") : p.t("Cache limpa. O macOS já tinha pouca cache para libertar.", "Cache cleared. macOS had little cache to release.")).foregroundStyle(violetAccent)
            case .cancelled:
                Text(p.t("Limpeza cancelada.", "Cleanup cancelled.")).foregroundStyle(.secondary)
            case .failed:
                Text(p.t("Não foi possível limpar a cache. Confirma a autorização de administrador.", "Could not clear the cache. Check administrator authorization.")).foregroundStyle(.orange)
            }
        }
        .font(.caption)
        .id(cleaner.phase)
        .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
    }
}
