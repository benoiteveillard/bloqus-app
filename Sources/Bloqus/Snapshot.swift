#if DEBUG
import AppKit
import SwiftUI

/// Outil de développement : dessine chaque page dans un PNG, sans capture d'écran.
///   BLOQUS_CONFIG=/tmp/config.json BLOQUS_SNAPSHOT_DIR=/tmp/shots .build/debug/Bloqus -AppleLanguages '(en)'
/// Les blocages ne sont pas appliqués dans ce mode.
@MainActor
enum Snapshot {
    static var directory: URL? {
        ProcessInfo.processInfo.environment["BLOQUS_SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) }
    }

    static func run(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let controller = BlockController.shared
        var jobs: [(String, AnyView, NSSize)] = SettingsPage.allCases.map { page in
            ("settings-\(page.rawValue)", AnyView(SettingsView(page: page).environment(controller)),
             NSSize(width: 1060, height: 700))
        }
        jobs.append(("menu", AnyView(MenuBarView().environment(controller)), NSSize(width: 340, height: 520)))
        render(jobs, to: directory)
    }

    private static func render(_ jobs: [(String, AnyView, NSSize)], to directory: URL) {
        guard let (name, view, size) = jobs.first else {
            exit(0)
        }
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: 80, y: 80), size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        let host = NSHostingView(rootView: view)
        host.sizingOptions = [] // la fenêtre garde la taille demandée
        window.contentView = host
        window.setContentSize(size)
        window.title = "Bloqus"
        window.orderFrontRegardless()

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            // Capture de la fenêtre (une app peut capturer ses propres fenêtres sans autorisation).
            if let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(window.windowNumber),
                                                   [.boundsIgnoreFraming, .bestResolution]) {
                let rep = NSBitmapImageRep(cgImage: image)
                let url = directory.appendingPathComponent("\(name).png")
                try? rep.representation(using: .png, properties: [:])?.write(to: url)
            }
            window.orderOut(nil)
            render(Array(jobs.dropFirst()), to: directory)
        }
    }
}
#endif
