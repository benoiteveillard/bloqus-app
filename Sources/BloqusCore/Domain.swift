import Foundation

/// Normalisation et correspondance des domaines bloqués.
public enum Domain {
    /// Transforme une saisie utilisateur en domaine canonique.
    /// "https://www.YouTube.com/watch?v=1" → "youtube.com", "*.reddit.com" → "reddit.com".
    /// Renvoie nil si la saisie n'est pas un domaine plausible.
    public static func normalize(_ input: String) -> String? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let range = s.range(of: "://") { s = String(s[range.upperBound...]) }
        if let cut = s.firstIndex(where: { "/?#".contains($0) }) { s = String(s[..<cut]) }
        if let at = s.lastIndex(of: "@") { s = String(s[s.index(after: at)...]) }
        if let colon = s.lastIndex(of: ":") { s = String(s[..<colon]) }
        if s.hasPrefix("*.") { s.removeFirst(2) }
        if s.hasPrefix("www.") { s.removeFirst(4) }
        while s.hasSuffix(".") { s.removeLast() }

        let labels = s.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2,
              labels.allSatisfy({ isValidLabel($0) })
        else { return nil }
        return s
    }

    /// Extrait l'hôte d'une URL ("https://m.youtube.com/x" → "m.youtube.com").
    public static func host(ofURL url: String) -> String? {
        guard let host = URLComponents(string: url.trimmingCharacters(in: .whitespaces))?.host?.lowercased(),
              !host.isEmpty
        else { return nil }
        return host.hasSuffix(".") ? String(host.dropLast()) : host
    }

    /// Vrai si `host` est un des domaines bloqués ou un de leurs sous-domaines.
    /// "m.youtube.com" est bloqué par "youtube.com", mais pas "notyoutube.com".
    public static func isBlocked(host: String, by domains: Set<String>) -> Bool {
        var candidate = host.lowercased()
        while true {
            if domains.contains(candidate) { return true }
            guard let dot = candidate.firstIndex(of: ".") else { return false }
            candidate = String(candidate[candidate.index(after: dot)...])
        }
    }

    private static func isValidLabel(_ label: Substring) -> Bool {
        guard (1...63).contains(label.count),
              label.first != "-", label.last != "-"
        else { return false }
        return label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }
}
