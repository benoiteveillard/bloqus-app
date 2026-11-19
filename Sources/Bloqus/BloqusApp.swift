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
