import AppKit
import BloqusCore
import SwiftUI

struct MenuBarView: View {
    @Environment(BlockController.self) private var controller
    @Environment(\.openWindow) private var openWindow
    @State private var unlockingRuleID: UUID?
    @State private var isQuitting = false
    /// Hauteur réelle de la zone centrale, mesurée (voir `MiddleHeightKey`).
    @State private var middleHeight: CGFloat = 0

    private var state: BlockState { controller.state }

    /// Hauteur max de la zone centrale : au-delà, elle défile (plusieurs règles actives + bannières).
    private var maxMiddleHeight: CGFloat {
        max(240, (NSScreen.main?.visibleFrame.height ?? 800) - 260)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            // Zone centrale à sa hauteur réelle ; elle ne défile qu'au-delà de la hauteur de l'écran.
            // (ViewThatFits dans le panneau de la barre de menus choisissait la version défilante
            // et lui donnait une hauteur nulle : les règles en cours disparaissaient.)
            ScrollView {
                middle
                    .background(GeometryReader { proxy in
                        Color.clear.preference(key: MiddleHeightKey.self, value: proxy.size.height)
                    })
            }
            .frame(height: min(middleHeight, maxMiddleHeight))
            .scrollDisabled(middleHeight <= maxMiddleHeight)
            .onPreferenceChange(MiddleHeightKey.self) { middleHeight = $0 }

            if let upcoming = nextUpcoming {
                Label("Prochain : \(upcoming.name), \(Format.dayTime(upcoming.date, now: state.date))",
                      systemImage: "clock")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Divider()

            if isQuitting {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Quitter Bloqus lève tous les blocages.")
                        .font(.body.weight(.semibold))
                    UnlockView(purpose: .quit, onCancel: { isQuitting = false }, onConfirm: { _ in
                        controller.quitAfterChallenge()
                    })
                }
                .padding(12)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
            } else {
                HStack {
                    Button("Réglages…") {
                        openWindow(id: "settings")
                        NSApp.activate(ignoringOtherApps: true)
                    }
                    Spacer()
                    Button("Quitter") {
                        if state.isBlocking {
                            unlockingRuleID = nil
                            isQuitting = true
                        } else {
                            controller.quitAfterChallenge()
                        }
                    }
                    .help(state.isBlocking
                          ? "Pendant un blocage, quitter demande la même épreuve que débloquer"
                          : "Quitter Bloqus")
                }
            }
        }
        .padding(16)
        .frame(width: 340)
        // Fermer le menu annule le déblocage / la sortie en cours : le compte à rebours repart
        // de zéro à la prochaine ouverture (SwiftUI peut garder la vue en vie menu fermé).
        .onDisappear(perform: resetChallenges)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            resetChallenges()
        }
        .onChange(of: state.isBlocking) { _, blocking in
            if !blocking { isQuitting = false }
        }
    }

    private func resetChallenges() {
        unlockingRuleID = nil
        isQuitting = false
    }

    /// Bannières + règles en cours.
    @ViewBuilder private var middle: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let error = controller.loadError ?? controller.saveError {
                Banner(text: error, systemImage: "exclamationmark.triangle.fill", tint: .red)
            }
            ForEach(browserProblems, id: \.id) { problem in
                if problem.notAuthorized {
                    Banner(text: String(localized: "Bloqus n'a pas l'autorisation de contrôler \(problem.name) : les sites n'y sont pas bloqués."),
                           systemImage: "exclamationmark.triangle.fill", tint: .orange,
                           action: (String(localized: "Ouvrir les réglages"), SystemSettings.openAutomationPrivacy))
                } else {
                    Banner(text: "\(problem.name) : \(problem.message)", systemImage: "exclamationmark.triangle", tint: .orange)
                }
            }

            if state.activeRules.isEmpty {
                Text(controller.config.rules.isEmpty
                     ? String(localized: "Aucune règle. Créez-en une dans les réglages.")
                     : String(localized: "Aucun créneau en cours."))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 8) {
                    ForEach(state.activeRules, id: \.rule.id) { active in
                        ActiveRuleCard(
                            active: active,
                            now: state.date,
                            isUnlocking: unlockingRuleID == active.rule.id,
                            onUnlockTapped: {
                                isQuitting = false
                                unlockingRuleID = active.rule.id
                            },
                            onCancel: { unlockingRuleID = nil },
                            onUnlock: { minutes in
                                controller.pause(active, minutes: minutes)
                                unlockingRuleID = nil
                            },
                            onResume: { controller.resume(active.rule.id) }
                        )
                    }
                }
            }
        }
    }

    /// Navigateurs sans autorisation ou en erreur.
    private var browserProblems: [(id: String, name: String, notAuthorized: Bool, message: String)] {
        controller.browserStatuses.sorted { $0.key < $1.key }.compactMap { id, status in
            switch status {
            case .notAuthorized: (id, SupportedBrowser.named(id), true, "")
            case .error(let message): (id, SupportedBrowser.named(id), false, message)
            case .idle, .watching: nil
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: state.isBlocking ? "hourglass.tophalf.filled" : "hourglass")
                .font(.title2)
                .foregroundStyle(state.isBlocking ? Color.bloqus : .secondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text("Bloqus").font(.headline)
                Text(state.isBlocking ? String(localized: "Blocage actif") : String(localized: "Rien n'est bloqué"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let today = todaySummary {
                    Text(today)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
    }

    /// "Aujourd'hui : 2 h 10 protégées · 4 tentatives"
    private var todaySummary: String? {
        let today = controller.stats.day(state.date)
        guard today.protectedSeconds >= 60 || today.attempts > 0 else { return nil }
        let protected = Format.duration(today.protectedSeconds)
        switch today.attempts {
        case 0: return String(localized: "Aujourd'hui : \(protected) protégées")
        case 1: return String(localized: "Aujourd'hui : \(protected) protégées · 1 tentative")
        default: return String(localized: "Aujourd'hui : \(protected) protégées · \(today.attempts) tentatives")
        }
    }

    /// Prochaine règle (non en cours) qui va démarrer.
    private var nextUpcoming: (name: String, date: Date)? {
        let activeIDs = Set(state.activeRules.map(\.rule.id))
        return controller.config.rules
            .filter { !activeIDs.contains($0.id) }
            .compactMap { rule in controller.engine.nextStart(of: rule, after: state.date).map { (rule.name, $0) } }
            .min { $0.1 < $1.1 }
    }
}

private struct MiddleHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct ActiveRuleCard: View {
    @Environment(BlockController.self) private var controller
    let active: ActiveRule
    let now: Date
    let isUnlocking: Bool
    let onUnlockTapped: () -> Void
    let onCancel: () -> Void
    let onUnlock: (Int?) -> Void
    let onResume: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(active.rule.name).font(.body.weight(.semibold))
                Spacer()
                Text("jusqu'à \(Format.dayTime(active.window.end, now: now))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Text(summary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            if let paused = active.pausedUntil {
                HStack {
                    Label("En pause encore \(Format.remaining(until: paused, now: now))", systemImage: "pause.circle")
                        .font(.callout)
                        .foregroundStyle(.orange)
                        .monospacedDigit()
                    Spacer()
                    Button("Reprendre", action: onResume)
                }
            } else if isUnlocking {
                UnlockView(onCancel: onCancel, onConfirm: onUnlock)
            } else {
                HStack {
                    Text("Reste \(Format.remaining(until: active.window.end, now: now))")
                        .font(.callout)
                        .monospacedDigit()
                    Spacer()
                    Button("Débloquer…", action: onUnlockTapped)
                }
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }

    private var summary: String {
        var parts: [String] = []
        let groups = controller.config.groups(of: active.rule)
        if !groups.isEmpty {
            parts.append(groups.map(\.name).joined(separator: ", "))
        }
        if !active.rule.apps.isEmpty {
            parts.append(active.rule.apps.map { AppInfo.info(for: $0).name }.joined(separator: ", "))
        }
        if !active.rule.domains.isEmpty {
            parts.append(active.rule.domains.joined(separator: ", "))
        }
        return parts.isEmpty ? String(localized: "Rien à bloquer dans cette règle") : parts.joined(separator: " · ")
    }
}

/// Déblocage : phrase à recopier (collage refusé), compte à rebours, ou les deux selon les réglages.
struct UnlockView: View {
    enum Purpose { case unlock, quit }

    @Environment(BlockController.self) private var controller
    var purpose: Purpose = .unlock
    let onCancel: () -> Void
    /// Appelé avec la durée de pause choisie (nil = fin du créneau ; ignorée pour « quitter »).
    let onConfirm: (Int?) -> Void

    @State private var typed = ""
    @State private var minutes: Int? = 15
    @State private var pasteRefused = false
    /// Attente fixée à l'ouverture (et non recalculée en cours de route).
    @State private var requiredWait = 0
    @State private var startedAt = Date()
    @FocusState private var focused: Bool

    private var settings: UnlockSettings { controller.config.unlock }
    private var confirmTitle: String { purpose == .quit ? String(localized: "Quitter Bloqus") : String(localized: "Débloquer") }
    private var phrase: String { controller.config.unlockPhrase }
    private var phraseOK: Bool {
        !settings.method.requiresPhrase || UnlockChallenge.isSatisfied(typed: typed, phrase: phrase)
    }

    private func remaining(at now: Date) -> Int {
        max(0, requiredWait - Int(now.timeIntervalSince(startedAt)))
    }

    var body: some View {
        // Rafraîchi chaque seconde pour le compte à rebours.
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = remaining(at: context.date)
            let canUnlock = phraseOK && remaining == 0

            VStack(alignment: .leading, spacing: 8) {
                if settings.method.requiresPhrase {
                    phraseInput(canUnlock: canUnlock)
                }
                if settings.method.requiresWait {
                    WaitProgress(remaining: remaining, total: requiredWait,
                                 unlocksToday: controller.stats.day(context.date).unlocks,
                                 progressive: settings.progressive)
                }

                if purpose == .unlock {
                    Picker("Durée du déblocage", selection: $minutes) {
                        Text("5 min").tag(Int?.some(5))
                        Text("15 min").tag(Int?.some(15))
                        Text("30 min").tag(Int?.some(30))
                        Text("Fin du créneau").tag(Int?.none)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .accessibilityLabel("Durée du déblocage")
                }

                HStack {
                    Button("Annuler", action: onCancel)
                    Spacer()
                    Button(remaining > 0 ? String(localized: "\(confirmTitle) (\(remaining) s)") : confirmTitle) { onConfirm(minutes) }
                        .keyboardShortcut(.defaultAction)
                        .monospacedDigit()
                        .disabled(!canUnlock)
                }
            }
        }
        .onAppear {
            requiredWait = settings.waitDuration(unlocksToday: controller.stats.day(Date()).unlocks)
            startedAt = Date()
            guard settings.method.requiresPhrase else { return }
            // Bloqus n'a pas d'icône dans le Dock : il faut l'activer pour que le panneau reçoive le clavier.
            NSApp.activate(ignoringOtherApps: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true }
        }
    }

    @ViewBuilder
    private func phraseInput(canUnlock: Bool) -> some View {
        Text(purpose == .quit ? String(localized: "Recopiez la phrase pour quitter :")
                              : String(localized: "Recopiez la phrase pour débloquer :"))
            .font(.caption)
            .foregroundStyle(.secondary)
        Text("« \(phrase) »")
            .font(.callout.italic())
            .textSelection(.disabled)
            .fixedSize(horizontal: false, vertical: true)

        // TextEditor (et non TextField axis: .vertical, qui s'affiche avec une hauteur
        // nulle dans le panneau de la barre de menus) : le texte revient à la ligne.
        ZStack(alignment: .topLeading) {
            TextEditor(text: $typed)
                .font(.body)
                .scrollContentBackground(.hidden)
                .autocorrectionDisabled()
                .focused($focused)
                .padding(.horizontal, 4)
                .padding(.vertical, 6)
            if typed.isEmpty {
                Text("Tapez la phrase ici")
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .allowsHitTesting(false)
            }
        }
        .frame(height: 64)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(focused ? Color.accentColor.opacity(0.7) : Color.secondary.opacity(0.3),
                              lineWidth: focused ? 2 : 1)
        )
        .onChange(of: typed) { old, new in
            // Entrée ne crée pas de nouvelle ligne : elle valide si tout est prêt.
            if new.contains("\n") {
                typed = new.replacingOccurrences(of: "\n", with: "")
                if canUnlock { onConfirm(minutes) }
                return
            }
            if !UnlockChallenge.isPlausiblyTyped(previous: old, new: new) {
                typed = old
                pasteRefused = true
            } else if new.count > old.count {
                pasteRefused = false
            }
        }

        if pasteRefused {
            Text("Le collage est désactivé : tapez la phrase.")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }
}

/// Compte à rebours avant de pouvoir débloquer.
private struct WaitProgress: View {
    let remaining: Int
    let total: Int
    let unlocksToday: Int
    let progressive: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(remaining > 0 ? String(localized: "Patientez \(remaining) s") : String(localized: "Vous pouvez débloquer"),
                      systemImage: remaining > 0 ? "hourglass" : "checkmark.circle")
                    .font(.callout.weight(.medium))
                    .monospacedDigit()
                Spacer()
                if progressive && unlocksToday > 0 {
                    Text("\(unlocksToday + 1)e déblocage aujourd'hui")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            ProgressView(value: Double(total - remaining), total: Double(max(total, 1)))
                .animation(.linear(duration: 1), value: remaining)
            Text("Fermer ce menu remet le compte à rebours à zéro.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct Banner: View {
    let text: String
    let systemImage: String
    let tint: Color
    var action: (String, () -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(text, systemImage: systemImage)
                .font(.callout)
                .foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
            if let action {
                Button(action.0, action: action.1)
                    .controlSize(.small)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }
}
