import Foundation

/// Heure de la journée, à la minute près. Encodée en JSON sous la forme "HH:mm".
public struct TimeOfDay: Hashable, Comparable, Sendable, CustomStringConvertible {
    /// Minutes depuis minuit, 0..<1440.
    public let minutes: Int

    public init(hour: Int, minute: Int = 0) {
        precondition((0..<24).contains(hour) && (0..<60).contains(minute), "Heure invalide")
        self.minutes = hour * 60 + minute
    }

    public init?(_ string: String) {
        let parts = string.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count == 2,
              let h = Int(parts[0]), let m = Int(parts[1]),
              (0..<24).contains(h), (0..<60).contains(m)
        else { return nil }
        self.init(hour: h, minute: m)
    }

    public var hour: Int { minutes / 60 }
    public var minute: Int { minutes % 60 }
    public var description: String { String(format: "%02d:%02d", hour, minute) }

    public static func < (lhs: TimeOfDay, rhs: TimeOfDay) -> Bool { lhs.minutes < rhs.minutes }
}

extension TimeOfDay: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let value = TimeOfDay(raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Heure invalide : \(raw) (attendu HH:mm)")
        }
        self = value
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// Jour de la semaine, 1 = lundi … 7 = dimanche (norme ISO).
public enum Weekday: Int, Codable, CaseIterable, Comparable, Sendable {
    case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday

    /// Convertit le `weekday` de `Calendar` (1 = dimanche) en jour ISO.
    public init(calendarWeekday: Int) {
        self = Weekday(rawValue: (calendarWeekday + 5) % 7 + 1)!
    }

    public var shortName: String {
        switch self {
        case .monday: String(localized: "Lun", comment: "Lundi, abrégé")
        case .tuesday: String(localized: "Mar", comment: "Mardi, abrégé")
        case .wednesday: String(localized: "Mer", comment: "Mercredi, abrégé")
        case .thursday: String(localized: "Jeu", comment: "Jeudi, abrégé")
        case .friday: String(localized: "Ven", comment: "Vendredi, abrégé")
        case .saturday: String(localized: "Sam", comment: "Samedi, abrégé")
        case .sunday: String(localized: "Dim", comment: "Dimanche, abrégé")
        }
    }

    public static let weekdays: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
    public static let everyDay: Set<Weekday> = Set(allCases)

    public static func < (lhs: Weekday, rhs: Weekday) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Un créneau horaire dans la journée.
/// Si `end <= start`, le créneau passe minuit ; si `end == start`, il dure 24 h.
public struct TimeSlot: Codable, Hashable, Sendable {
    public var start: TimeOfDay
    public var end: TimeOfDay

    public init(start: TimeOfDay, end: TimeOfDay) {
        self.start = start
        self.end = end
    }

    public var crossesMidnight: Bool { end < start }
    public var isAllDay: Bool { end == start }
}

/// Une règle : des jours, un ou plusieurs créneaux, et ce qu'ils bloquent.
public struct Rule: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var days: Set<Weekday>
    /// Créneaux de blocage, appliqués à chacun des jours cochés.
    public var slots: [TimeSlot]
    /// Bundle identifiers des apps à bloquer (ex. "com.tinyspeck.slackmacgap").
    public var apps: [String]
    /// Domaines à bloquer (sous-domaines inclus), ex. "youtube.com".
    public var domains: [String]
    /// Groupes réutilisables bloqués par cette règle, en plus de `apps` et `domains`.
    public var groupIDs: [UUID]

    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        days: Set<Weekday>,
        slots: [TimeSlot],
        apps: [String] = [],
        domains: [String] = [],
        groupIDs: [UUID] = []
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.days = days
        self.slots = slots
        self.apps = apps
        self.domains = domains
        self.groupIDs = groupIDs
    }

    /// Raccourci pour une règle à un seul créneau.
    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        days: Set<Weekday>,
        start: TimeOfDay,
        end: TimeOfDay,
        apps: [String] = [],
        domains: [String] = [],
        groupIDs: [UUID] = []
    ) {
        self.init(id: id, name: name, isEnabled: isEnabled, days: days,
                  slots: [TimeSlot(start: start, end: end)],
                  apps: apps, domains: domains, groupIDs: groupIDs)
    }

    // `start` / `end` : ancien format à un seul créneau, encore accepté en lecture.
    private enum CodingKeys: String, CodingKey { case id, name, isEnabled, days, slots, start, end, apps, domains, groupIDs }

    // Décodage tolérant : le fichier peut être édité à la main.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? String(localized: "Sans nom")
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        days = try c.decodeIfPresent(Set<Weekday>.self, forKey: .days) ?? Weekday.everyDay
        if let slots = try c.decodeIfPresent([TimeSlot].self, forKey: .slots) {
            self.slots = slots
        } else {
            slots = [TimeSlot(start: try c.decode(TimeOfDay.self, forKey: .start),
                              end: try c.decode(TimeOfDay.self, forKey: .end))]
        }
        apps = try c.decodeIfPresent([String].self, forKey: .apps) ?? []
        domains = try c.decodeIfPresent([String].self, forKey: .domains) ?? []
        groupIDs = try c.decodeIfPresent([UUID].self, forKey: .groupIDs) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(isEnabled, forKey: .isEnabled)
        try c.encode(days.sorted(), forKey: .days)
        try c.encode(slots, forKey: .slots)
        try c.encode(apps, forKey: .apps)
        try c.encode(domains, forKey: .domains)
        try c.encode(groupIDs, forKey: .groupIDs)
    }
}

/// Groupe réutilisable d'apps et de sites (ex. « Réseaux sociaux »),
/// que plusieurs règles peuvent bloquer à des moments différents.
public struct BlockGroup: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var apps: [String]
    public var domains: [String]

    public init(id: UUID = UUID(), name: String, apps: [String] = [], domains: [String] = []) {
        self.id = id
        self.name = name
        self.apps = apps
        self.domains = domains
    }

    private enum CodingKeys: String, CodingKey { case id, name, apps, domains }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? String(localized: "Sans nom")
        apps = try c.decodeIfPresent([String].self, forKey: .apps) ?? []
        domains = try c.decodeIfPresent([String].self, forKey: .domains) ?? []
    }
}

/// Pause temporaire d'une règle (après avoir tapé la phrase de déblocage).
public struct Pause: Codable, Hashable, Sendable {
    public var ruleID: UUID
    public var until: Date

    public init(ruleID: UUID, until: Date) {
        self.ruleID = ruleID
        self.until = until
    }
}

public struct BloqusConfig: Codable, Equatable, Sendable {
    public static var defaultUnlockPhrase: String {
        String(localized: "Je choisis consciemment de débloquer cette distraction")
    }

    public var rules: [Rule]
    public var groups: [BlockGroup]
    public var pauses: [Pause]
    public var unlockPhrase: String
    /// Façon de débloquer : phrase, attente, ou les deux.
    public var unlock: UnlockSettings

    public init(
        rules: [Rule] = [],
        groups: [BlockGroup] = [],
        pauses: [Pause] = [],
        unlockPhrase: String = BloqusConfig.defaultUnlockPhrase,
        unlock: UnlockSettings = UnlockSettings()
    ) {
        self.rules = rules
        self.groups = groups
        self.pauses = pauses
        self.unlockPhrase = unlockPhrase
        self.unlock = unlock
    }

    private enum CodingKeys: String, CodingKey { case rules, groups, pauses, unlockPhrase, unlock }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rules = try c.decodeIfPresent([Rule].self, forKey: .rules) ?? []
        groups = try c.decodeIfPresent([BlockGroup].self, forKey: .groups) ?? []
        pauses = try c.decodeIfPresent([Pause].self, forKey: .pauses) ?? []
        let phrase = try c.decodeIfPresent(String.self, forKey: .unlockPhrase) ?? ""
        unlockPhrase = phrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? BloqusConfig.defaultUnlockPhrase : phrase
        unlock = try c.decodeIfPresent(UnlockSettings.self, forKey: .unlock) ?? UnlockSettings()
    }

    /// Met une règle en pause jusqu'à `until` (remplace une pause existante).
    public mutating func pause(ruleID: UUID, until: Date) {
        pauses.removeAll { $0.ruleID == ruleID }
        pauses.append(Pause(ruleID: ruleID, until: until))
    }

    /// Annule la pause d'une règle (le blocage reprend immédiatement).
    public mutating func resume(ruleID: UUID) {
        pauses.removeAll { $0.ruleID == ruleID }
    }

    public func group(id: UUID) -> BlockGroup? {
        groups.first { $0.id == id }
    }

    /// Groupes existants d'une règle (les références vers des groupes supprimés sont ignorées).
    public func groups(of rule: Rule) -> [BlockGroup] {
        rule.groupIDs.compactMap(group(id:))
    }

    /// Apps bloquées par une règle : les siennes + celles de ses groupes.
    public func effectiveApps(of rule: Rule) -> Set<String> {
        let all = rule.apps + groups(of: rule).flatMap(\.apps)
        return Set(all.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !ProtectedApps.bundleIDs.contains($0) })
    }

    /// Domaines (normalisés) bloqués par une règle : les siens + ceux de ses groupes.
    public func effectiveDomains(of rule: Rule) -> Set<String> {
        Set((rule.domains + groups(of: rule).flatMap(\.domains)).compactMap(Domain.normalize))
    }

    /// Supprime un groupe et le retire des règles qui l'utilisaient.
    public mutating func deleteGroup(id: UUID) {
        groups.removeAll { $0.id == id }
        for i in rules.indices {
            rules[i].groupIDs.removeAll { $0 == id }
        }
    }

    /// Supprime les pauses expirées et celles de règles qui n'existent plus.
    public mutating func prunePauses(now: Date) {
        let ids = Set(rules.map(\.id))
        pauses.removeAll { $0.until <= now || !ids.contains($0.ruleID) }
    }
}
