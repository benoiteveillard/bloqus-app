import Foundation

/// Listes de sites prêtes à l'emploi.
public struct DomainPreset: Identifiable, Sendable {
    /// Identifiant stable (le nom affiché est traduit).
    public let id: String
    public let name: String
    public let domains: [String]

    public static let all: [DomainPreset] = [
        DomainPreset(id: "youtube", name: "YouTube", domains: ["youtube.com", "youtu.be", "youtube-nocookie.com"]),
        DomainPreset(id: "social", name: String(localized: "Réseaux sociaux"), domains: [
            "x.com", "twitter.com", "facebook.com", "instagram.com", "tiktok.com",
            "linkedin.com", "reddit.com", "threads.net", "bsky.app", "snapchat.com", "pinterest.com",
        ]),
        DomainPreset(id: "news", name: String(localized: "Actualités"), domains: [
            "lemonde.fr", "lefigaro.fr", "liberation.fr", "francetvinfo.fr", "bfmtv.com",
            "20minutes.fr", "leparisien.fr", "news.google.com", "news.ycombinator.com",
        ]),
        DomainPreset(id: "streaming", name: "Streaming", domains: [
            "netflix.com", "primevideo.com", "disneyplus.com", "twitch.tv", "canalplus.com", "max.com",
        ]),
        DomainPreset(id: "shopping", name: "Shopping", domains: ["amazon.fr", "amazon.com", "leboncoin.fr", "vinted.fr", "aliexpress.com"]),
    ]
}

/// Bundle ids qu'on ne ferme jamais, même s'ils sont dans une règle.
public enum ProtectedApps {
    public static let bundleIDs: Set<String> = [
        "com.apple.finder", "com.apple.dock", "com.apple.loginwindow",
        "com.apple.systempreferences", "com.apple.SystemSettings", "com.apple.controlcenter",
        "com.apple.Spotlight", "com.apple.WindowManager",
    ]
}

extension UnlockChallenge {
    /// Heuristique anti-collage : une frappe ajoute au plus quelques caractères à la fois.
    /// Un ajout massif d'un coup (collage, glisser-déposer) est refusé.
    public static func isPlausiblyTyped(previous: String, new: String) -> Bool {
        new.count - previous.count <= 3
    }
}

extension BloqusConfig {
    /// Met en pause une règle active pendant `minutes` (nil = jusqu'à la fin du créneau),
    /// sans jamais dépasser la fin du créneau en cours.
    public mutating func pause(_ active: ActiveRule, minutes: Int?, now: Date) {
        var until = active.window.end
        if let minutes {
            until = min(until, now.addingTimeInterval(TimeInterval(minutes * 60)))
        }
        pause(ruleID: active.rule.id, until: until)
    }
}

extension BlockState {
    /// Une règle active et non en pause est verrouillée : on ne peut ni la modifier ni la supprimer
    /// (sinon il suffirait de l'éditer pour contourner la phrase de déblocage).
    public func isLocked(ruleID: UUID) -> Bool {
        activeRules.contains { $0.rule.id == ruleID && !$0.isPaused }
    }

    /// Un groupe utilisé par une règle verrouillée est verrouillé aussi
    /// (sinon on pourrait vider le groupe pour contourner le blocage).
    public func isLocked(groupID: UUID) -> Bool {
        activeRules.contains { !$0.isPaused && $0.rule.groupIDs.contains(groupID) }
    }

    /// Règle active (non en pause) responsable du blocage d'une URL.
    public func blockingRule(forURL url: String) -> ActiveRule? {
        guard let host = Domain.host(ofURL: url) else { return nil }
        return activeRules.first { !$0.isPaused && Domain.isBlocked(host: host, by: $0.domains) }
    }

    /// Règle active (non en pause) responsable du blocage d'une app.
    public func blockingRule(forApp bundleID: String) -> ActiveRule? {
        activeRules.first { !$0.isPaused && $0.apps.contains(bundleID) }
    }
}
