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
