import AppKit
import SwiftUI

/// Langue de l'interface. Le choix est appliqué au prochain lancement de Bloqus
/// (macOS fixe la langue d'une app à son démarrage, via `AppleLanguages`).
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, french = "fr", english = "en"

    var id: String { rawValue }

    /// Nom affiché dans le sélecteur : chaque langue dans sa propre langue.
    var label: LocalizedStringKey {
        switch self {
        case .system: "Langue du système"
        case .french: "Français"
        case .english: "English"
        }
    }

    private static let key = "BloqusLanguage"

    /// Choix enregistré.
    static var saved: AppLanguage {
        get { UserDefaults.standard.string(forKey: key).flatMap(AppLanguage.init) ?? .system }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: key)
            if newValue == .system {
                UserDefaults.standard.removeObject(forKey: "AppleLanguages")
            } else {
                UserDefaults.standard.set([newValue.rawValue], forKey: "AppleLanguages")
            }
        }
    }

    /// Langue réellement utilisée par cette instance de l'app.
    static let running: String = Bundle.main.preferredLocalizations.first ?? "fr"

    /// Locale cohérente avec la langue de l'interface (noms des jours, etc.).
    static var effectiveLocale: Locale {
        Locale(identifier: running == "en" ? "en_US" : "fr_FR")
    }

    /// Choix en vigueur au lancement : s'il diffère du choix enregistré, il faut relancer.
    static let atLaunch: AppLanguage = saved

    static var needsRelaunch: Bool { saved != atLaunch }
}

enum AppLinks {
    static let repository = URL(string: "https://github.com/benoiteveillard/bloqus-app")!
    static let issues = URL(string: "https://github.com/benoiteveillard/bloqus-app/issues/new/choose")!
    static let license = URL(string: "https://github.com/benoiteveillard/bloqus-app/blob/main/LICENSE")!

    static var version: String {
        let info = Bundle.main.infoDictionary
        guard let short = info?["CFBundleShortVersionString"] as? String else { return "dev" }
        let build = info?["CFBundleVersion"] as? String
        return build.map { "\(short) (\($0))" } ?? short
    }
}

extension Color {
    /// Violet de l'icône (plus clair en mode sombre pour rester lisible).
    static let bloqus = Color(nsColor: NSColor(name: "BloqusAccent") { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.58, green: 0.52, blue: 1.0, alpha: 1)
            : NSColor(srgbRed: 0.33, green: 0.25, blue: 0.85, alpha: 1)
    })
}
