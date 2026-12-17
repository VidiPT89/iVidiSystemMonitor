import SwiftUI

let violetAccent = Color(red: 0.60, green: 0.48, blue: 0.93)
let pinkAccent = Color(red: 0.93, green: 0.42, blue: 0.78)

/// Animated memory ring: shows memory in use, spins while cleaning, bursts on success.
struct CleanerOrb: View {
    @ObservedObject var cleaner = MemoryCleaner.shared
    @EnvironmentObject var p: Preferences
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
                .animation(motion && cleaner.phase != .idle ? .spring(response: 0.9, dampingFraction: 0.8) : nil, value: fraction)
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
        .onChange(of: cleaner.phase) { _, phase in react(to: phase) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(p.t("Memória ", "Memory ") + Display.percent(fraction))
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
                .transition(.scale.combined(with: .opacity))
        }
    }

    private func react(to phase: MemoryCleaner.Phase) {
        guard motion else { return }
        switch phase {
        case .cleaning:
            // Endless animations run only while cleaning, so an idle monitor costs almost no CPU.
            spin = false
            withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { spin = true }
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { breathe = true }
        case .success:
            withAnimation(.easeOut(duration: 0.4)) { breathe = false }
            burst = false
            withAnimation(.easeOut(duration: 0.9)) { burst = true }
        case .failed, .cancelled:
            withAnimation(.easeOut(duration: 0.4)) { breathe = false }
            withAnimation(.spring(response: 0.12, dampingFraction: 0.2)) { shake = 8 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { withAnimation(.spring(response: 0.3, dampingFraction: 0.3)) { shake = 0 } }
        case .idle: break
        }
    }
}

/// One-tap cleaning with an inline confirmation step, used everywhere the action appears.
struct CleanButton: View {
    @ObservedObject var cleaner = MemoryCleaner.shared
    @ObservedObject var deep = DeepCleaner.shared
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
                Button { confirming = false } label: { Image(systemName: "xmark") }.buttonStyle(.bordered).help(p.t("Cancelar", "Cancel")).accessibilityLabel(p.t("Cancelar", "Cancel"))
            } else {
                Button(action: start) {
                    Label(title, systemImage: symbol).frame(maxWidth: fullWidth ? .infinity : nil)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.borderedProminent).tint(violetAccent).disabled(cleaner.running || deep.running)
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
        default: return p.t("Limpeza rápida", "Quick clean")
        }
    }
    private var symbol: String {
        switch cleaner.phase {
        case .cleaning: return "hourglass"
        case .success: return "checkmark.circle.fill"
        default: return "bolt.fill"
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
                    Label(p.t("Na próxima limpeza o macOS pede a password uma última vez.", "On the next clean macOS asks for the password one last time."), systemImage: "key.fill").foregroundStyle(.secondary)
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
                Text(AppEnvironment.sandboxed ? p.t("Não foi possível limpar a cache. Tenta novamente.", "Could not clear the cache. Please try again.") : p.t("Não foi possível limpar a cache. Confirma a autorização de administrador.", "Could not clear the cache. Check administrator authorization.")).foregroundStyle(.orange)
            }
        }
        .font(.caption)
        .id(cleaner.phase)
        .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
    }
}

/// Starts the thorough cleanup. `onStart` lets the dashboard overview jump to the Memory section first.
struct DeepCleanButton: View {
    @ObservedObject var cleaner = MemoryCleaner.shared
    @ObservedObject var deep = DeepCleaner.shared
    @EnvironmentObject var p: Preferences
    var fullWidth = false
    var onStart: (() -> Void)? = nil
    var body: some View {
        Button {
            onStart?()
            deep.start()
        } label: {
            Label(deep.running ? p.t("A analisar…", "Analysing…") : p.t("Limpeza profunda", "Deep clean"), systemImage: "wand.and.stars")
                .frame(maxWidth: fullWidth ? .infinity : nil)
        }
        .buttonStyle(.bordered).tint(violetAccent)
        .controlSize(fullWidth ? .large : .regular)
        .disabled(cleaner.running || deep.running)
    }
}

/// Live checklist of the deep cleanup, then the apps holding the most memory.
struct DeepCleanView: View {
    /// Narrower layout for the menu bar panels.
    var compact = false
    @ObservedObject var deep = DeepCleaner.shared
    @EnvironmentObject var p: Preferences
    @Environment(\.motion) private var motion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(p.t("Limpeza profunda", "Deep clean"), systemImage: "wand.and.stars").font(.headline).foregroundStyle(violetAccent)
                Spacer()
                if !deep.running { Button { deep.dismiss() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(PressableStyle()).help(p.t("Fechar", "Close")).accessibilityLabel(p.t("Fechar", "Close")) }
            }
            ForEach(DeepCleaner.Step.allCases) { step in
                HStack(spacing: 12) {
                    stateIcon(deep.states[step] ?? .pending).frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(step)).font(.system(size: 13, weight: .medium))
                        Text(detail(step)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .opacity(deep.states[step] == .pending ? 0.45 : 1)
                .animation(motion ? .spring(response: 0.4, dampingFraction: 0.8) : nil, value: deep.states[step])
            }
            if !deep.running && !deep.apps.isEmpty {
                Divider()
                Text(p.t("Apps que mais ocupam memória", "Apps using the most memory")).font(.subheadline.weight(.semibold))
                Text(AppEnvironment.sandboxed
                     ? p.t("Fechar apps é a única forma de libertar a RAM que elas usam. Carrega em Mostrar e fecha com ⌘Q as que não precisas.", "Quitting apps is the only way to free the RAM they use. Press Show and quit the ones you don't need with ⌘Q.")
                     : p.t("Fechar apps é a única forma de libertar a RAM que elas usam. Escolhe as que não precisas; cada app pode pedir para guardares o trabalho.", "Quitting apps is the only way to free the RAM they use. Pick the ones you don't need; each app may ask you to save your work.")).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                let largest = deep.apps.first?.bytes ?? 1
                ForEach(Array(deep.apps.enumerated()), id: \.element.id) { index, app in
                    if AppEnvironment.sandboxed {
                        // The App Sandbox does not allow quitting other apps, so the user quits them.
                        HStack(spacing: 10) {
                            if let icon = NSRunningApplication(processIdentifier: app.id)?.icon { Image(nsImage: icon).resizable().frame(width: 20, height: 20) }
                            Text(app.name).lineLimit(1)
                            Spacer()
                            Text(Display.bytes(app.bytes)).monospacedDigit().foregroundStyle(.secondary)
                            Button(p.t("Mostrar", "Show")) { deep.show(app) }.controlSize(.small)
                        }
                        .reveal(index)
                    } else {
                    Toggle(isOn: Binding(get: { deep.selection.contains(app.id) }, set: { on in if on { deep.selection.insert(app.id) } else { deep.selection.remove(app.id) } })) {
                        HStack(spacing: 10) {
                            if let icon = NSRunningApplication(processIdentifier: app.id)?.icon { Image(nsImage: icon).resizable().frame(width: 20, height: 20) }
                            Text(app.name + (app.isFrontmost ? p.t(" (em uso)", " (in use)") : "")).lineLimit(1)
                            Spacer()
                            if !compact { Capsule().fill(violetAccent.opacity(0.7)).frame(width: max(4, 70 * app.bytes / largest), height: 5) }
                            Text(Display.bytes(app.bytes)).monospacedDigit().foregroundStyle(.secondary).frame(width: compact ? 64 : 74, alignment: .trailing)
                        }
                    }
                    .toggleStyle(.checkbox)
                    .reveal(index)
                    }
                }
                if AppEnvironment.sandboxed {
                    Button(p.t("Atualizar lista", "Refresh list")) { deep.refreshApps() }.buttonStyle(.link).font(.caption)
                } else {
                HStack {
                    let total = deep.apps.filter { deep.selection.contains($0.id) }.reduce(0) { $0 + $1.bytes }
                    Button { deep.quitSelected() } label: {
                        Label(deep.quitting ? p.t("A fechar…", "Quitting…") : p.t("Fechar selecionadas", "Quit selected") + (total > 0 ? " · " + Display.bytes(total) : ""), systemImage: "xmark.app")
                    }
                    .buttonStyle(.borderedProminent).tint(violetAccent)
                    .disabled(deep.selection.isEmpty || deep.quitting)
                    Spacer()
                }
                }
            }
            if let freed = deep.appsFreed {
                Label(p.t("Memória livre recuperada ao fechar apps: ", "Free memory recovered by quitting apps: ") + Display.bytes(freed), systemImage: "checkmark.seal.fill").font(.caption).foregroundStyle(violetAccent)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(motion ? .spring(response: 0.45, dampingFraction: 0.85) : nil, value: deep.running)
        .animation(motion ? .spring(response: 0.45, dampingFraction: 0.85) : nil, value: deep.apps)
    }

    @ViewBuilder private func stateIcon(_ state: DeepCleaner.State) -> some View {
        switch state {
        case .pending: Image(systemName: "circle").foregroundStyle(.tertiary)
        case .running: ProgressView().controlSize(.small)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(violetAccent).transition(.scale.combined(with: .opacity))
        case .failed: Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange).transition(.scale.combined(with: .opacity))
        }
    }

    private func title(_ step: DeepCleaner.Step) -> String {
        switch step {
        case .flush: return p.t("Gravar dados pendentes no disco", "Write pending data to disk")
        case .purge: return p.t("Libertar a cache de ficheiros", "Release the file cache")
        case .analyse: return p.t("Analisar a memória das apps", "Analyse app memory")
        }
    }

    private func detail(_ step: DeepCleaner.Step) -> String {
        switch step {
        case .flush: return p.t("Permite ao macOS libertar mais cache", "Lets macOS release more cache")
        case .purge:
            if deep.states[.purge] == .failed { return p.t("Não autorizado ou falhou", "Not authorized or failed") }
            return deep.states[.purge] == .done ? p.t("Memória livre +", "Free memory +") + Display.bytes(deep.cacheFreed) : p.t("Cache de disco guardada na RAM", "Disk cache kept in RAM")
        case .analyse:
            return deep.states[.analyse] == .done ? p.t("\(deep.apps.count) apps com mais memória", "\(deep.apps.count) apps using the most memory") : p.t("Inclui processos auxiliares de cada app", "Includes each app's helper processes")
        }
    }
}
