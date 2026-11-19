import AppKit
import BloqusCore

/// Ferme les apps bloquées dès qu'elles sont lancées ou ramenées au premier plan.
@MainActor
final class AppBlocker {
    var stateProvider: () -> BlockState? = { nil }
    /// Appelé quand une app est bloquée (bundle id, nom affiché, règle responsable).
    /// Limité à une fois toutes les 20 s par app, pour compter des tentatives et non des clics.
    var onBlocked: (String, String, ActiveRule?) -> Void = { _, _, _ in }

    private var observers: [NSObjectProtocol] = []
    private var lastNotified: [String: Date] = [:]

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        let events: [(Notification.Name, Bool)] = [
            (NSWorkspace.didLaunchApplicationNotification, true),
            (NSWorkspace.didActivateApplicationNotification, false),
            (NSWorkspace.didUnhideApplicationNotification, false),
        ]
        for (name, justLaunched) in events {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
                MainActor.assumeIsolated { self?.handle(app, justLaunched: justLaunched) }
            }
            observers.append(token)
        }
    }

    /// Passe en revue toutes les apps ouvertes (début de créneau, fin de pause…).
    func sweep() {
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            handle(app, justLaunched: false)
        }
    }

    private func handle(_ app: NSRunningApplication, justLaunched: Bool) {
        guard let bundleID = app.bundleIdentifier,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let state = stateProvider(),
              state.isAppBlocked(bundleID: bundleID)
        else { return }

        // Fermeture « polie » : une app avec un document non enregistré peut refuser.
        // Elle reste alors masquée, et sera re-masquée à chaque tentative d'activation.
        app.hide()
        app.terminate()

        if justLaunched {
            // Une app qui vient d'être lancée n'a rien à enregistrer : on force si besoin.
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard !app.isTerminated, self?.stateProvider()?.isAppBlocked(bundleID: bundleID) == true else { return }
                app.forceTerminate()
            }
        }

        let now = Date()
        if now.timeIntervalSince(lastNotified[bundleID] ?? .distantPast) > 20 {
            lastNotified[bundleID] = now
            onBlocked(bundleID, app.localizedName ?? bundleID, state.blockingRule(forApp: bundleID))
        }
    }
}
