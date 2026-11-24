import AppKit
import BloqusCore
import Observation

/// Cœur de l'app : tient la config, recalcule l'état chaque seconde
/// et pilote les bloqueurs (apps + navigateurs).
@MainActor @Observable
final class BlockController {
    static let shared = BlockController()

    private(set) var config: BloqusConfig
    private(set) var state: BlockState
    private(set) var loadError: String?
    private(set) var saveError: String?
    /// État de surveillance par navigateur (bundle id).
    private(set) var browserStatuses: [String: BrowserBlocker.Status] = [:]
    private(set) var stats: StatsLog
    /// Modifications de règles pas encore enregistrées (en mémoire seulement) :
    /// une règle n'est appliquée qu'à l'enregistrement, jamais pendant la saisie.
    private(set) var ruleDrafts: [UUID: Rule] = [:]

    @ObservationIgnored let store = ConfigStore()
    @ObservationIgnored let engine = ScheduleEngine()
    @ObservationIgnored private let appBlocker = AppBlocker()
    @ObservationIgnored private let browserBlocker = BrowserBlocker()
    /// Passé à vrai une fois l'épreuve de sortie réussie (voir AppDelegate.applicationShouldTerminate).
    @ObservationIgnored private(set) var quitAuthorized = false
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var fileDate: Date?
    @ObservationIgnored private var started = false
    @ObservationIgnored let statsStore = StatsStore()
    @ObservationIgnored private var lastTick = Date()
    @ObservationIgnored private var lastStatsSave = Date()
    @ObservationIgnored private var statsDirty = false

    private init() {
        var config = BloqusConfig()
        do {
            config = try store.load()
        } catch {
            loadError = String(localized: "Config illisible : \(error.localizedDescription)")
        }
        self.config = config
        self.state = engine.state(for: config, at: Date())
        var stats = StatsStore().load()
        stats.prune(now: Date())
        self.stats = stats
        self.fileDate = Self.modificationDate(of: store.url)
    }

    func start() {
        guard !started else { return }
        started = true

        BlockedPage.install()
        Notifier.requestAuthorization()

        appBlocker.stateProvider = { [weak self] in self?.state }
        appBlocker.onBlocked = { [weak self] bundleID, appName, rule in
            Notifier.notifyBlocked(name: appName, rule: rule)
            self?.recordStats { $0.recordBlockedApp(bundleID, at: Date()) }
        }
        appBlocker.start()

        browserBlocker.onRedirect = { [weak self] host in
            self?.recordStats { $0.recordBlockedSite(host, at: Date()) }
        }
        browserBlocker.onStatus = { [weak self] statuses in
            guard let self, self.browserStatuses != statuses else { return }
            self.browserStatuses = statuses
        }

        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common) // continue à tourner quand le menu est ouvert
        self.timer = timer

        refresh(forceSweep: true)
    }

    // MARK: - Boucle

    private func tick() {
        // Temps protégé : écart réel depuis le tick précédent, plafonné
        // (une mise en veille ne doit pas compter comme du temps protégé).
        let now = Date()
        let elapsed = Int(min(max(now.timeIntervalSince(lastTick), 0), 5).rounded())
        lastTick = now
        if state.isBlocking {
            recordStats { $0.addProtectedTime(elapsed, at: now) }
        }
        if statsDirty, now.timeIntervalSince(lastStatsSave) > 30 {
            saveStats()
        }

        reloadIfChangedOnDisk()
        var pruned = config
        pruned.prunePauses(now: Date())
        if pruned != config {
            config = pruned
            persist()
        }
        refresh(forceSweep: false)
    }

    /// Recalcule l'état et l'applique.
    private func refresh(forceSweep: Bool) {
        let previous = state
        state = engine.state(for: config, at: Date())
        if !ruleDrafts.isEmpty { pruneDrafts() }

        let appsChanged = state.blockedApps != previous.blockedApps
        if forceSweep || appsChanged {
            appBlocker.sweep()
        }
        browserBlocker.enforce(state, blockPage: BlockedPage.url)
    }

    // MARK: - Actions

    func rule(id: UUID) -> Rule? {
        config.rules.first { $0.id == id }
    }

    func isLocked(_ ruleID: UUID) -> Bool {
        state.isLocked(ruleID: ruleID)
    }

    @discardableResult
    func addRule() -> UUID {
        let rule = Rule(
            name: String(localized: "Nouvelle règle"),
            isEnabled: false, // désactivée tant qu'elle n'est pas configurée
            days: Weekday.weekdays,
            start: TimeOfDay(hour: 9),
            end: TimeOfDay(hour: 12)
        )
        mutate { $0.rules.append(rule) }
        return rule.id
    }

    func duplicateRule(_ id: UUID) -> UUID? {
        guard var copy = rule(id: id) else { return nil }
        copy.id = UUID()
        copy.name = String(localized: "\(copy.name) (copie)")
        copy.isEnabled = false
        mutate { $0.rules.append(copy) }
        return copy.id
    }

    // MARK: Brouillons de règles

    /// Version affichée dans l'éditeur : le brouillon s'il existe, sinon la règle enregistrée.
    func draft(for id: UUID) -> Rule? {
        ruleDrafts[id] ?? rule(id: id)
    }

    func hasDraft(_ id: UUID) -> Bool {
        ruleDrafts[id] != nil
    }

    func setDraft(_ draft: Rule) {
        guard !isLocked(draft.id) else { return }
        ruleDrafts[draft.id] = draft == rule(id: draft.id) ? nil : draft
    }

    func discardDraft(_ id: UUID) {
        ruleDrafts[id] = nil
    }

    /// Plage pendant laquelle le brouillon bloquerait dès son enregistrement (pour prévenir avant).
    func immediateBlockIfSaved(_ id: UUID) -> DateInterval? {
        guard let draft = ruleDrafts[id] else { return nil }
        return engine.immediateBlock(of: draft, in: config, at: Date())
    }

    func saveDraft(_ id: UUID) {
        guard let draft = ruleDrafts[id] else { return }
        ruleDrafts[id] = nil
        updateRule(draft)
    }

    /// Brouillons devenus caducs : règle supprimée, ou règle entrée dans son créneau (verrouillée).
    private func pruneDrafts() {
        for id in ruleDrafts.keys where rule(id: id) == nil || isLocked(id) {
            ruleDrafts[id] = nil
        }
    }

    func updateRule(_ rule: Rule) {
        guard !isLocked(rule.id), let index = config.rules.firstIndex(where: { $0.id == rule.id }),
              config.rules[index] != rule
        else { return }
        mutate { $0.rules[index] = rule }
    }

    func deleteRule(_ id: UUID) {
        guard !isLocked(id) else { return }
        ruleDrafts[id] = nil
        mutate { $0.rules.removeAll { $0.id == id } }
    }

    // MARK: Groupes

    func group(id: UUID) -> BlockGroup? {
        config.group(id: id)
    }

    func isGroupLocked(_ id: UUID) -> Bool {
        state.isLocked(groupID: id)
    }

    /// Règles qui utilisent un groupe.
    func rules(using groupID: UUID) -> [Rule] {
        config.rules.filter { $0.groupIDs.contains(groupID) }
    }

    @discardableResult
    func addGroup() -> UUID {
        let group = BlockGroup(name: String(localized: "Nouveau groupe"))
        mutate { $0.groups.append(group) }
        return group.id
    }

    func updateGroup(_ group: BlockGroup) {
        guard !isGroupLocked(group.id), let index = config.groups.firstIndex(where: { $0.id == group.id }),
              config.groups[index] != group
        else { return }
        mutate { $0.groups[index] = group }
    }

    func deleteGroup(_ id: UUID) {
        guard !isGroupLocked(id) else { return }
        mutate { $0.deleteGroup(id: id) }
    }

    // MARK: Pauses

    func pause(_ active: ActiveRule, minutes: Int?) {
        let now = Date()
        mutate { $0.pause(active, minutes: minutes, now: now) }
        if let until = config.pauses.first(where: { $0.ruleID == active.rule.id })?.until {
            recordStats { $0.recordUnlock(seconds: Int(until.timeIntervalSince(now)), at: now) }
            saveStats()
        }
    }

    /// Quitter pendant un blocage : compté comme un déblocage (allonge l'attente suivante,
    /// casse la série), puis l'app se ferme.
    func quitAfterChallenge() {
        if state.isBlocking {
            recordStats { $0.recordUnlock(seconds: 0, at: Date()) }
        }
        saveStats()
        quitAuthorized = true
        NSApp.terminate(nil)
    }

    /// Relance Bloqus (changement de langue). Les blocages reprennent dès le redémarrage,
    /// une seconde plus tard : pas d'épreuve demandée.
    func relaunch() {
        let path = Bundle.main.bundlePath
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", path]
        try? task.run()
        saveStats()
        quitAuthorized = true
        NSApp.terminate(nil)
    }

    // MARK: Import / export

    @discardableResult
    func applyImport(_ plan: ImportPlan, enableRules: Bool) -> ImportPlan.Result {
        var result = ImportPlan.Result(addedGroups: 0, addedRules: 0, skipped: 0)
        mutate { result = plan.apply(to: &$0, enableRules: enableRules) }
        return result
    }

    func exportData() throws -> Data {
        try BloqusExport(config: config).encoded()
    }

    // MARK: Statistiques

    private func recordStats(_ change: (inout StatsLog) -> Void) {
        change(&stats)
        statsDirty = true
    }

    /// Enregistre les statistiques (appelé régulièrement et à la fermeture de l'app).
    func saveStats() {
        guard statsDirty else { return }
        do {
            try statsStore.save(stats)
            statsDirty = false
            lastStatsSave = Date()
        } catch {
            NSLog("Bloqus: impossible d'enregistrer les statistiques : \(error)")
        }
    }

    func resume(_ ruleID: UUID) {
        mutate { $0.resume(ruleID: ruleID) }
    }

    func setUnlockSettings(_ settings: UnlockSettings) {
        guard !state.isBlocking, settings != config.unlock else { return }
        mutate { $0.unlock = settings }
    }

    func setUnlockPhrase(_ phrase: String) {
        guard !state.isBlocking else { return }
        let trimmed = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        mutate { $0.unlockPhrase = trimmed }
    }

    private func mutate(_ change: (inout BloqusConfig) -> Void) {
        change(&config)
        persist()
        refresh(forceSweep: false)
    }

    // MARK: - Persistance

    private func persist() {
        do {
            try store.save(config)
            fileDate = Self.modificationDate(of: store.url)
            saveError = nil
            loadError = nil
        } catch {
            saveError = String(localized: "Impossible d'enregistrer : \(error.localizedDescription)")
        }
    }

    /// Prend en compte les modifications faites à la main ou via `bloqusctl`.
    private func reloadIfChangedOnDisk() {
        let date = Self.modificationDate(of: store.url)
        guard date != fileDate else { return }
        fileDate = date
        do {
            let loaded = try store.load()
            loadError = nil
            if loaded != config { config = loaded }
        } catch {
            loadError = String(localized: "Config illisible, dernière version valide conservée : \(error.localizedDescription)")
        }
    }

    private static func modificationDate(of url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }
}
