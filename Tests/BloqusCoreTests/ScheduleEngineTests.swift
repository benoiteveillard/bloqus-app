import Foundation
import Testing
@testable import BloqusCore

/// Calendrier fixe pour des tests déterministes. Le 16/11/2026 est un lundi.
let paris: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Paris")!
    return c
}()

func date(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 11) -> Date {
    paris.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
}

let engine = ScheduleEngine(calendar: paris)

func rule(
    _ start: String, _ end: String,
    days: Set<Weekday> = Weekday.everyDay,
    apps: [String] = [], domains: [String] = ["youtube.com"],
    enabled: Bool = true
) -> Rule {
    Rule(name: "test", isEnabled: enabled, days: days,
         start: TimeOfDay(start)!, end: TimeOfDay(end)!, apps: apps, domains: domains)
}

@Suite struct TimeOfDayTests {
    @Test func parsesAndFormats() {
        #expect(TimeOfDay("09:05")?.minutes == 545)
        #expect(TimeOfDay("9:05")?.description == "09:05")
        #expect(TimeOfDay("24:00") == nil)
        #expect(TimeOfDay("12:60") == nil)
        #expect(TimeOfDay("midi") == nil)
    }

    @Test func weekdayConversion() {
        #expect(Weekday(calendarWeekday: 1) == .sunday)
        #expect(Weekday(calendarWeekday: 2) == .monday)
        #expect(Weekday(calendarWeekday: 7) == .saturday)
        #expect(Weekday(calendarWeekday: paris.component(.weekday, from: date(16, 12))) == .monday)
    }
}

@Suite struct ScheduleTests {
    @Test func simpleWindow() {
        let r = rule("09:00", "12:30")
        #expect(!engine.isActive(r, at: date(16, 8, 59)))
        #expect(engine.isActive(r, at: date(16, 9, 0)))
        #expect(engine.isActive(r, at: date(16, 12, 29)))
        #expect(!engine.isActive(r, at: date(16, 12, 30)))   // fin exclusive
    }

    @Test func respectsDays() {
        let r = rule("09:00", "17:00", days: Weekday.weekdays)
        #expect(engine.isActive(r, at: date(20, 10)))   // vendredi
        #expect(!engine.isActive(r, at: date(21, 10)))  // samedi
    }

    @Test func overnightWindow() {
        // Vendredi uniquement, 22:00 → 07:00 : actif ven. soir ET sam. matin.
        let r = rule("22:00", "07:00", days: [.friday])
        #expect(engine.isActive(r, at: date(20, 23)))      // ven. 23h
        #expect(engine.isActive(r, at: date(21, 6, 59)))   // sam. 6h59
        #expect(!engine.isActive(r, at: date(21, 7)))      // sam. 7h
        #expect(!engine.isActive(r, at: date(21, 23)))     // sam. soir : pas coché
        #expect(!engine.isActive(r, at: date(20, 6)))      // ven. matin : vient de jeudi, pas coché
        #expect(engine.currentWindow(of: r, at: date(21, 2))?.end == date(21, 7))
    }

    @Test func equalStartEndMeansAllDay() {
        let r = rule("00:00", "00:00", days: [.monday])
        #expect(engine.isActive(r, at: date(16, 0)))
        #expect(engine.isActive(r, at: date(16, 23, 59)))
        #expect(!engine.isActive(r, at: date(17, 0)))
    }

    @Test func disabledOrNoDaysNeverActive() {
        #expect(!engine.isActive(rule("00:00", "00:00", enabled: false), at: date(16, 12)))
        #expect(!engine.isActive(rule("00:00", "00:00", days: []), at: date(16, 12)))
    }

    @Test func handlesDSTChange() {
        // Passage à l'heure d'hiver le 25/10/2026 à 3h → 2h.
        let r = rule("22:00", "07:00")
        let window = engine.currentWindow(of: r, at: date(25, 5, month: 10))
        #expect(window?.end == date(25, 7, month: 10))
    }

    @Test func nextStart() {
        let r = rule("09:00", "12:00", days: [.wednesday])
        #expect(engine.nextStart(of: r, after: date(16, 10)) == date(18, 9))
        #expect(engine.nextStart(of: r, after: date(18, 9)) == date(25, 9))
    }
}

@Suite struct BlockStateTests {
    @Test func unionsActiveRules() {
        let a = rule("09:00", "12:00", apps: ["com.slack"], domains: ["https://www.YouTube.com/"])
        let b = rule("10:00", "11:00", apps: ["com.discord"], domains: ["x.com"])
        let c = rule("14:00", "15:00", apps: ["com.other"], domains: ["netflix.com"])
        let state = engine.state(for: BloqusConfig(rules: [a, b, c]), at: date(16, 10, 30))

        #expect(state.activeRules.count == 2)
        #expect(state.blockedApps == ["com.slack", "com.discord"])
        #expect(state.blockedDomains == ["youtube.com", "x.com"])
        #expect(state.nextChange == date(16, 11))
        #expect(state.isURLBlocked("https://m.youtube.com/watch?v=1"))
        #expect(!state.isURLBlocked("https://netflix.com"))
    }

    @Test func pauseLiftsOnlyThatRule() {
        let a = rule("09:00", "12:00", apps: ["com.slack"], domains: ["youtube.com"])
        let b = rule("09:00", "12:00", domains: ["x.com"])
        var config = BloqusConfig(rules: [a, b])
        config.pause(ruleID: a.id, until: date(16, 10, 15))

        let during = engine.state(for: config, at: date(16, 10))
        #expect(during.blockedApps.isEmpty)
        #expect(during.blockedDomains == ["x.com"])
        #expect(during.activeRules.first { $0.rule.id == a.id }?.pausedUntil == date(16, 10, 15))
        #expect(during.nextChange == date(16, 10, 15))

        let after = engine.state(for: config, at: date(16, 10, 15))
        #expect(after.blockedDomains == ["youtube.com", "x.com"])
    }

    @Test func nothingActive() {
        let state = engine.state(for: BloqusConfig(rules: [rule("09:00", "10:00")]), at: date(16, 20))
        #expect(!state.isBlocking)
        #expect(state.nextChange == date(17, 9))
    }

    @Test func pruneRemovesExpiredAndOrphanPauses() {
        let a = rule("09:00", "12:00")
        var config = BloqusConfig(rules: [a])
        config.pauses = [
            Pause(ruleID: a.id, until: date(16, 9)),
            Pause(ruleID: UUID(), until: date(16, 23)),
        ]
        config.prunePauses(now: date(16, 10))
        #expect(config.pauses.isEmpty)
    }
}

@Suite struct MultiSlotTests {
    func slots(_ pairs: (String, String)...) -> [TimeSlot] {
        pairs.map { TimeSlot(start: TimeOfDay($0.0)!, end: TimeOfDay($0.1)!) }
    }

    @Test func severalSlotsInOneRule() {
        let r = Rule(name: "Semaine", days: Weekday.weekdays, slots: slots(("10:00", "12:00"), ("14:00", "18:00")))
        #expect(!engine.isActive(r, at: date(16, 9)))
        #expect(engine.isActive(r, at: date(16, 11)))
        #expect(!engine.isActive(r, at: date(16, 13)))   // pause de midi libre
        #expect(engine.isActive(r, at: date(16, 15)))
        #expect(!engine.isActive(r, at: date(21, 11)))   // samedi
        #expect(engine.currentWindow(of: r, at: date(16, 11))?.end == date(16, 12))
        #expect(engine.nextStart(of: r, after: date(16, 11)) == date(16, 14))
        #expect(engine.nextStart(of: r, after: date(20, 15)) == date(23, 10))  // ven. → lun.
    }

    @Test func adjacentAndOverlappingSlotsAreMerged() {
        let r = Rule(name: "x", days: Weekday.everyDay, slots: slots(("10:00", "12:00"), ("12:00", "14:00"), ("13:00", "15:00")))
        let window = engine.currentWindow(of: r, at: date(16, 11))
        #expect(window?.start == date(16, 10))
        #expect(window?.end == date(16, 15))
    }

    @Test func slotOrderDoesNotMatter() {
        let r = Rule(name: "x", days: Weekday.everyDay, slots: slots(("14:00", "18:00"), ("22:00", "02:00"), ("09:00", "10:00")))
        #expect(engine.isActive(r, at: date(17, 1)))
        #expect(engine.nextStart(of: r, after: date(16, 11)) == date(16, 14))
    }

    @Test func noSlotsNeverActive() {
        let r = Rule(name: "x", days: Weekday.everyDay, slots: [])
        #expect(!engine.isActive(r, at: date(16, 12)))
        #expect(engine.nextStart(of: r, after: date(16, 12)) == nil)
    }

    @Test func pauseEndsWithCurrentSlotOnly() throws {
        let r = Rule(name: "x", days: Weekday.everyDay, slots: slots(("10:00", "12:00"), ("14:00", "18:00")), apps: ["com.slack"])
        var config = BloqusConfig(rules: [r])
        let active = try #require(engine.state(for: config, at: date(16, 11)).activeRules.first)
        config.pause(active, minutes: nil, now: date(16, 11))     // « fin du créneau »
        #expect(config.pauses.first?.until == date(16, 12))
        #expect(engine.state(for: config, at: date(16, 15)).isAppBlocked(bundleID: "com.slack"))
    }

    @Test func legacySingleSlotFormatStillLoads() throws {
        let json = #"{ "rules": [ { "name": "x", "start": "09:00", "end": "10:00" } ] }"#
        let config = try ConfigStore.decoder.decode(BloqusConfig.self, from: Data(json.utf8))
        #expect(config.rules[0].slots == slots(("09:00", "10:00")))

        // Réécrit au nouveau format : `slots`, sans `start` / `end` au niveau de la règle.
        let data = try ConfigStore.encoder.encode(config)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let rule = try #require((object["rules"] as? [[String: Any]])?.first)
        #expect(rule["slots"] != nil)
        #expect(rule["start"] == nil && rule["end"] == nil)
    }
}
