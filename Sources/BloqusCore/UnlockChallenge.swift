import Foundation

/// Vérifie la phrase à taper pour débloquer.
/// Tolère la casse, les espaces en trop et les variantes d'apostrophe,
/// mais pas les fautes : le but est de rendre le déblocage délibéré.
public enum UnlockChallenge {
    public static func isSatisfied(typed: String, phrase: String) -> Bool {
        let expected = normalize(phrase)
        return !expected.isEmpty && normalize(typed) == expected
    }

    static func normalize(_ s: String) -> String {
        s.replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}

/// Comment on débloque une règle en cours.
public enum UnlockMethod: String, Codable, CaseIterable, Sendable {
    /// Recopier la phrase de déblocage.
    case phrase
    /// Attendre un compte à rebours.
    case wait
    /// Recopier la phrase ET attendre.
    case both

    public var requiresPhrase: Bool { self != .wait }
    public var requiresWait: Bool { self != .phrase }
}

public struct UnlockSettings: Codable, Equatable, Sendable {
    public static let maxWaitSeconds = 600
    public static let waitChoices = [5, 10, 15, 30, 60, 120]

    public var method: UnlockMethod
    /// Attente du premier déblocage de la journée.
    public var waitSeconds: Int
    /// Allonge l'attente à chaque déblocage du jour : 5 s, 10 s, 15 s…
    public var progressive: Bool

    public init(method: UnlockMethod = .phrase, waitSeconds: Int = 5, progressive: Bool = true) {
        self.method = method
        self.waitSeconds = waitSeconds
        self.progressive = progressive
    }

    private enum CodingKeys: String, CodingKey { case method, waitSeconds, progressive }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        method = (try? c.decodeIfPresent(UnlockMethod.self, forKey: .method)) ?? .phrase
        waitSeconds = max(1, try c.decodeIfPresent(Int.self, forKey: .waitSeconds) ?? 5)
        progressive = try c.decodeIfPresent(Bool.self, forKey: .progressive) ?? true
    }

    /// Attente à imposer, sachant combien de déblocages ont déjà eu lieu aujourd'hui.
    /// Progressif : base × (déblocages + 1), plafonné à 10 min. 0 si le mode n'impose pas d'attente.
    public func waitDuration(unlocksToday: Int) -> Int {
        guard method.requiresWait else { return 0 }
        let base = max(1, waitSeconds)
        let seconds = progressive ? base * (max(0, unlocksToday) + 1) : base
        return min(seconds, Self.maxWaitSeconds)
    }
}
