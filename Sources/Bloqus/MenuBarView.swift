import AppKit
import BloqusCore
import SwiftUI

struct MenuBarView: View {
    @Environment(BlockController.self) private var controller
    @Environment(\.openWindow) private var openWindow
    @State private var unlockingRuleID: UUID?

    private var state: BlockState { controller.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if let error = controller.loadError ?? controller.saveError {
                Banner(text: error, systemImage: "exclamationmark.triangle.fill", tint: .red)
            }
            if controller.chromeStatus == .notAuthorized {
                Banner(text: "Bloqus n'a pas l'autorisation de contrôler Chrome : les sites ne sont pas bloqués.",
                       systemImage: "exclamationmark.triangle.fill", tint: .orange,
                       action: ("Ouvrir les réglages", SystemSettings.openAutomationPrivacy))
            }
            if case .error(let message) = controller.chromeStatus {
                Banner(text: "Chrome : \(message)", systemImage: "exclamationmark.triangle", tint: .orange)
            }

            if state.activeRules.isEmpty {
                Text(controller.config.rules.isEmpty
                     ? "Aucune règle. Créez-en une dans les réglages."
                     : "Aucun créneau en cours.")
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 8) {
                    ForEach(state.activeRules, id: \.rule.id) { active in
                        ActiveRuleCard(
                            active: active,
                            now: state.date,
                            isUnlocking: unlockingRuleID == active.rule.id,
                            onUnlockTapped: { unlockingRuleID = active.rule.id },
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

            if let upcoming = nextUpcoming {
                Label("Prochain : \(upcoming.name), \(Format.dayTime(upcoming.date, now: state.date))",
                      systemImage: "clock")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Divider()

            HStack {
                Button("Réglages…") {
                    openWindow(id: "settings")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("Quitter") { NSApp.terminate(nil) }
                    .help("Quitter Bloqus lève tous les blocages")
            }
        }
        .padding(16)
        .frame(width: 340)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: state.isBlocking ? "lock.fill" : "lock.open")
                .font(.title2)
                .foregroundStyle(state.isBlocking ? Color.accentColor : .secondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text("Bloqus").font(.headline)
                Text(state.isBlocking ? "Blocage actif" : "Rien n'est bloqué")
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
        var parts = ["\(Format.duration(today.protectedSeconds)) protégées"]
        if today.attempts > 0 { parts.append("\(today.attempts) tentative\(today.attempts > 1 ? "s" : "")") }
        return "Aujourd'hui : " + parts.joined(separator: " · ")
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
                UnlockView(active: active, onCancel: onCancel, onUnlock: onUnlock)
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
        return parts.isEmpty ? "Rien à bloquer dans cette règle" : parts.joined(separator: " · ")
    }
}

/// Saisie de la phrase de déblocage (collage refusé).
private struct UnlockView: View {
    @Environment(BlockController.self) private var controller
    let active: ActiveRule
    let onCancel: () -> Void
    let onUnlock: (Int?) -> Void

    @State private var typed = ""
    @State private var minutes: Int? = 15
    @State private var pasteRefused = false
    @FocusState private var focused: Bool

    private var phrase: String { controller.config.unlockPhrase }
    private var isValid: Bool { UnlockChallenge.isSatisfied(typed: typed, phrase: phrase) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recopiez la phrase pour débloquer :")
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
                // Entrée ne crée pas de nouvelle ligne : elle valide si la phrase est juste.
                if new.contains("\n") {
                    typed = new.replacingOccurrences(of: "\n", with: "")
                    if isValid { onUnlock(minutes) }
                    return
                }
                if !UnlockChallenge.isPlausiblyTyped(previous: old, new: new) {
                    typed = old
                    pasteRefused = true
                }
            }

            if pasteRefused {
                Text("Le collage est désactivé : tapez la phrase.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            Picker("Durée", selection: $minutes) {
                Text("5 min").tag(Int?.some(5))
                Text("15 min").tag(Int?.some(15))
                Text("30 min").tag(Int?.some(30))
                Text("Fin du créneau").tag(Int?.none)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            HStack {
                Button("Annuler", action: onCancel)
                Spacer()
                Button("Débloquer") { onUnlock(minutes) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isValid)
            }
        }
        .onAppear {
            // Bloqus n'a pas d'icône dans le Dock : il faut l'activer pour que le panneau reçoive le clavier.
            NSApp.activate(ignoringOtherApps: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true }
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
