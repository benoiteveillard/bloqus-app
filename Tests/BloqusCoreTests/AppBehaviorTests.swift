import Foundation
import Testing
@testable import BloqusCore

@Suite struct AppBehaviorTests {
    @Test func pauseIsCappedAtWindowEnd() throws {
        let r = rule("09:00", "10:00")
        var config = BloqusConfig(rules: [r])
        let now = date(16, 9, 50)
        let active = try #require(engine.state(for: config, at: now).activeRules.first)

        config.pause(active, minutes: 30, now: now)
        #expect(config.pauses.first?.until == date(16, 10))      // plafonné à la fin du créneau

        config.pause(active, minutes: 5, now: now)
        #expect(config.pauses.count == 1)                          // remplace, n'empile pas
        #expect(config.pauses.first?.until == date(16, 9, 55))

        config.pause(active, minutes: nil, now: now)
        #expect(config.pauses.first?.until == date(16, 10))      // « fin du créneau »
    }

    @Test func activeUnpausedRuleIsLocked() {
        let r = rule("09:00", "10:00")
        var config = BloqusConfig(rules: [r])
        #expect(engine.state(for: config, at: date(16, 9, 30)).isLocked(ruleID: r.id))
        #expect(!engine.state(for: config, at: date(16, 11)).isLocked(ruleID: r.id))

        config.pause(ruleID: r.id, until: date(16, 9, 45))
        #expect(!engine.state(for: config, at: date(16, 9, 30)).isLocked(ruleID: r.id))
    }

    @Test func blockingRuleLookup() {
        let a = rule("09:00", "10:00", apps: ["com.slack"], domains: ["youtube.com"])
        let state = engine.state(for: BloqusConfig(rules: [a]), at: date(16, 9, 30))
        #expect(state.blockingRule(forURL: "https://m.youtube.com/x")?.rule.id == a.id)
        #expect(state.blockingRule(forURL: "https://github.com") == nil)
        #expect(state.blockingRule(forURL: "file:///Users/x/blocked.html?site=youtube.com") == nil)
        #expect(state.blockingRule(forApp: "com.slack")?.rule.id == a.id)
    }

    @Test func protectedAppsAreNeverBlocked() {
        let a = rule("00:00", "00:00", apps: ["com.apple.finder", "com.slack"])
        let state = engine.state(for: BloqusConfig(rules: [a]), at: date(16, 12))
        #expect(state.blockedApps == ["com.slack"])
    }

    @Test func pasteHeuristic() {
        #expect(UnlockChallenge.isPlausiblyTyped(previous: "Je ch", new: "Je cho"))
        #expect(UnlockChallenge.isPlausiblyTyped(previous: "Je cho", new: "Je c"))   // effacer est permis
        #expect(!UnlockChallenge.isPlausiblyTyped(previous: "", new: "Je choisis consciemment"))
    }

    @Test func presetsAreValidDomains() {
        for preset in DomainPreset.all {
            for domain in preset.domains {
                #expect(Domain.normalize(domain) == domain, "\(preset.name) : \(domain)")
            }
        }
    }
}

@Suite struct GroupTests {
    let social = BlockGroup(name: "Réseaux sociaux", apps: ["com.discord", "com.slack"], domains: ["linkedin.com"])

    @Test func ruleBlocksItsGroupsPlusOwnItems() {
        var r = rule("09:00", "12:00", apps: ["com.mail"], domains: ["youtube.com"])
        r.groupIDs = [social.id]
        let state = engine.state(for: BloqusConfig(rules: [r], groups: [social]), at: date(16, 10))
        #expect(state.blockedApps == ["com.discord", "com.slack", "com.mail"])
        #expect(state.blockedDomains == ["linkedin.com", "youtube.com"])
        #expect(state.blockingRule(forURL: "https://www.linkedin.com/feed")?.rule.id == r.id)
        #expect(state.blockingRule(forApp: "com.discord")?.rule.id == r.id)
    }

    @Test func sameGroupAtSeveralTimes() {
        var morning = rule("09:00", "12:00", domains: [])
        var afternoon = rule("14:00", "18:00", domains: [])
        morning.groupIDs = [social.id]
        afternoon.groupIDs = [social.id]
        let config = BloqusConfig(rules: [morning, afternoon], groups: [social])
        #expect(engine.state(for: config, at: date(16, 10)).isAppBlocked(bundleID: "com.slack"))
        #expect(!engine.state(for: config, at: date(16, 13)).isAppBlocked(bundleID: "com.slack"))
        #expect(engine.state(for: config, at: date(16, 15)).isAppBlocked(bundleID: "com.slack"))
    }

    @Test func groupLockedOnlyWhileUsedByUnpausedActiveRule() {
        var r = rule("09:00", "12:00", domains: [])
        r.groupIDs = [social.id]
        var config = BloqusConfig(rules: [r], groups: [social])
        #expect(engine.state(for: config, at: date(16, 10)).isLocked(groupID: social.id))
        #expect(!engine.state(for: config, at: date(16, 13)).isLocked(groupID: social.id))
        config.pause(ruleID: r.id, until: date(16, 11))
        #expect(!engine.state(for: config, at: date(16, 10)).isLocked(groupID: social.id))
    }

    @Test func deletingGroupRemovesReferences() {
        var r = rule("09:00", "12:00", domains: [])
        r.groupIDs = [social.id]
        var config = BloqusConfig(rules: [r], groups: [social])
        config.deleteGroup(id: social.id)
        #expect(config.groups.isEmpty)
        #expect(config.rules[0].groupIDs.isEmpty)
    }

    @Test func missingGroupIsIgnored() {
        var r = rule("09:00", "12:00", domains: [])
        r.groupIDs = [UUID()]
        let state = engine.state(for: BloqusConfig(rules: [r]), at: date(16, 10))
        #expect(!state.isBlocking)
    }

    @Test func groupsRoundTripAndOldFilesStillLoad() throws {
        let old = #"{ "rules": [ { "name": "x", "start": "09:00", "end": "10:00" } ] }"#
        let decoded = try ConfigStore.decoder.decode(BloqusConfig.self, from: Data(old.utf8))
        #expect(decoded.groups.isEmpty)
        #expect(decoded.rules[0].groupIDs.isEmpty)

        var r = rule("09:00", "12:00")
        r.groupIDs = [social.id]
        let config = BloqusConfig(rules: [r], groups: [social])
        let data = try ConfigStore.encoder.encode(config)
        #expect(try ConfigStore.decoder.decode(BloqusConfig.self, from: data) == config)
    }
}

@Suite struct ImmediateBlockTests {
    @Test func warnsOnlyWhenTheEditedRuleWouldBlockNow() {
        var edited = rule("15:00", "18:00")
        let config = BloqusConfig(rules: [edited])
        // Modifiée pour commencer à 15:00 alors qu'il est 15:24 : blocage immédiat jusqu'à 18:00.
        #expect(engine.immediateBlock(of: edited, in: config, at: date(16, 15, 24))?.end == date(16, 18))

        // Créneau à venir (15:25) : pas de blocage immédiat.
        edited.slots = [TimeSlot(start: TimeOfDay(hour: 15, minute: 25), end: TimeOfDay(hour: 18))]
        #expect(engine.immediateBlock(of: edited, in: config, at: date(16, 15, 24)) == nil)

        // Désactivée : jamais.
        var disabled = rule("15:00", "18:00")
        disabled.isEnabled = false
        #expect(engine.immediateBlock(of: disabled, in: config, at: date(16, 15, 24)) == nil)
    }

    @Test func pausedRuleDoesNotWarn() {
        let r = rule("15:00", "18:00")
        var config = BloqusConfig(rules: [r])
        config.pause(ruleID: r.id, until: date(16, 16))
        #expect(engine.immediateBlock(of: r, in: config, at: date(16, 15, 30)) == nil)
        #expect(engine.immediateBlock(of: r, in: config, at: date(16, 16, 30)) != nil)
    }
}
