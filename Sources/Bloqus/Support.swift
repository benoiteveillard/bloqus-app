import AppKit
import BloqusCore
import ServiceManagement
import UserNotifications

/// Notifications système (« Slack est bloqué jusqu'à 12:30 »).
enum Notifier {
    /// UNUserNotificationCenter plante hors d'un bundle .app (ex. `swift run`).
    private static var available: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    static func requestAuthorization() {
        guard available else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
    }

    static func notifyBlocked(name: String, rule: ActiveRule?) {
        guard available else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(name) est bloqué"
        if let rule {
            content.body = "Règle « \(rule.rule.name) » jusqu'à \(Format.dayTime(rule.window.end))."
        }
        let request = UNNotificationRequest(identifier: "blocked-\(name)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

/// Lancement à l'ouverture de session.
enum LoginItem {
    static var isSupported: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    static var isEnabled: Bool {
        isSupported && SMAppService.mainApp.status == .enabled
    }

    static func set(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}

/// Nom et icône d'une app à partir de son bundle id.
@MainActor
enum AppInfo {
    struct Info {
        let name: String
        let icon: NSImage?
        let installed: Bool
    }

    private static var cache: [String: Info] = [:]

    static func info(for bundleID: String) -> Info {
        if let cached = cache[bundleID] { return cached }
        let info: Info
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            info = Info(name: name, icon: NSWorkspace.shared.icon(forFile: url.path), installed: true)
        } else {
            info = Info(name: bundleID, icon: nil, installed: false)
        }
        cache[bundleID] = info
        return info
    }

    /// Bundle id d'une app choisie dans le Finder.
    static func bundleID(at url: URL) -> String? {
        Bundle(url: url)?.bundleIdentifier
    }

    /// Apps actuellement ouvertes (avec une fenêtre), hors Bloqus.
    static func runningApps() -> [(id: String, name: String)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap { app in app.bundleIdentifier.map { ($0, app.localizedName ?? $0) } }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

enum Format {
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let dayTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = "EEE HH:mm"
        return f
    }()

    static func time(_ date: Date) -> String { timeFormatter.string(from: date) }

    /// "14:30" si c'est aujourd'hui, sinon "lun. 09:00".
    static func dayTime(_ date: Date, now: Date = Date()) -> String {
        Calendar.current.isDate(date, inSameDayAs: now) ? time(date) : dayTimeFormatter.string(from: date)
    }

    /// "1 h 05", "12 min", "40 s".
    static func remaining(until date: Date, now: Date = Date()) -> String {
        let seconds = max(0, Int(date.timeIntervalSince(now)))
        if seconds < 60 { return "\(seconds) s" }
        let minutes = (seconds + 59) / 60
        if minutes < 60 { return "\(minutes) min" }
        return String(format: "%d h %02d", minutes / 60, minutes % 60)
    }

    /// "45 s", "2 min", "1 min 30".
    static func seconds(_ value: Int) -> String {
        if value < 60 { return "\(value) s" }
        return value % 60 == 0 ? "\(value / 60) min" : "\(value / 60) min \(String(format: "%02d", value % 60))"
    }

    /// "3 h 20", "45 min", "0 min".
    static func duration(_ seconds: Int) -> String {
        let minutes = max(0, seconds) / 60
        if minutes < 60 { return "\(minutes) min" }
        return String(format: "%d h %02d", minutes / 60, minutes % 60)
    }

    /// "3 apps · 1 site", "Vide".
    static func contents(apps: Int, domains: Int) -> String {
        var parts: [String] = []
        if apps > 0 { parts.append("\(apps) app\(apps > 1 ? "s" : "")") }
        if domains > 0 { parts.append("\(domains) site\(domains > 1 ? "s" : "")") }
        return parts.isEmpty ? "Vide" : parts.joined(separator: " · ")
    }

    static func schedule(_ rule: Rule) -> String {
        let days: String
        switch rule.days {
        case Weekday.everyDay: days = "Tous les jours"
        case Weekday.weekdays: days = "En semaine"
        case [.saturday, .sunday]: days = "Le week-end"
        case []: days = "Aucun jour"
        default: days = rule.days.sorted().map(\.shortName).joined(separator: " ")
        }
        let hours: String
        if rule.slots.isEmpty {
            hours = "aucun créneau"
        } else if rule.slots.contains(where: \.isAllDay) {
            hours = "toute la journée"
        } else {
            // "En semaine, 10:00–12:00, 14:00–18:00"
            hours = rule.slots
                .sorted { $0.start < $1.start }
                .map { "\($0.start)–\($0.end)" }
                .joined(separator: ", ")
        }
        return "\(days), \(hours)"
    }
}

enum SystemSettings {
    static func openAutomationPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }
}
