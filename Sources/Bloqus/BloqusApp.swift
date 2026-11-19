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
        } label: {
            MenuBarLabel()
                .environment(controller)
        }
        .menuBarExtraStyle(.window)

        Window("Réglages Bloqus", id: "settings") {
            SettingsView()
                .environment(controller)
        }
        .defaultSize(width: 820, height: 560)
        .windowResizability(.contentMinSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var termSource: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Pas d'icône dans le Dock (aussi déclaré via LSUIElement dans le bundle).
        NSApp.setActivationPolicy(.accessory)
        MainActor.assumeIsolated { BlockController.shared.start() }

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

    /// Pendant un blocage, on ne quitte qu'après l'épreuve (phrase / attente) du menu.
    /// Une demande « Quitter » venue d'ailleurs (Moniteur d'activité, AppleScript…) est refusée,
    /// sauf déconnexion, redémarrage ou extinction : on ne bloque jamais ceux-là.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let controller = BlockController.shared
            if controller.quitAuthorized || !controller.state.isBlocking || Self.isSystemSessionEnding {
                return .terminateNow
            }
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

struct MenuBarLabel: View {
    @Environment(BlockController.self) private var controller

    var body: some View {
        Image(systemName: controller.state.isBlocking ? "lock.fill" : "lock.open")
            .accessibilityLabel(controller.state.isBlocking ? "Bloqus : blocage actif" : "Bloqus : rien n'est bloqué")
    }
}
