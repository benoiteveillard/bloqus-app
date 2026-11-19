import Foundation
import Testing
@testable import BloqusCore

/// Données d'exemple reprenant le format JSON de Jomo (pas de vraies données utilisateur).
enum JomoFixture {
    static let groupID = "4570C9E1-1B60-43A6-9361-470B22449F9F"

    static func desktop(apps: [String] = [], sites: [String] = [], excluded: [String] = [],
                        categories: [String]? = nil, keywords: [String] = []) -> [String: Any] {
        let policy: [String: Any] = categories.map { ["specific": ["categories": $0]] } ?? ["none": [:]]
        return ["contentByPlatform": ["desktop": [
            "appSelection": [
                "appsIncluded": apps.map { ["bundle_id": $0, "display_name": $0, "category": "other"] },
                "appsExcluded": [], "categoryPolicy": ["none": [:]],
            ],
            "websiteSelection": ["websitesIncluded": sites, "websitesExcluded": excluded, "categoryPolicy": policy],
            "keywordSelection": ["keywordsIncluded": keywords, "keywordsExcluded": [], "categoryPolicy": ["none": [:]]],
        ]]]
    }

    static func rule(id: String = UUID().uuidString, title: String, start: (Int, Int), end: (Int, Int),
                     days: [Int] = [1, 2, 3, 4, 5], content: [String: Any], linkedGroup: Bool = false,
                     type: String = "session") -> [String: Any] {
        var contents = content
        if linkedGroup { contents["linkedAppGroup"] = ["id": groupID, "title": "Diables 😈", "emoji": "🚫"] }
        return [
            "id": id, "title": title, "emoji": "💻",
            "ruleType": [type: ["_0": [:]]],
            "blockedContents": contents,
            "interval": [
                "start": ["hour": start.0, "minute": start.1],
                "end": ["hour": end.0, "minute": end.1],
                "recurrence": ["weekly": ["daysOfWeek": days]],
            ],
        ]
    }

    static var group: [String: Any] { [
        "id": groupID, "title": "Diables 😈", "emoji": "🚫",
        "blockedContents": desktop(apps: ["com.tinyspeck.slackmacgap", "com.hnc.Discord"], sites: ["linkedin.com"]),
    ] }

    static func data(_ object: Any) -> Data {
        try! JSONSerialization.data(withJSONObject: object)
    }
}

@Suite struct JomoImportTests {
    @Test func importsGroupsAndMergesSlotsOfIdenticalRules() throws {
        let groupContent = JomoFixture.desktop(apps: ["com.tinyspeck.slackmacgap", "com.hnc.Discord"], sites: ["linkedin.com"])
        let rules: [[String: Any]] = [
            JomoFixture.rule(title: "Bloquer LinkedIn", start: (14, 0), end: (15, 0), content: groupContent, linkedGroup: true),
            JomoFixture.rule(title: "Bloquer LinkedIn", start: (10, 15), end: (12, 0), content: groupContent, linkedGroup: true),
            JomoFixture.rule(title: "Bloquer LinkedIn", start: (15, 30), end: (17, 0), days: [1, 2, 3, 4, 5, 6, 7],
                             content: groupContent, linkedGroup: true),
        ]
        let plan = try JomoImporter.plan(rules: JomoFixture.data(rules), groups: JomoFixture.data([JomoFixture.group]))

        #expect(plan.groups.count == 1)
        #expect(plan.groups[0].id == UUID(uuidString: JomoFixture.groupID))
        #expect(plan.groups[0].name == "Diables 😈")
        #expect(plan.groups[0].apps == ["com.tinyspeck.slackmacgap", "com.hnc.Discord"])

        // Les 2 règles en semaine fusionnent ; celle de tous les jours reste à part.
        #expect(plan.rules.count == 2)
        let weekdays = try #require(plan.rules.first { $0.days == Weekday.weekdays })
        #expect(weekdays.slots.map(\.start.description) == ["10:15", "14:00"])
        #expect(weekdays.groupIDs == [plan.groups[0].id])
        #expect(weekdays.apps.isEmpty && weekdays.domains.isEmpty)   // contenu porté par le groupe
        #expect(plan.rules.contains { $0.days == Weekday.everyDay })
    }

    @Test func convertsCategoryMinusExceptions() throws {
        let rules = [JomoFixture.rule(title: "Bloquer les RS", start: (9, 0), end: (19, 0),
                                      content: JomoFixture.desktop(excluded: ["reddit.com", "linkedin.*"],
                                                                   categories: ["socialMedia"]))]
        let plan = try JomoImporter.plan(rules: JomoFixture.data(rules), groups: nil)
        let domains = try #require(plan.rules.first?.domains)
        #expect(domains.contains("instagram.com"))
        #expect(!domains.contains("reddit.com"))
        #expect(!domains.contains("linkedin.com"))
        #expect(plan.warnings.contains { $0.contains("catégorie") })
    }

    @Test func expandsTLDWildcardsAndWarnsOnUnsupported() throws {
        let rules = [
            JomoFixture.rule(title: "A", start: (9, 0), end: (10, 0),
                             content: JomoFixture.desktop(sites: ["discord.*"], keywords: ["foot"])),
            JomoFixture.rule(title: "B", start: (9, 0), end: (10, 0), content: JomoFixture.desktop(), type: "limit"),
        ]
        let plan = try JomoImporter.plan(rules: JomoFixture.data(rules), groups: nil)
        #expect(plan.rules.count == 1)
        #expect(plan.rules[0].domains.contains("discord.com") && plan.rules[0].domains.contains("discord.gg"))
        #expect(plan.warnings.contains { $0.contains("mots-clés") })
        #expect(plan.warnings.contains { $0.contains("« B »") })
    }

    @Test func overnightRuleKeepsItsSlot() throws {
        let rules = [JomoFixture.rule(title: "Nuit", start: (21, 0), end: (8, 0), content: JomoFixture.desktop(sites: ["linkedin.com"]))]
        let plan = try JomoImporter.plan(rules: JomoFixture.data(rules), groups: nil)
        #expect(plan.rules[0].slots == [TimeSlot(start: TimeOfDay(hour: 21), end: TimeOfDay(hour: 8))])
    }

    @Test func reimportDoesNotDuplicate() throws {
        let rules = [JomoFixture.rule(id: "3117E58D-83B5-4E79-AF7B-6A87671E39C9", title: "A", start: (9, 0), end: (10, 0),
                                      content: JomoFixture.desktop(sites: ["x.com"]))]
        let plan = try JomoImporter.plan(rules: JomoFixture.data(rules), groups: JomoFixture.data([JomoFixture.group]))
        var config = BloqusConfig()
        let first = plan.apply(to: &config, enableRules: false)
        #expect(first == .init(addedGroups: 1, addedRules: 1, skipped: 0))
        #expect(config.rules[0].isEnabled == false)

        let second = plan.apply(to: &config, enableRules: true)
        #expect(second == .init(addedGroups: 0, addedRules: 0, skipped: 2))
        #expect(config.rules.count == 1 && config.groups.count == 1)
    }

    @Test func invalidJSONIsAnError() {
        #expect(throws: ImportError.self) { try JomoImporter.plan(rules: Data("pas du json".utf8), groups: nil) }
    }
}

@Suite struct BloqusExportTests {
    @Test func roundTrip() throws {
        let group = BlockGroup(name: "Réseaux", apps: ["com.slack"], domains: ["x.com"])
        var r = rule("09:00", "12:00")
        r.groupIDs = [group.id]
        let config = BloqusConfig(rules: [r], groups: [group])

        let plan = try BloqusExport.plan(from: BloqusExport(config: config).encoded())
        #expect(plan.rules == [r])
        #expect(plan.groups == [group])
    }

    @Test func rejectsOtherFiles() {
        #expect(throws: ImportError.self) { try BloqusExport.plan(from: Data(#"{"rules": []}"#.utf8)) }
    }
}

@Suite struct StatsTests {
    @Test func aggregatesPerDay() {
        var log = StatsLog()
        log.addProtectedTime(3600, at: date(16, 10), calendar: paris)
        log.recordBlockedApp("com.slack", at: date(16, 10), calendar: paris)
        log.recordBlockedApp("com.slack", at: date(16, 11), calendar: paris)
        log.recordBlockedSite("youtube.com", at: date(17, 9), calendar: paris)
        log.recordUnlock(seconds: 900, at: date(17, 9), calendar: paris)

        #expect(log.day(date(16, 0), calendar: paris).blockedApps["com.slack"] == 2)
        #expect(log.day(date(16, 0), calendar: paris).protectedSeconds == 3600)

        let summary = log.summary(lastDays: 7, now: date(17, 12), calendar: paris)
        #expect(summary.perDay.count == 7)
        #expect(summary.perDay.last?.stats.unlocks == 1)
        #expect(summary.total.attempts == 3)
        #expect(summary.total.unlockedSeconds == 900)
        #expect(summary.topDistractions.first == .init(kind: .app, id: "com.slack", count: 2))
    }

    @Test func streakCountsCleanProtectedDays() {
        var log = StatsLog()
        for day in 13...16 { log.addProtectedTime(600, at: date(day, 10), calendar: paris) }
        log.recordUnlock(seconds: 300, at: date(13, 11), calendar: paris)   // le 13 casse la série

        // Le 17 n'a pas encore de temps protégé : on compte 14, 15, 16.
        #expect(log.streakWithoutUnlock(now: date(17, 8), calendar: paris) == 3)

        log.addProtectedTime(60, at: date(17, 9), calendar: paris)
        #expect(log.streakWithoutUnlock(now: date(17, 10), calendar: paris) == 4)

        log.recordUnlock(seconds: 60, at: date(17, 10), calendar: paris)
        #expect(log.streakWithoutUnlock(now: date(17, 11), calendar: paris) == 0)
    }

    @Test func pruneDropsOldDays() {
        var log = StatsLog()
        log.addProtectedTime(60, at: date(1, 10, month: 1), calendar: paris)
        log.addProtectedTime(60, at: date(16, 10), calendar: paris)
        // 100 jours après le 16/11/2026 : le 01/01/2026 a plus de 400 jours, le 16/11 non.
        log.prune(now: date(16, 12).addingTimeInterval(100 * 86400), calendar: paris)
        #expect(Array(log.days.keys) == ["2026-11-16"])
    }

    @Test func storeRoundTrip() throws {
        let store = StatsStore(url: FileManager.default.temporaryDirectory.appendingPathComponent("bloqus-stats-\(UUID()).json"))
        #expect(store.load() == StatsLog())
        var log = StatsLog()
        log.recordBlockedSite("x.com", at: date(16, 10), calendar: paris)
        try store.save(log)
        #expect(store.load() == log)
    }
}
