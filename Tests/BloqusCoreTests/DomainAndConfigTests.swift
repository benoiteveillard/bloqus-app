import Foundation
import Testing
@testable import BloqusCore

@Suite struct DomainTests {
    @Test(arguments: [
        ("youtube.com", "youtube.com"),
        ("  YouTube.COM ", "youtube.com"),
        ("https://www.youtube.com/watch?v=abc", "youtube.com"),
        ("*.reddit.com", "reddit.com"),
        ("m.youtube.com", "m.youtube.com"),
        ("localhost:8080", nil),
        ("example.com:443/path", "example.com"),
        ("pas un domaine", nil),
        ("youtube", nil),
        ("", nil),
    ] as [(String, String?)])
    func normalize(input: String, expected: String?) {
        #expect(Domain.normalize(input) == expected)
    }

    @Test func matchesSubdomainsOnly() {
        let blocked: Set<String> = ["youtube.com"]
        #expect(Domain.isBlocked(host: "youtube.com", by: blocked))
        #expect(Domain.isBlocked(host: "www.youtube.com", by: blocked))
        #expect(Domain.isBlocked(host: "music.m.youtube.com", by: blocked))
        #expect(!Domain.isBlocked(host: "notyoutube.com", by: blocked))
        #expect(!Domain.isBlocked(host: "youtube.com.evil.net", by: blocked))
    }

    @Test func extractsHost() {
        #expect(Domain.host(ofURL: "https://M.YouTube.com/x?y=1") == "m.youtube.com")
        #expect(Domain.host(ofURL: "chrome://newtab/") == "newtab")
        #expect(Domain.host(ofURL: "about:blank") == nil)
    }
}

@Suite struct UnlockTests {
    let phrase = "Je choisis consciemment de débloquer"

    @Test func acceptsExactPhraseLeniently() {
        #expect(UnlockChallenge.isSatisfied(typed: "je choisis  consciemment de débloquer ", phrase: phrase))
        #expect(UnlockChallenge.isSatisfied(typed: "L’heure", phrase: "l'heure"))
    }

    @Test func rejectsTyposAndEmpty() {
        #expect(!UnlockChallenge.isSatisfied(typed: "je choisis consciemment de debloquer", phrase: phrase))
        #expect(!UnlockChallenge.isSatisfied(typed: "", phrase: ""))
    }
}

@Suite struct ConfigStoreTests {
    func tempStore() -> ConfigStore {
        ConfigStore(url: FileManager.default.temporaryDirectory
            .appendingPathComponent("bloqus-tests-\(UUID().uuidString)")
            .appendingPathComponent("config.json"))
    }

    @Test func missingFileGivesEmptyConfig() throws {
        let config = try tempStore().load()
        #expect(config.rules.isEmpty)
        #expect(config.unlockPhrase == BloqusConfig.defaultUnlockPhrase)
    }

    @Test func roundTrip() throws {
        let store = tempStore()
        var config = BloqusConfig.example
        config.pause(ruleID: config.rules[0].id, until: Date(timeIntervalSince1970: 1_800_000_000))
        try store.save(config)
        #expect(try store.load() == config)
    }

    @Test func tolerantDecodingOfHandEditedFile() throws {
        let store = tempStore()
        try FileManager.default.createDirectory(at: store.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{ "rules": [ { "name": "Soir", "start": "22:00", "end": "07:00", "domains": ["x.com"] } ] }"#.utf8)
            .write(to: store.url)

        let config = try store.load()
        #expect(config.rules.count == 1)
        #expect(config.rules[0].isEnabled)
        #expect(config.rules[0].days == Weekday.everyDay)
        #expect(config.rules[0].apps.isEmpty)
        #expect(config.unlockPhrase == BloqusConfig.defaultUnlockPhrase)
    }

    @Test func invalidTimeIsAnError() throws {
        let store = tempStore()
        try FileManager.default.createDirectory(at: store.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{ "rules": [ { "name": "x", "start": "25:00", "end": "07:00" } ] }"#.utf8).write(to: store.url)
        #expect(throws: DecodingError.self) { try store.load() }
    }
}

@Suite struct UnlockSettingsTests {
    @Test func progressiveWait() {
        let s = UnlockSettings(method: .wait, waitSeconds: 5, progressive: true)
        #expect(s.waitDuration(unlocksToday: 0) == 5)
        #expect(s.waitDuration(unlocksToday: 1) == 10)
        #expect(s.waitDuration(unlocksToday: 2) == 15)
        #expect(s.waitDuration(unlocksToday: 500) == UnlockSettings.maxWaitSeconds)
    }

    @Test func fixedWaitAndPhraseOnly() {
        #expect(UnlockSettings(method: .both, waitSeconds: 30, progressive: false).waitDuration(unlocksToday: 4) == 30)
        #expect(UnlockSettings(method: .phrase, waitSeconds: 30).waitDuration(unlocksToday: 4) == 0)
        #expect(UnlockMethod.both.requiresPhrase && UnlockMethod.both.requiresWait)
        #expect(!UnlockMethod.wait.requiresPhrase)
    }

    @Test func oldConfigsDefaultToPhrase() throws {
        let config = try ConfigStore.decoder.decode(BloqusConfig.self, from: Data(#"{ "rules": [] }"#.utf8))
        #expect(config.unlock == UnlockSettings())
        #expect(config.unlock.method == .phrase)

        let odd = try ConfigStore.decoder.decode(BloqusConfig.self,
            from: Data(#"{ "unlock": { "method": "inconnu", "waitSeconds": 0 } }"#.utf8))
        #expect(odd.unlock.method == .phrase)
        #expect(odd.unlock.waitSeconds == 1)
    }

    @Test func roundTrip() throws {
        var config = BloqusConfig()
        config.unlock = UnlockSettings(method: .both, waitSeconds: 30, progressive: false)
        let data = try ConfigStore.encoder.encode(config)
        #expect(try ConfigStore.decoder.decode(BloqusConfig.self, from: data) == config)
    }
}
