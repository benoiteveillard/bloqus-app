import AppKit
import BloqusCore

/// Redirige les onglets Chrome ouverts sur un site bloqué vers la page « bloqué ».
/// Passe par Apple Events (AppleScript) : macOS demande une fois l'autorisation
/// « Bloqus souhaite contrôler Google Chrome ».
final class ChromeBlocker: @unchecked Sendable {
    enum Status: Equatable {
        case idle            // rien à surveiller (aucun site bloqué ou Chrome fermé)
        case watching        // surveillance active
        case notAuthorized   // autorisation Automatisation refusée
        case error(String)
    }

    static let bundleID = "com.google.Chrome"

    /// Appelés sur le thread principal.
    var onStatus: (Status) -> Void = { _ in }
    /// Un onglet a été redirigé (hôte du site bloqué).
    var onRedirect: (String) -> Void = { _ in }

    // Toutes les opérations AppleScript se font sur cette file (NSAppleScript n'est pas thread-safe).
    private let queue = DispatchQueue(label: "bloqus.chrome", qos: .userInitiated)
    private var busy = false // accédé uniquement sur le main thread

    private lazy var listScript: NSAppleScript? = NSAppleScript(source: """
        if application id "\(ChromeBlocker.bundleID)" is running then
            tell application id "\(ChromeBlocker.bundleID)"
                return {id of every window, URL of every tab of every window}
            end tell
        end if
        return {}
        """)

    @MainActor
    func enforce(_ state: BlockState, blockPage: URL) {
        guard !state.blockedDomains.isEmpty,
              !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty
        else {
            onStatus(.idle)
            return
        }
        guard !busy else { return }
        busy = true

        queue.async { [self] in
            var redirected: [String] = []
            let status = scan(state, blockPage: blockPage, redirected: &redirected)
            DispatchQueue.main.async { [self] in
                busy = false
                onStatus(status)
                redirected.forEach(onRedirect)
            }
        }
    }

    // MARK: - Sur la file `queue`

    private func scan(_ state: BlockState, blockPage: URL, redirected: inout [String]) -> Status {
        guard let script = listScript else { return .error("Script invalide") }
        var errorInfo: NSDictionary?
        let result = script.executeAndReturnError(&errorInfo)
        if let errorInfo { return Self.status(for: errorInfo) }
        guard result.numberOfItems == 2,
              let windowIDs = result.atIndex(1), let urlsByWindow = result.atIndex(2)
        else { return .watching } // Chrome vient de se fermer

        // Les listes AppleScript sont indexées à partir de 1.
        let windowCount = min(windowIDs.numberOfItems, urlsByWindow.numberOfItems)
        for w in stride(from: 1, through: windowCount, by: 1) {
            guard let windowID = windowIDs.atIndex(w)?.int32Value,
                  let tabs = urlsByWindow.atIndex(w)
            else { continue }
            for t in stride(from: 1, through: tabs.numberOfItems, by: 1) {
                guard let url = tabs.atIndex(t)?.stringValue,
                      let rule = state.blockingRule(forURL: url)
                else { continue }
                let target = Self.blockPageURL(base: blockPage, blockedURL: url, rule: rule)
                if let status = redirect(windowID: windowID, tabIndex: t, to: target) { return status }
                redirected.append(Domain.host(ofURL: url) ?? url)
            }
        }
        return .watching
    }

    private func redirect(windowID: Int32, tabIndex: Int, to url: String) -> Status? {
        let escaped = url.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
            tell application id "\(Self.bundleID)"
                set URL of tab \(tabIndex) of window id \(windowID) to "\(escaped)"
            end tell
            """
        var errorInfo: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&errorInfo)
        // Onglet fermé entre-temps (-1719 / -1728) : sans importance, on réessaiera.
        if let errorInfo, let code = errorInfo[NSAppleScript.errorNumber] as? Int, code == -1743 {
            return .notAuthorized
        }
        return nil
    }

    private static func status(for errorInfo: NSDictionary) -> Status {
        let code = errorInfo[NSAppleScript.errorNumber] as? Int ?? 0
        switch code {
        case -1743: return .notAuthorized
        case -600, -609, -1728: return .watching // Chrome en cours de fermeture / fenêtre disparue
        default:
            let message = errorInfo[NSAppleScript.errorMessage] as? String ?? "erreur \(code)"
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
