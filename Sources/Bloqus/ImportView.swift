import AppKit
import BloqusCore
import SwiftUI
import UniformTypeIdentifiers

/// Import en attente de confirmation.
struct PendingImport: Identifiable {
    let id = UUID()
    let plan: ImportPlan
}

/// Section « Importer et exporter » de l'onglet Général.
struct ImportExportSection: View {
    @Environment(BlockController.self) private var controller
    @State private var pending: PendingImport?
    @State private var message: (text: String, isError: Bool)?

    var body: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Jomo")
                    Text(JomoImporter.isInstalled ? String(localized: "Règles et groupes de l'app Jomo de ce Mac")
                                                  : String(localized: "Jomo n'est pas installé sur ce Mac"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Importer…", action: importJomo)
                    .disabled(!JomoImporter.isInstalled)
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Fichier Bloqus")
                    Text("Règles exportées depuis Bloqus (sauvegarde, autre Mac)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Importer…", action: importFile)
                Button("Exporter…", action: exportFile)
                    .disabled(controller.config.rules.isEmpty && controller.config.groups.isEmpty)
            }
            if let message {
                Label(message.text, systemImage: message.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(message.isError ? .red : .green)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("Importer et exporter")
        } footer: {
            Text("Seul Jomo est pris en charge pour l'instant. Rien n'est modifié dans l'app d'origine.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .sheet(item: $pending) { pending in
            ImportPreviewSheet(plan: pending.plan) { enable in
                let result = controller.applyImport(pending.plan, enableRules: enable)
                message = (Self.describe(result), false)
            }
        }
    }

    private func importJomo() {
        do {
            let plan = try JomoImporter.planFromDisk()
            if plan.isEmpty {
                message = (String(localized: "Aucune règle à importer depuis Jomo."), true)
            } else {
                pending = PendingImport(plan: plan)
            }
        } catch {
            message = (error.localizedDescription, true)
        }
    }

    private func importFile() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Importer des règles Bloqus")
        panel.allowedContentTypes = [.json]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            pending = PendingImport(plan: try BloqusExport.plan(from: Data(contentsOf: url)))
        } catch {
            message = (error.localizedDescription, true)
        }
    }

    private func exportFile() {
        let panel = NSSavePanel()
        panel.title = String(localized: "Exporter mes règles")
        panel.nameFieldStringValue = String(localized: "Bloqus-regles.json")
        panel.allowedContentTypes = [.json]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try controller.exportData().write(to: url, options: .atomic)
            message = (String(localized: "Règles exportées dans \(url.lastPathComponent)."), false)
        } catch {
            message = (String(localized: "Export impossible : \(error.localizedDescription)"), true)
        }
    }

    private static func describe(_ result: ImportPlan.Result) -> String {
        var text: String
        switch (result.addedRules, result.addedGroups) {
        case (0, 0): text = String(localized: "Rien de nouveau à importer.")
        case (let rules, 0): text = String(localized: "Importé : \(rules) règle(s).")
        case (0, let groups): text = String(localized: "Importé : \(groups) groupe(s).")
        case (let rules, let groups): text = String(localized: "Importé : \(rules) règle(s) et \(groups) groupe(s).")
        }
        if result.skipped > 0 { text += " " + String(localized: "\(result.skipped) élément(s) déjà présent(s) ignoré(s).") }
        return text
    }
}

/// Aperçu de ce qui va être importé, avec les points d'attention.
private struct ImportPreviewSheet: View {
    @Environment(BlockController.self) private var controller
    @Environment(\.dismiss) private var dismiss
    let plan: ImportPlan
    let onConfirm: (Bool) -> Void

    @State private var enableRules = false

    private var new: (groups: [BlockGroup], rules: [Rule]) { plan.newItems(comparedTo: controller.config) }

    var body: some View {
        let new = new
        let newRuleIDs = Set(new.rules.map(\.id))
        let newGroupIDs = Set(new.groups.map(\.id))
        let groupNames = Dictionary((plan.groups + controller.config.groups).map { ($0.id, $0.name) },
                                    uniquingKeysWith: { a, _ in a })

        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Importer depuis \(plan.source)").font(.title2.weight(.semibold))
                Text("Vérifiez ce qui va être ajouté. Vos règles actuelles ne sont pas modifiées.")
                    .foregroundStyle(.secondary)
            }
            .padding(20)

            Divider()

            Form {
                if !plan.warnings.isEmpty {
                    Section("À vérifier") {
                        ForEach(plan.warnings, id: \.self) { warning in
                            Label(warning, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .font(.callout)
                        }
                    }
                }

                if !plan.groups.isEmpty {
                    Section("Groupes (\(plan.groups.count))") {
                        ForEach(plan.groups) { group in
                            row(title: group.name,
                                detail: Format.contents(apps: group.apps.count, domains: group.domains.count),
                                isNew: newGroupIDs.contains(group.id))
                        }
                    }
                }

                Section("Règles (\(plan.rules.count))") {
                    ForEach(plan.rules) { rule in
                        row(title: rule.name, detail: Self.detail(of: rule, groupNames: groupNames),
                            isNew: newRuleIDs.contains(rule.id))
                    }
                }

                Section {
                    Toggle("Activer les règles importées", isOn: $enableRules)
                } footer: {
                    Text(enableRules
                         ? String(localized: "Une règle dont le créneau est en cours bloquera immédiatement.")
                         : String(localized: "Elles seront importées désactivées : activez-les une à une après vérification."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Button("Annuler") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(new.rules.isEmpty && new.groups.isEmpty
                       ? String(localized: "Tout est déjà importé")
                       : String(localized: "Importer \(new.rules.count + new.groups.count) élément(s)")) {
                    onConfirm(enableRules)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(new.rules.isEmpty && new.groups.isEmpty)
            }
            .padding(16)
        }
        .frame(width: 560, height: 560)
    }

    /// "En semaine, 09:30–10:00, 14:00–15:00 · Diables 😈 · 1 site"
    private static func detail(of rule: Rule, groupNames: [UUID: String]) -> String {
        var parts = [Format.schedule(rule)]
        let groups = rule.groupIDs.compactMap { groupNames[$0] }
        if !groups.isEmpty { parts.append(groups.joined(separator: ", ")) }
        if !rule.apps.isEmpty || !rule.domains.isEmpty {
            parts.append(Format.contents(apps: rule.apps.count, domains: rule.domains.count))
        }
        return parts.joined(separator: " · ")
    }

    private func row(title: String, detail: String, isNew: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !isNew {
                Text("déjà présent")
                    .font(.caption)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            }
        }
        .opacity(isNew ? 1 : 0.5)
    }
}
