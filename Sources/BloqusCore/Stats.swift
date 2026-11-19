import Foundation

/// Statistiques d'une journée.
public struct DayStats: Codable, Equatable, Sendable {
    /// Secondes pendant lesquelles au moins un blocage était actif (hors pauses).
    public var protectedSeconds: Int = 0
    /// Tentatives d'ouverture d'apps bloquées, par bundle id.
    public var blockedApps: [String: Int] = [:]
    /// Tentatives d'accès à des sites bloqués, par domaine.
    public var blockedSites: [String: Int] = [:]
    /// Nombre de déblocages (phrase tapée).
    public var unlocks: Int = 0
    /// Durée de pause demandée au total, en secondes.
    public var unlockedSeconds: Int = 0

    public init() {}

    public var attempts: Int { blockedApps.values.reduce(0, +) + blockedSites.values.reduce(0, +) }

    private enum CodingKeys: String, CodingKey { case protectedSeconds, blockedApps, blockedSites, unlocks, unlockedSeconds }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        protectedSeconds = try c.decodeIfPresent(Int.self, forKey: .protectedSeconds) ?? 0
        blockedApps = try c.decodeIfPresent([String: Int].self, forKey: .blockedApps) ?? [:]
        blockedSites = try c.decodeIfPresent([String: Int].self, forKey: .blockedSites) ?? [:]
        unlocks = try c.decodeIfPresent(Int.self, forKey: .unlocks) ?? 0
        unlockedSeconds = try c.decodeIfPresent(Int.self, forKey: .unlockedSeconds) ?? 0
    }
}

/// Historique local, agrégé par jour (clé "yyyy-MM-dd" en heure locale).
public struct StatsLog: Codable, Equatable, Sendable {
    public var days: [String: DayStats]

    public init(days: [String: DayStats] = [:]) {
        self.days = days
    }

    public static let retentionDays = 400

    // MARK: Enregistrement

    public mutating func addProtectedTime(_ seconds: Int, at date: Date, calendar: Calendar = .current) {
        guard seconds > 0 else { return }
        days[Self.key(date, calendar), default: DayStats()].protectedSeconds += seconds
    }

    public mutating func recordBlockedApp(_ bundleID: String, at date: Date, calendar: Calendar = .current) {
        days[Self.key(date, calendar), default: DayStats()].blockedApps[bundleID, default: 0] += 1
    }

    public mutating func recordBlockedSite(_ domain: String, at date: Date, calendar: Calendar = .current) {
        days[Self.key(date, calendar), default: DayStats()].blockedSites[domain, default: 0] += 1
    }

    public mutating func recordUnlock(seconds: Int, at date: Date, calendar: Calendar = .current) {
        let key = Self.key(date, calendar)
        days[key, default: DayStats()].unlocks += 1
        days[key, default: DayStats()].unlockedSeconds += max(0, seconds)
    }

    /// Oublie les jours trop anciens.
    public mutating func prune(now: Date, calendar: Calendar = .current) {
        guard let limit = calendar.date(byAdding: .day, value: -Self.retentionDays, to: now) else { return }
        let cutoff = Self.key(limit, calendar)
        days = days.filter { $0.key >= cutoff }
    }

    // MARK: Lecture

    public func day(_ date: Date, calendar: Calendar = .current) -> DayStats {
        days[Self.key(date, calendar)] ?? DayStats()
    }

    /// Résumé des `count` derniers jours (aujourd'hui inclus).
    public func summary(lastDays count: Int, now: Date, calendar: Calendar = .current) -> StatsSummary {
        let today = calendar.startOfDay(for: now)
        var perDay: [StatsSummary.Day] = []
        var total = DayStats()

        for offset in stride(from: count - 1, through: 0, by: -1) {
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let stats = day(date, calendar: calendar)
            perDay.append(.init(date: date, stats: stats))
            total.protectedSeconds += stats.protectedSeconds
            total.unlocks += stats.unlocks
            total.unlockedSeconds += stats.unlockedSeconds
            total.blockedApps.merge(stats.blockedApps, uniquingKeysWith: +)
            total.blockedSites.merge(stats.blockedSites, uniquingKeysWith: +)
        }

        let top = (total.blockedApps.map { StatsSummary.Distraction(kind: .app, id: $0.key, count: $0.value) }
            + total.blockedSites.map { StatsSummary.Distraction(kind: .site, id: $0.key, count: $0.value) })
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.id < $1.id }

        return StatsSummary(perDay: perDay, total: total, topDistractions: Array(top.prefix(8)),
                            streak: streakWithoutUnlock(now: now, calendar: calendar))
    }

    /// Jours consécutifs (jusqu'à aujourd'hui) avec du temps protégé et sans aucun déblocage.
    /// Aujourd'hui compte s'il est « propre » ; s'il n'a pas encore de temps protégé, on part d'hier.
    public func streakWithoutUnlock(now: Date, calendar: Calendar = .current) -> Int {
        var streak = 0
        var date = calendar.startOfDay(for: now)
        let today = day(date, calendar: calendar)
        if today.unlocks > 0 { return 0 }
        if today.protectedSeconds == 0 {
            date = calendar.date(byAdding: .day, value: -1, to: date)!
        }
        while true {
            let stats = day(date, calendar: calendar)
            guard stats.protectedSeconds > 0, stats.unlocks == 0 else { break }
            streak += 1
            date = calendar.date(byAdding: .day, value: -1, to: date)!
        }
        return streak
    }

    static func key(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

public struct StatsSummary: Equatable, Sendable {
    public struct Day: Equatable, Sendable {
        public let date: Date
        public let stats: DayStats
    }

    public struct Distraction: Equatable, Sendable {
        public enum Kind: Sendable { case app, site }
        public let kind: Kind
        public let id: String
        public let count: Int
    }

    public let perDay: [Day]
    public let total: DayStats
    public let topDistractions: [Distraction]
    public let streak: Int
}

/// Lecture / écriture de `stats.json`, à côté de la config.
public struct StatsStore: Sendable {
    public let url: URL

    public init(url: URL = ConfigStore.defaultURL.deletingLastPathComponent().appendingPathComponent("stats.json")) {
        self.url = url
    }

    public func load() -> StatsLog {
        guard let data = try? Data(contentsOf: url),
              let log = try? JSONDecoder().decode(StatsLog.self, from: data)
        else { return StatsLog() }
        return log
    }

    public func save(_ log: StatsLog) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(log).write(to: url, options: .atomic)
    }
}
