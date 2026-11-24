import Foundation

/// Ce qu'un import propose d'ajouter, avec les points d'attention à montrer avant de confirmer.
public struct ImportPlan: Equatable, Sendable {
    public var source: String
    public var groups: [BlockGroup]
    public var rules: [Rule]
    public var warnings: [String]

    public init(source: String, groups: [BlockGroup] = [], rules: [Rule] = [], warnings: [String] = []) {
        self.source = source
        self.groups = groups
        self.rules = rules
        self.warnings = warnings
    }

    public var isEmpty: Bool { groups.isEmpty && rules.isEmpty }

    /// Éléments absents de la config (même identifiant) : réimporter ne crée pas de doublons.
    public func newItems(comparedTo config: BloqusConfig) -> (groups: [BlockGroup], rules: [Rule]) {
        let groupIDs = Set(config.groups.map(\.id))
        let ruleIDs = Set(config.rules.map(\.id))
        return (groups.filter { !groupIDs.contains($0.id) }, rules.filter { !ruleIDs.contains($0.id) })
    }

    public struct Result: Equatable, Sendable {
        public let addedGroups: Int
        public let addedRules: Int
        public let skipped: Int

        public init(addedGroups: Int, addedRules: Int, skipped: Int) {
            self.addedGroups = addedGroups
            self.addedRules = addedRules
            self.skipped = skipped
        }
    }

    /// Ajoute les nouveaux éléments à la config.
    @discardableResult
    public func apply(to config: inout BloqusConfig, enableRules: Bool) -> Result {
        let new = newItems(comparedTo: config)
        config.groups += new.groups
        config.rules += new.rules.map { rule in
            var rule = rule
            rule.isEnabled = enableRules
            return rule
        }
        let skipped = (groups.count - new.groups.count) + (rules.count - new.rules.count)
        return Result(addedGroups: new.groups.count, addedRules: new.rules.count, skipped: skipped)
    }
}

public enum ImportError: LocalizedError, Equatable {
    case notFound(String)
    case unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .notFound(let message), .unreadable(let message): message
        }
    }
}

// MARK: - Export / import au format Bloqus

/// Fichier d'échange Bloqus (sauvegarde, partage, migration d'un Mac à l'autre).
public struct BloqusExport: Codable, Equatable, Sendable {
    public var format: String = "bloqus"
    public var version: Int = 1
    public var exportedAt: Date
    public var groups: [BlockGroup]
    public var rules: [Rule]

    public init(config: BloqusConfig, exportedAt: Date = Date()) {
        self.exportedAt = exportedAt
        self.groups = config.groups
        self.rules = config.rules
    }

    public func encoded() throws -> Data {
        try ConfigStore.encoder.encode(self)
    }

    public static func plan(from data: Data) throws -> ImportPlan {
        let file: BloqusExport
        do {
            file = try ConfigStore.decoder.decode(BloqusExport.self, from: data)
        } catch {
            throw ImportError.unreadable(String(localized: "Ce fichier n'est pas un export Bloqus valide."))
        }
        guard file.format == "bloqus" else {
            throw ImportError.unreadable(String(localized: "Ce fichier n'est pas un export Bloqus."))
        }
        return ImportPlan(source: String(localized: "Fichier Bloqus"), groups: file.groups, rules: file.rules)
    }
}

// MARK: - Jomo

/// Lit les règles et groupes de Jomo (fichiers JSON locaux de l'app Mac).
public enum JomoImporter {
    public static let sourceName = "Jomo"

    /// Dossiers où Jomo range ses données (versions successives : rules, rules_v2…).
    static var rulesDirectory: URL {
        home("Library/Group Containers/group.com.jomo.Jomo/Mems/rules")
    }

    static var groupsDirectories: [URL] {
        [home("Library/Containers/com.jomo.Jomo/Data/Documents/Mems/appGroups"),
         home("Library/Group Containers/group.com.jomo.Jomo/Mems/appGroups")]
    }

    public static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: rulesDirectory.path)
            || FileManager.default.fileExists(atPath: "/Applications/Jomo.app")
    }

    /// Lit les fichiers Jomo du Mac et prépare l'import.
    public static func planFromDisk() throws -> ImportPlan {
        guard let rulesFile = latestFile(prefix: "rules", in: [rulesDirectory]) else {
            throw ImportError.notFound(String(localized: "Aucune règle Jomo trouvée sur ce Mac."))
        }
        let rulesData: Data
        do {
            rulesData = try Data(contentsOf: rulesFile)
        } catch {
            throw ImportError.unreadable(
                String(localized: "Impossible de lire les données de Jomo. Si macOS a demandé l'accès aux données d'autres apps, autorisez Bloqus puis réessayez."))
        }
        let groupsData = latestFile(prefix: "appGroups", in: groupsDirectories).flatMap { try? Data(contentsOf: $0) }
        return try plan(rules: rulesData, groups: groupsData)
    }

    /// Convertit le JSON de Jomo en plan d'import Bloqus.
    public static func plan(rules rulesData: Data, groups groupsData: Data?) throws -> ImportPlan {
        guard let rawRules = try? JSONSerialization.jsonObject(with: rulesData) as? [[String: Any]] else {
            throw ImportError.unreadable(String(localized: "Format de règles Jomo inattendu."))
        }
        let rawGroups = groupsData.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] } ?? []
        var warnings: [String] = []

        // Groupes
        var groups: [BlockGroup] = []
        for raw in rawGroups {
            let name = (raw["title"] as? String).map(clean) ?? String(localized: "Groupe Jomo")
            let content = parseContent(raw["blockedContents"], owner: String(localized: "Groupe « \(name) »"), warnings: &warnings)
            groups.append(BlockGroup(id: uuid(raw["id"]), name: name, apps: content.apps, domains: content.domains))
        }
        let groupsByID = Dictionary(groups.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        // Règles (une règle Jomo = un créneau)
        struct Draft {
            var id: UUID
            var name: String
            var days: Set<Weekday>
            var slots: [TimeSlot]
            var apps: [String]
            var domains: [String]
            var groupIDs: [UUID]
        }
        var drafts: [Draft] = []

        for raw in rawRules {
            let name = (raw["title"] as? String).map(clean) ?? String(localized: "Règle Jomo")
            let type = (raw["ruleType"] as? [String: Any])?.keys.first ?? "session"
            guard type == "session" else {
                warnings.append(String(localized: "« \(name) » : type de règle Jomo « \(type) » non pris en charge, ignorée."))
                continue
            }
            guard let schedule = parseSchedule(raw["interval"]) else {
                warnings.append(String(localized: "« \(name) » : horaires non reconnus, ignorée."))
                continue
            }

            let contents = raw["blockedContents"] as? [String: Any]
            var content = parseContent(contents, owner: "« \(name) »", warnings: &warnings)
            var groupIDs: [UUID] = []
            if let linked = contents?["linkedAppGroup"] as? [String: Any],
               let group = groupsByID[uuid(linked["id"])] {
                groupIDs = [group.id]
                // Jomo recopie le contenu du groupe dans la règle : on ne garde que le surplus.
                content.apps.removeAll(where: group.apps.contains)
                content.domains.removeAll(where: group.domains.contains)
            }

            drafts.append(Draft(id: uuid(raw["id"]), name: name, days: schedule.days, slots: [schedule.slot],
                                apps: content.apps, domains: content.domains, groupIDs: groupIDs))
        }

        // Fusion : mêmes nom, jours et contenu → une seule règle à plusieurs créneaux.
        var merged: [Draft] = []
        for draft in drafts {
            if let i = merged.firstIndex(where: {
                $0.name == draft.name && $0.days == draft.days && $0.groupIDs == draft.groupIDs
                    && Set($0.apps) == Set(draft.apps) && Set($0.domains) == Set(draft.domains)
            }) {
                for slot in draft.slots where !merged[i].slots.contains(slot) {
                    merged[i].slots.append(slot)
                }
            } else {
                merged.append(draft)
            }
        }

        let rules = merged.map { d in
            Rule(id: d.id, name: d.name, days: d.days, slots: d.slots.sorted { $0.start < $1.start },
                 apps: d.apps, domains: d.domains, groupIDs: d.groupIDs)
        }
        return ImportPlan(source: sourceName, groups: groups, rules: rules, warnings: warnings)
    }

    // MARK: Analyse

    /// Catégories de sites Jomo → listes Bloqus équivalentes (approximation).
    static let categoryPresets: [String: [String]] = [
        "socialMedia": ["social"],
        "socialNetworking": ["social"],
        "news": ["news"],
        "entertainment": ["streaming", "youtube"],
        "streaming": ["streaming"],
        "video": ["youtube", "streaming"],
        "shopping": ["shopping"],
    ]

    private struct Content {
        var apps: [String] = []
        var domains: [String] = []
    }

    private static func parseContent(_ raw: Any?, owner: String, warnings: inout [String]) -> Content {
        let desktop = ((raw as? [String: Any])?["contentByPlatform"] as? [String: Any])?["desktop"] as? [String: Any]
        guard let desktop else { return Content() }
        var content = Content()

        // Apps
        let appSelection = desktop["appSelection"] as? [String: Any]
        for app in appSelection?["appsIncluded"] as? [[String: Any]] ?? [] {
            if let id = app["bundle_id"] as? String, !content.apps.contains(id) {
                content.apps.append(id)
            }
        }
        if categories(in: appSelection?["categoryPolicy"]) != nil {
            warnings.append(String(localized: "\(owner) : les catégories d'apps Jomo ne sont pas importées, ajoutez les apps à la main."))
        }

        // Sites
        let siteSelection = desktop["websiteSelection"] as? [String: Any]
        for site in siteSelection?["websitesIncluded"] as? [String] ?? [] {
            for domain in expand(site) where !content.domains.contains(domain) {
                content.domains.append(domain)
            }
        }
        if let cats = categories(in: siteSelection?["categoryPolicy"]) {
            let excluded = siteSelection?["websitesExcluded"] as? [String] ?? []
            var unknown: [String] = []
            for category in cats {
                guard let presetIDs = categoryPresets[category] else {
                    unknown.append(category)
                    continue
                }
                let presetDomains = DomainPreset.all.filter { presetIDs.contains($0.id) }.flatMap(\.domains)
                for domain in presetDomains where !isExcluded(domain, by: excluded) && !content.domains.contains(domain) {
                    content.domains.append(domain)
                }
            }
            warnings.append(excluded.isEmpty
                ? String(localized: "\(owner) : catégorie Jomo convertie en liste de sites Bloqus (à vérifier).")
                : String(localized: "\(owner) : catégorie Jomo convertie en liste de sites Bloqus (à vérifier), \(excluded.count) exception(s) retirée(s)."))
            if !unknown.isEmpty {
                warnings.append(String(localized: "\(owner) : catégorie(s) inconnue(s) ignorée(s) : \(unknown.joined(separator: ", "))."))
            }
        }

        let keywords = (desktop["keywordSelection"] as? [String: Any])?["keywordsIncluded"] as? [String] ?? []
        if !keywords.isEmpty {
            warnings.append(String(localized: "\(owner) : le blocage par mots-clés n'existe pas dans Bloqus (\(keywords.count) ignoré(s))."))
        }
        return content
    }

    /// `{"specific": {"categories": [...]}}` → catégories ; `{"none": {}}` → nil ; `{"all": {}}` → toutes.
    private static func categories(in policy: Any?) -> [String]? {
        guard let policy = policy as? [String: Any] else { return nil }
        if let specific = policy["specific"] as? [String: Any] {
            let list = specific["categories"] as? [String] ?? []
            return list.isEmpty ? nil : list
        }
        if policy["all"] != nil { return Array(categoryPresets.keys).sorted() }
        return nil
    }

    private static func parseSchedule(_ raw: Any?) -> (days: Set<Weekday>, slot: TimeSlot)? {
        guard let interval = raw as? [String: Any],
              let start = time(interval["start"]), let end = time(interval["end"])
        else { return nil }
        let recurrence = interval["recurrence"] as? [String: Any]
        var days = Weekday.everyDay
        if let weekly = recurrence?["weekly"] as? [String: Any] {
            // Jomo : 1 = lundi … 7 = dimanche, comme Bloqus.
            days = Set((weekly["daysOfWeek"] as? [Int] ?? []).compactMap(Weekday.init(rawValue:)))
        }
        return days.isEmpty ? nil : (days, TimeSlot(start: start, end: end))
    }

    private static func time(_ raw: Any?) -> TimeOfDay? {
        guard let dict = raw as? [String: Any], let hour = dict["hour"] as? Int,
              (0..<24).contains(hour)
        else { return nil }
        let minute = dict["minute"] as? Int ?? 0
        guard (0..<60).contains(minute) else { return nil }
        return TimeOfDay(hour: hour, minute: minute)
    }

    /// "discord.*" (toutes extensions) → extensions courantes ; sinon domaine normalisé.
    private static func expand(_ site: String) -> [String] {
        if site.hasSuffix(".*") {
            let base = String(site.dropLast(2))
            return ["com", "fr", "net", "org", "gg", "io"].compactMap { Domain.normalize("\(base).\($0)") }
        }
        return Domain.normalize(site).map { [$0] } ?? []
    }

    private static func isExcluded(_ domain: String, by excluded: [String]) -> Bool {
        excluded.contains { pattern in
            if pattern.hasSuffix(".*") {
                let base = pattern.dropLast(2).lowercased()
                return domain.hasPrefix(base + ".") || domain.contains("." + base + ".")
            }
            guard let normalized = Domain.normalize(pattern) else { return false }
            return Domain.isBlocked(host: domain, by: [normalized])
        }
    }

    private static func clean(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? String(localized: "Sans nom") : trimmed
    }

    private static func uuid(_ raw: Any?) -> UUID {
        (raw as? String).flatMap(UUID.init(uuidString:)) ?? UUID()
    }

    private static func home(_ path: String) -> URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(path)
    }

    /// Fichier le plus récent parmi "rules", "rules_v2", "rules_v3"…
    private static func latestFile(prefix: String, in directories: [URL]) -> URL? {
        var best: (version: Int, url: URL)?
        for directory in directories {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
            for name in names {
                let version: Int
                if name == prefix {
                    version = 1
                } else if name.hasPrefix(prefix + "_v"), let v = Int(name.dropFirst(prefix.count + 2)) {
                    version = v
                } else {
                    continue
                }
                if version > (best?.version ?? 0) { best = (version, directory.appendingPathComponent(name)) }
            }
        }
        return best?.url
    }
}
