import BloqusCore
import Foundation

// Outil de debug : inspecte la config et l'état de blocage courant.

let usage = """
Usage : bloqusctl <commande>

  status            Affiche les règles actives et ce qui est bloqué maintenant
  check-url <url>   Indique si une URL est bloquée maintenant
  check-app <id>    Indique si une app (bundle id) est bloquée maintenant
  init              Crée une config d'exemple si aucune n'existe
  path              Affiche le chemin du fichier de config
  import-jomo       Aperçu de l'import des règles Jomo (n'écrit rien)
"""

let store = ConfigStore()
let engine = ScheduleEngine()
let args = Array(CommandLine.arguments.dropFirst())

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func loadConfig() -> BloqusConfig {
    do { return try store.load() } catch { fail("Config illisible (\(store.url.path)) : \(error)") }
}

let timeFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "EEE HH:mm"
    f.locale = Locale(identifier: "fr_FR")
    return f
}()

switch args.first {
case "status":
    let config = loadConfig()
    let state = engine.state(for: config, at: Date())
    print("Config : \(store.url.path) (\(config.rules.count) règle(s))")
    if state.activeRules.isEmpty {
        print("Aucune règle active.")
    }
    for active in state.activeRules {
        let end = timeFormatter.string(from: active.window.end)
        if let paused = active.pausedUntil {
            print("⏸  \(active.rule.name) — en pause jusqu'à \(timeFormatter.string(from: paused)) (créneau jusqu'à \(end))")
        } else {
            print("⛔ \(active.rule.name) — jusqu'à \(end)")
        }
    }
    if !state.blockedApps.isEmpty { print("Apps bloquées : \(state.blockedApps.sorted().joined(separator: ", "))") }
    if !state.blockedDomains.isEmpty { print("Sites bloqués : \(state.blockedDomains.sorted().joined(separator: ", "))") }
    if let next = state.nextChange { print("Prochain changement : \(timeFormatter.string(from: next))") }

case "check-url":
    guard args.count == 2 else { fail(usage) }
    let state = engine.state(for: loadConfig(), at: Date())
    print(state.isURLBlocked(args[1]) ? "BLOQUÉ" : "autorisé")

case "check-app":
    guard args.count == 2 else { fail(usage) }
    let state = engine.state(for: loadConfig(), at: Date())
    print(state.isAppBlocked(bundleID: args[1]) ? "BLOQUÉ" : "autorisé")

case "init":
    if store.exists {
        print("Une config existe déjà : \(store.url.path)")
    } else {
        do { try store.save(.example) } catch { fail("Écriture impossible : \(error)") }
        print("Config d'exemple créée : \(store.url.path)")
    }

case "path":
    print(store.url.path)

case "import-jomo":
    // Aperçu seulement : n'écrit rien (l'import se fait depuis l'app, Réglages › Général).
    let plan: ImportPlan
    do { plan = try JomoImporter.planFromDisk() } catch { fail(error.localizedDescription) }
    let groupNames = Dictionary(plan.groups.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
    print("Groupes (\(plan.groups.count)) :")
    for g in plan.groups { print("  • \(g.name) — \(g.apps.count) app(s), \(g.domains.count) site(s)") }
    print("Règles (\(plan.rules.count)) :")
    for r in plan.rules {
        let days = r.days.sorted().map(\.shortName).joined(separator: " ")
        let slots = r.slots.map { "\($0.start)–\($0.end)" }.joined(separator: ", ")
        let groups = r.groupIDs.compactMap { groupNames[$0] }.joined(separator: ", ")
        print("  • \(r.name) — \(days) — \(slots)")
        if !groups.isEmpty { print("      groupes : \(groups)") }
        if !r.apps.isEmpty { print("      apps : \(r.apps.joined(separator: ", "))") }
        if !r.domains.isEmpty { print("      sites : \(r.domains.joined(separator: ", "))") }
    }
    if !plan.warnings.isEmpty {
        print("À vérifier :")
        for w in plan.warnings { print("  ! \(w)") }
    }

default:
    print(usage)
}
