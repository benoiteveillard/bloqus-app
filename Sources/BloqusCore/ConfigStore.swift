import Foundation

/// Lecture / écriture de la configuration JSON.
public struct ConfigStore: Sendable {
    public let url: URL

    public init(url: URL = ConfigStore.defaultURL) {
        self.url = url
    }

    /// `~/Library/Application Support/Bloqus/config.json`, ou `$BLOQUS_CONFIG` si défini.
    public static var defaultURL: URL {
        if let custom = ProcessInfo.processInfo.environment["BLOQUS_CONFIG"], !custom.isEmpty {
            return URL(fileURLWithPath: (custom as NSString).expandingTildeInPath)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Bloqus", isDirectory: true).appendingPathComponent("config.json")
    }

    public var exists: Bool { FileManager.default.fileExists(atPath: url.path) }

    /// Charge la config ; un fichier absent donne une config vide.
    public func load() throws -> BloqusConfig {
        guard exists else { return BloqusConfig() }
        let data = try Data(contentsOf: url)
        return try Self.decoder.decode(BloqusConfig.self, from: data)
    }

    /// Écrit la config de façon atomique (jamais de fichier à moitié écrit).
    public func save(_ config: BloqusConfig) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try Self.encoder.encode(config)
        try data.write(to: url, options: .atomic)
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}

extension BloqusConfig {
    /// Config d'exemple créée par `bloqusctl init`.
    public static var example: BloqusConfig {
        BloqusConfig(rules: [
            Rule(
                name: "Focus travail",
                days: Weekday.weekdays,
                start: TimeOfDay(hour: 9),
                end: TimeOfDay(hour: 12, minute: 30),
                apps: ["com.tinyspeck.slackmacgap"],
                domains: ["youtube.com", "x.com", "reddit.com"]
            ),
            Rule(
                name: "Soirée sans écran",
                days: Weekday.everyDay,
                start: TimeOfDay(hour: 22, minute: 30),
                end: TimeOfDay(hour: 7),
                domains: ["youtube.com", "netflix.com", "instagram.com"]
            ),
        ])
    }
}
