import Foundation

/// Une règle actuellement dans son créneau.
public struct ActiveRule: Equatable, Sendable {
    public let rule: Rule
    /// Occurrence du créneau en cours (début → fin).
    public let window: DateInterval
    /// Si la règle est en pause, date de fin de la pause.
    public let pausedUntil: Date?
    /// Apps bloquées par la règle, groupes compris.
    public let apps: Set<String>
    /// Domaines normalisés bloqués par la règle, groupes compris.
    public let domains: Set<String>

    public var isPaused: Bool { pausedUntil != nil }
}

/// Ce qui doit être bloqué à un instant donné.
public struct BlockState: Equatable, Sendable {
    public let date: Date
    /// Règles dans leur créneau (en pause ou non).
    public let activeRules: [ActiveRule]
    public let blockedApps: Set<String>
    public let blockedDomains: Set<String>
    /// Prochain instant où l'état peut changer (début/fin de créneau, fin de pause).
    public let nextChange: Date?

    public var isBlocking: Bool { !blockedApps.isEmpty || !blockedDomains.isEmpty }

    public func isAppBlocked(bundleID: String) -> Bool {
        blockedApps.contains(bundleID)
    }

    public func isURLBlocked(_ url: String) -> Bool {
        guard let host = Domain.host(ofURL: url) else { return false }
        return Domain.isBlocked(host: host, by: blockedDomains)
    }
}

public struct ScheduleEngine: Sendable {
    public var calendar: Calendar

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    /// La plage de blocage de `rule` qui contient `date`, s'il y en a une.
    /// Les créneaux qui se chevauchent ou se suivent sont fusionnés (10h–12h + 12h–14h → 10h–14h).
    /// Les règles désactivées n'ont jamais de plage.
    public func currentWindow(of rule: Rule, at date: Date) -> DateInterval? {
        windows(of: rule, around: date).first { $0.start <= date && date < $0.end }
    }

    public func isActive(_ rule: Rule, at date: Date) -> Bool {
        currentWindow(of: rule, at: date) != nil
    }

    /// Prochain début de plage strictement après `date`.
    public func nextStart(of rule: Rule, after date: Date) -> Date? {
        windows(of: rule, around: date).first { $0.start > date }?.start
    }

    /// Si `rule` (version modifiée, pas encore enregistrée) bloquerait dès maintenant,
    /// la plage concernée. Tient compte d'une pause en cours sur la même règle.
    /// Sert à prévenir avant d'enregistrer une modification qui déclencherait un blocage.
    public func immediateBlock(of rule: Rule, in config: BloqusConfig, at date: Date) -> DateInterval? {
        guard let window = currentWindow(of: rule, at: date) else { return nil }
        let paused = config.pauses.contains { $0.ruleID == rule.id && $0.until > date }
        return paused ? nil : window
    }

    public func state(for config: BloqusConfig, at date: Date) -> BlockState {
        var active: [ActiveRule] = []
        var apps = Set<String>()
        var domains = Set<String>()
        var changes: [Date] = []

        for rule in config.rules {
            if let next = nextStart(of: rule, after: date) { changes.append(next) }
            guard let window = currentWindow(of: rule, at: date) else { continue }
            changes.append(window.end)

            let pause = config.pauses
                .filter { $0.ruleID == rule.id && $0.until > date }
                .map(\.until)
                .max()
            let ruleApps = config.effectiveApps(of: rule)
            let ruleDomains = config.effectiveDomains(of: rule)
            active.append(ActiveRule(rule: rule, window: window, pausedUntil: pause,
                                     apps: ruleApps, domains: ruleDomains))

            if let pause {
                changes.append(pause)
            } else {
                apps.formUnion(ruleApps)
                domains.formUnion(ruleDomains)
            }
        }

        return BlockState(
            date: date,
            activeRules: active,
            blockedApps: apps,
            blockedDomains: domains,
            nextChange: changes.filter { $0 > date }.min()
        )
    }

    /// Plages fusionnées de la règle, de la veille à J+7, triées.
    /// La veille est incluse car un créneau commencé hier peut passer minuit.
    private func windows(of rule: Rule, around date: Date) -> [DateInterval] {
        guard rule.isEnabled, !rule.days.isEmpty, !rule.slots.isEmpty else { return [] }
        let today = calendar.startOfDay(for: date)
        var raw: [DateInterval] = []
        for offset in -1...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let weekday = Weekday(calendarWeekday: calendar.component(.weekday, from: day))
            guard rule.days.contains(weekday) else { continue }
            raw += rule.slots.compactMap { occurrence(of: $0, onDayStarting: day) }
        }

        var merged: [DateInterval] = []
        for window in raw.sorted(by: { $0.start < $1.start }) {
            if let last = merged.last, window.start <= last.end {
                merged[merged.count - 1] = DateInterval(start: last.start, end: max(last.end, window.end))
            } else {
                merged.append(window)
            }
        }
        return merged
    }

    /// Occurrence d'un créneau qui démarre le jour `day` (minuit).
    private func occurrence(of slot: TimeSlot, onDayStarting day: Date) -> DateInterval? {
        // Fin calculée en heure locale (et non start + durée) pour rester juste
        // les nuits de changement d'heure. end <= start : le créneau finit le lendemain.
        let endDayOffset = slot.end > slot.start ? 0 : 1
        guard let start = calendar.date(bySettingHour: slot.start.hour, minute: slot.start.minute, second: 0, of: day),
              let endDay = calendar.date(byAdding: .day, value: endDayOffset, to: day),
              let end = calendar.date(bySettingHour: slot.end.hour, minute: slot.end.minute, second: 0, of: endDay),
              end > start
        else { return nil }
        return DateInterval(start: start, end: end)
    }
}
