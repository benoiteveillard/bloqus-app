import AppKit
import BloqusCore

/// Navigateur pilotable par Apple Events (dictionnaire AppleScript type Chromium).
struct SupportedBrowser: Hashable, Sendable {
    let bundleID: String
    let name: String
    /// Vérifié en conditions réelles ; les autres partagent le même dictionnaire mais n'ont pas été testés.
    let tested: Bool

    static let all: [SupportedBrowser] = [
        SupportedBrowser(bundleID: "com.google.Chrome", name: "Google Chrome", tested: true),
        SupportedBrowser(bundleID: "com.vivaldi.Vivaldi", name: "Vivaldi", tested: false),
        SupportedBrowser(bundleID: "com.brave.Browser", name: "Brave", tested: false),
        SupportedBrowser(bundleID: "com.microsoft.edgemac", name: "Microsoft Edge", tested: false),
        SupportedBrowser(bundleID: "company.thebrowser.Browser", name: "Arc", tested: false),
        SupportedBrowser(bundleID: "org.chromium.Chromium", name: "Chromium", tested: false),
    ]

    static func named(_ bundleID: String) -> String {
        all.first { $0.bundleID == bundleID }?.name ?? bundleID
    }

    @MainActor
    static var installed: [SupportedBrowser] {
        all.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) != nil }
    }
}

/// Redirige les onglets ouverts sur un site bloqué vers la page « bloqué ».
/// macOS demande une fois par navigateur l'autorisation « Bloqus souhaite contrôler … ».
final class BrowserBlocker: @unchecked Sendable {
    enum Status: Equatable {
        case idle            // rien à surveiller (aucun site bloqué ou navigateur fermé)
        case watching        // surveillance active
        case notAuthorized   // autorisation Automatisation refusée
        case error(String)
    }

    /// Vérification chaque seconde pour le navigateur au premier plan, sinon toutes les N secondes.
    static let backgroundInterval: TimeInterval = 4

    /// Appelés sur le thread principal.
    var onStatus: ([String: Status]) -> Void = { _ in }
    /// Un onglet a été redirigé (hôte du site bloqué).
    var onRedirect: (String) -> Void = { _ in }

    // Accédés uniquement sur le main thread.
    private var busy = false
    private var lastScan: [String: Date] = [:]
    private var statuses: [String: Status] = [:]
    /// Incrémenté quand plus aucun site n'est bloqué : les résultats d'un scan lancé avant sont ignorés.
    private var generation = 0

    // Toutes les opérations AppleScript se font sur cette file (NSAppleScript n'est pas thread-safe).
    private let queue = DispatchQueue(label: "bloqus.browsers", qos: .userInitiated)
    private var listScripts: [String: NSAppleScript] = [:] // file `queue`

    @MainActor
    func enforce(_ state: BlockState, blockPage: URL) {
        let openIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let running = SupportedBrowser.all.filter { openIDs.contains($0.bundleID) }
        let runningIDs = Set(running.map(\.bundleID))
        for id in statuses.keys where !runningIDs.contains(id) { statuses[id] = .idle }

        guard !state.blockedDomains.isEmpty else {
            if statuses.values.contains(where: { $0 != .idle }) { generation += 1 }
            for id in statuses.keys { statuses[id] = .idle }
            publish()
            return
        }
        guard !busy else { return }

        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let now = Date()
        let due = running.filter { browser in
            browser.bundleID == frontmost
                || now.timeIntervalSince(lastScan[browser.bundleID] ?? .distantPast) >= Self.backgroundInterval
        }
        guard !due.isEmpty else {
            publish()
            return
        }
        due.forEach { lastScan[$0.bundleID] = now }
        busy = true
        let scanGeneration = generation

        queue.async { [self] in
            var results: [String: Status] = [:]
            var redirected: [String] = []
            for browser in due {
                results[browser.bundleID] = scan(browser, state: state, blockPage: blockPage, redirected: &redirected)
            }
            DispatchQueue.main.async { [self] in
                busy = false
                redirected.forEach(onRedirect) // redirections réellement faites : toujours comptées
                guard scanGeneration == generation else { return } // plus rien à bloquer entre-temps
                statuses.merge(results) { _, new in new }
                publish()
            }
        }
    }

    @MainActor
    private func publish() {
        onStatus(statuses)
    }

    // MARK: - Sur la file `queue`

    private func scan(_ browser: SupportedBrowser, state: BlockState, blockPage: URL,
                      redirected: inout [String]) -> Status {
        let id = browser.bundleID
        if listScripts[id] == nil {
            // Le test « is running » évite de relancer un navigateur qui vient d'être fermé.
            listScripts[id] = NSAppleScript(source: """
                if application id "\(id)" is running then
                    tell application id "\(id)" to return URL of every tab of every window
                end if
                return {}
                """)
        }
        guard let script = listScripts[id] else { return .error(String(localized: "Script invalide")) }

        var errorInfo: NSDictionary?
        let windows = script.executeAndReturnError(&errorInfo)
        if let errorInfo { return Self.status(for: errorInfo) }

        // Listes AppleScript indexées à partir de 1 : une liste d'URL par fenêtre.
        for w in stride(from: 1, through: windows.numberOfItems, by: 1) {
            guard let tabs = windows.atIndex(w) else { continue }
            for t in stride(from: 1, through: tabs.numberOfItems, by: 1) {
                guard let url = tabs.atIndex(t)?.stringValue,
                      let rule = state.blockingRule(forURL: url)
                else { continue }
                let target = Self.blockPageURL(base: blockPage, blockedURL: url, rule: rule)
                switch redirect(id, window: w, tab: t, from: url, to: target) {
                case .redirected: redirected.append(Domain.host(ofURL: url) ?? url)
                case .skipped: break
                case .failed(let status): return status
                }
            }
        }
        return .watching
    }

    private enum RedirectResult {
        case redirected, skipped, failed(Status)
    }

    /// Redirige l'onglet t de la fenêtre w, seulement s'il affiche toujours l'URL lue :
    /// si l'ordre des fenêtres a changé entre-temps, on ne touche pas au mauvais onglet.
    private func redirect(_ bundleID: String, window: Int, tab: Int, from original: String, to target: String) -> RedirectResult {
        let source = """
            tell application id "\(bundleID)"
                set theTab to tab \(tab) of window \(window)
                if (URL of theTab) is "\(Self.escape(original))" then
                    set URL of theTab to "\(Self.escape(target))"
                    return true
                end if
                return false
            end tell
            """
        var errorInfo: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&errorInfo)
        if let errorInfo {
            let code = errorInfo[NSAppleScript.errorNumber] as? Int ?? 0
            // Onglet fermé entre-temps (-1719 / -1728) : sans importance, on réessaiera.
            if code == -1719 || code == -1728 { return .skipped }
            return .failed(Self.status(for: errorInfo))
        }
        return result?.booleanValue == true ? .redirected : .skipped
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func status(for errorInfo: NSDictionary) -> Status {
        let code = errorInfo[NSAppleScript.errorNumber] as? Int ?? 0
        switch code {
        case -1743: return .notAuthorized
        case -600, -609, -1728: return .watching // navigateur en cours de fermeture / fenêtre disparue
        default:
            let message = errorInfo[NSAppleScript.errorMessage] as? String ?? String(localized: "erreur \(code)")
            return .error(message)
        }
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    static func blockPageURL(base: URL, blockedURL: String, rule: ActiveRule) -> String {
        var components = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "site", value: Domain.host(ofURL: blockedURL) ?? blockedURL),
            URLQueryItem(name: "rule", value: rule.rule.name),
            URLQueryItem(name: "until", value: timeFormatter.string(from: rule.window.end)),
            URLQueryItem(name: "from", value: blockedURL),
        ]
        return components.url!.absoluteString
    }
}
