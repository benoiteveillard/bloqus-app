import AppKit
import SwiftUI

@main
struct BloqusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let controller = BlockController.shared

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environment(controller)
                .tint(.bloqus)
        } label: {
            MenuBarLabel()
                .environment(controller)
        }
        .menuBarExtraStyle(.window)

        Window("Bloqus", id: "settings") {
            SettingsView()
                .environment(controller)
        }
        .defaultSize(width: 1140, height: 720)
        .windowResizability(.contentMinSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var termSource: DispatchSourceSignal?
    private var launchedAtLogin = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        launchedAtLogin = Self.isLoginLaunch
        _ = AppLanguage.atLaunch // fige la langue de ce lancement
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Pas d'icône dans le Dock (aussi déclaré via LSUIElement dans le bundle).
        NSApp.setActivationPolicy(.accessory)
        #if DEBUG
        if let directory = Snapshot.directory {
            MainActor.assumeIsolated { Snapshot.run(to: directory) }
            return
        }
        #endif
        MainActor.assumeIsolated { BlockController.shared.start() }

        // Lancé à la main (Spotlight, Finder, Launchpad) : on montre les Réglages.
        // Lancé automatiquement à l'ouverture de session : on reste discret dans la barre de menus.
        if !launchedAtLogin {
            SettingsOpener.open()
        }

        // `pkill` / mise à jour : SIGTERM ne passe pas par applicationWillTerminate,
        // on enregistre les statistiques avant de quitter.
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler {
            MainActor.assumeIsolated { BlockController.shared.saveStats() }
            exit(0)
        }
        source.resume()
        termSource = source
    }

    /// Bloqus déjà ouvert et relancé (Spotlight + Entrée, double-clic…) : ouvrir les Réglages.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsOpener.open()
        return true
    }

    /// Lancement automatique à l'ouverture de session ?
    /// macOS le signale dans l'Apple Event d'ouverture ; à défaut, un lancement dans les
    /// 3 premières minutes après le démarrage du Mac est considéré comme automatique.
    private static var isLoginLaunch: Bool {
        if let event = NSAppleEventManager.shared().currentAppleEvent,
           event.eventClass == AEEventClass(kCoreEventClass),
           event.eventID == AEEventID(kAEOpenApplication),
           event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem) {
            return true
        }
        return ProcessInfo.processInfo.systemUptime < 180
    }

    /// Pendant un blocage, on ne quitte qu'après l'épreuve (phrase / attente) du menu.
    /// Une demande « Quitter » venue d'ailleurs (Moniteur d'activité, AppleScript…) est refusée,
    /// sauf déconnexion, redémarrage ou extinction : on ne bloque jamais ceux-là.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let controller = BlockController.shared
            if controller.quitAuthorized || !controller.state.isBlocking || Self.isSystemSessionEnding {
                return .terminateNow
            }
            // Pas d'annulation muette : on ouvre les Réglages avec l'épreuve de sortie.
            QuitRequest.request()
            return .terminateCancel
        }
    }

    /// Vrai si la demande de fermeture vient d'une déconnexion, d'un redémarrage ou d'une extinction.
    private static var isSystemSessionEnding: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventClass == AEEventClass(kCoreEventClass),
              event.eventID == AEEventID(kAEQuitApplication)
        else { return false }
        guard let reason = event.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason))?.enumCodeValue else {
            return false
        }
        let sessionEnding: [OSType] = [OSType(kAELogOut), OSType(kAEReallyLogOut), OSType(kAEShowRestartDialog),
                                       OSType(kAEShowShutdownDialog), OSType(kAERestart), OSType(kAEShutDown)]
        return sessionEnding.contains(reason)
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { BlockController.shared.saveStats() }
    }
}

/// Demande de fermeture refusée pendant un blocage (⌘Q, Moniteur d'activité…) :
/// les Réglages s'ouvrent et affichent l'épreuve de sortie.
enum QuitRequest {
    static let notification = Notification.Name("app.bloqus.quitRequest")
    @MainActor static var pending = false

    @MainActor static func request() {
        pending = true
        SettingsOpener.open()
        NotificationCenter.default.post(name: notification, object: nil)
    }
}

/// Ouvre la fenêtre des Réglages depuis l'AppDelegate, qui n'a pas accès à `openWindow` :
/// la demande passe par le libellé de la barre de menus, toujours présent.
enum SettingsOpener {
    static let notification = Notification.Name("app.bloqus.openSettings")
    /// Demande faite avant que le libellé n'existe (au lancement) : traitée à son apparition.
    @MainActor static var pending = false

    @MainActor static func open() {
        pending = true
        NotificationCenter.default.post(name: notification, object: nil)
    }
}

struct MenuBarLabel: View {
    @Environment(BlockController.self) private var controller
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: controller.state.isBlocking ? "hourglass.tophalf.filled" : "hourglass")
            .accessibilityLabel(controller.state.isBlocking ? String(localized: "Bloqus : blocage actif")
                                                            : String(localized: "Bloqus : rien n'est bloqué"))
            .onAppear(perform: openSettingsIfPending)
            .onReceive(NotificationCenter.default.publisher(for: SettingsOpener.notification)) { _ in
                openSettingsIfPending()
            }
    }

    private func openSettingsIfPending() {
        guard SettingsOpener.pending else { return }
        SettingsOpener.pending = false
        openWindow(id: "settings")
        NSApp.activate(ignoringOtherApps: true)
    }
}
