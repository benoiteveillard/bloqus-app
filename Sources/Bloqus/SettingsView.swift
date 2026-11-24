import AppKit
import BloqusCore
import SwiftUI
import UniformTypeIdentifiers

/// Pages de la barre latérale.
enum SettingsPage: String, CaseIterable, Identifiable {
    case rules, groups, stats, general, about

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .rules: "Règles"
        case .groups: "Groupes"
        case .stats: "Statistiques"
        case .general: "Général"
        case .about: "À propos"
        }
    }

    var systemImage: String {
        switch self {
        case .rules: "calendar.badge.clock"
        case .groups: "square.stack.3d.up"
        case .stats: "chart.bar.xaxis"
        case .general: "gearshape"
        case .about: "info.circle"
        }
    }
}

struct SettingsView: View {
    @Environment(BlockController.self) private var controller
    @State private var page: SettingsPage? = .rules
    @State private var showQuitChallenge = false
    /// Règle dont on passe l'épreuve de déblocage (feuille).
    @State private var unlockingRuleID: UUID?
    @State private var ruleSelection: UUID?
    @State private var groupSelection: UUID?

    init(page: SettingsPage = .rules) {
        _page = State(initialValue: page)
    }

    var body: some View {
        splitView
            .tint(.bloqus)
            .environment(\.requestUnlock, { unlockingRuleID = $0 })
            .frame(minWidth: 1060, minHeight: 600)
            // ⌘Q (ou « Quitter » venu d'ailleurs) pendant un blocage : épreuve de sortie.
            .onAppear(perform: showQuitChallengeIfPending)
            .onReceive(NotificationCenter.default.publisher(for: QuitRequest.notification)) { _ in
                showQuitChallengeIfPending()
            }
            .onChange(of: controller.state.isBlocking) { _, blocking in
                if !blocking { showQuitChallenge = false }
            }
            .sheet(isPresented: $showQuitChallenge) {
                QuitChallengeSheet(onCancel: { showQuitChallenge = false })
            }
            .sheet(item: Binding(
                get: { unlockingRuleID.map(UnlockTarget.init) },
                set: { unlockingRuleID = $0?.id }
            )) { target in
                UnlockRuleSheet(ruleID: target.id, onClose: { unlockingRuleID = nil })
            }
    }

    /// Règles et Groupes : trois colonnes natives (barre latérale, liste, éditeur), comme Mail.
    /// Les autres pages : deux colonnes.
    @ViewBuilder private var splitView: some View {
        let current = page ?? .rules
        switch current {
        case .rules:
            NavigationSplitView {
                sidebar
            } content: {
                RuleList(selection: $ruleSelection)
                    .navigationTitle(Text(current.title))
            } detail: {
                RuleDetail(selection: $ruleSelection, openGroups: { page = .groups })
            }
        case .groups:
            NavigationSplitView {
                sidebar
            } content: {
                GroupList(selection: $groupSelection)
                    .navigationTitle(Text(current.title))
            } detail: {
                GroupDetail(selection: $groupSelection)
            }
        case .stats, .general, .about:
            NavigationSplitView {
                sidebar
            } detail: {
                singlePage(current)
                    .navigationTitle(Text(current.title))
            }
        }
    }

    private var sidebar: some View {
        List(selection: $page) {
            Section {
                ForEach([SettingsPage.rules, .groups, .stats]) { item in
                    Label(item.title, systemImage: item.systemImage).tag(item)
                }
            }
            Section {
                ForEach([SettingsPage.general, .about]) { item in
                    Label(item.title, systemImage: item.systemImage).tag(item)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 280)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !controller.state.activeRules.isEmpty {
                ActiveBlocksCard(onUnlock: { unlockingRuleID = $0 })
                    .padding(10)
            }
        }
    }

    @ViewBuilder
    private func singlePage(_ page: SettingsPage) -> some View {
        switch page {
        case .stats: StatsSettings()
        case .general: GeneralSettings()
        default: AboutSettings()
        }
    }

    private func showQuitChallengeIfPending() {
        guard QuitRequest.pending else { return }
        QuitRequest.pending = false
        showQuitChallenge = true
    }
}

/// Feuille affichée après ⌘Q pendant un blocage : même épreuve que « Quitter » dans le menu.
private struct QuitChallengeSheet: View {
    @Environment(BlockController.self) private var controller
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Quitter Bloqus ?", systemImage: "hourglass")
                .font(.title2.weight(.semibold))
            Text("Un blocage est en cours. Quitter Bloqus lève tous les blocages : il faut d'abord passer l'épreuve de déblocage.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            UnlockView(purpose: .quit, onCancel: onCancel, onConfirm: { _ in
                controller.quitAfterChallenge()
            })
        }
        .padding(24)
        .frame(width: 420)
    }
}

// MARK: - Blocages en cours (déblocage depuis la fenêtre)

/// Demande d'ouverture de l'épreuve de déblocage pour une règle, depuis n'importe quelle page.
private struct RequestUnlockKey: EnvironmentKey {
    static let defaultValue: (UUID) -> Void = { _ in }
}

extension EnvironmentValues {
    var requestUnlock: (UUID) -> Void {
        get { self[RequestUnlockKey.self] }
        set { self[RequestUnlockKey.self] = newValue }
    }
}

private struct UnlockTarget: Identifiable {
    let id: UUID
}

/// Carte en bas de la barre latérale, visible sur toutes les pages : une ligne par règle en cours.
private struct ActiveBlocksCard: View {
    @Environment(BlockController.self) private var controller
    let onUnlock: (UUID) -> Void

    var body: some View {
        let now = controller.state.date
        VStack(alignment: .leading, spacing: 10) {
            Text("En cours")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            ForEach(controller.state.activeRules, id: \.rule.id) { active in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Image(systemName: active.pausedUntil == nil ? "lock.fill" : "pause.circle.fill")
                            .foregroundStyle(active.pausedUntil == nil ? Color.bloqus : .orange)
                        Text(active.rule.name)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                    }
                    if let paused = active.pausedUntil {
                        Text("En pause encore \(Format.remaining(until: paused, now: now))")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .monospacedDigit()
                        Button("Reprendre") { controller.resume(active.rule.id) }
                            .controlSize(.small)
                    } else {
                        Text("Jusqu'à \(Format.dayTime(active.window.end, now: now)) · reste \(Format.remaining(until: active.window.end, now: now))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Button("Débloquer…") { onUnlock(active.rule.id) }
                            .controlSize(.small)
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.bloqus.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// Même épreuve que dans la barre de menus, dans une feuille.
private struct UnlockRuleSheet: View {
    @Environment(BlockController.self) private var controller
    let ruleID: UUID
    let onClose: () -> Void

    private var active: ActiveRule? {
        controller.state.activeRules.first { $0.rule.id == ruleID && $0.pausedUntil == nil }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let active {
                Label("Débloquer « \(active.rule.name) » ?", systemImage: "hourglass")
                    .font(.title2.weight(.semibold))
                Text("Blocage jusqu'à \(Format.dayTime(active.window.end, now: controller.state.date)). Le déblocage met la règle en pause : elle reprend toute seule ensuite.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                UnlockView(onCancel: onClose, onConfirm: { minutes in
                    controller.pause(active, minutes: minutes)
                    onClose()
                })
            } else {
                Text("Cette règle n'est plus en cours.")
                HStack {
                    Spacer()
                    Button("Fermer", action: onClose).keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(24)
        .frame(width: 420)
    }
}

// MARK: - Colonnes communes aux règles et aux groupes

/// Colonne de liste (règles ou groupes) avec le gros bouton d'ajout en bas.
private struct ListColumn<Content: View>: View {
    let addTitle: LocalizedStringKey
    let onAdd: () -> Void
    @ViewBuilder let list: Content

    var body: some View {
        list
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button(action: onAdd) {
                    Label(addTitle, systemImage: "plus")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut("n", modifiers: .command)
                .help(Text(addTitle) + Text(verbatim: " (⌘N)"))
                .padding(12)
            }
            .navigationSplitViewColumnWidth(min: 230, ideal: 270, max: 360)
    }
}

private struct EmptyDetail: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    let systemImage: String
    let addTitle: LocalizedStringKey
    let onAdd: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(message)
        } actions: {
            Button(action: onAdd) {
                Label(addTitle, systemImage: "plus").padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }
}

// MARK: - À propos

private struct AboutSettings: View {
    var body: some View {
        Form {
            Section {
                HStack(spacing: 24) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 112, height: 112)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: "Bloqus")
                            .font(.system(size: 40, weight: .bold))
                        Text("Version \(AppLinks.version)")
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                        Text("Bloqueur d'apps et de sites par créneaux horaires.")
                        Text(verbatim: "Copyright © 2026 Benoît Eveillard")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 12)
            }

            Section {
                LabeledContent("Code source") {
                    Link(destination: AppLinks.repository) {
                        Text(verbatim: "github.com/benoiteveillard/bloqus-app")
                    }
                }
                LabeledContent("Licence") {
                    Link(destination: AppLinks.license) { Text(verbatim: "GNU GPL v3.0") }
                }
                LabeledContent("Un bug, une idée ?") {
                    Link("Signaler un problème", destination: AppLinks.issues)
                }
            } header: {
                Text("Logiciel libre")
            } footer: {
                Text("Vous pouvez utiliser, étudier, modifier et redistribuer Bloqus selon les termes de la licence GNU GPL v3.0.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Confidentialité") {
                Label("Aucun compte, aucun serveur : vos règles et vos statistiques restent sur ce Mac.",
                      systemImage: "lock.shield")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Règles

private struct RuleList: View {
    @Environment(BlockController.self) private var controller
    @Binding var selection: UUID?

    var body: some View {
        ListColumn(addTitle: "Nouveau blocage", onAdd: { selection = controller.addRule() }) {
            List(selection: $selection) {
                ForEach(controller.config.rules) { rule in
                    RuleRow(rule: rule,
                            isActive: controller.state.activeRules.contains { $0.rule.id == rule.id },
                            isLocked: controller.isLocked(rule.id),
                            hasDraft: controller.hasDraft(rule.id))
                        .tag(rule.id)
                        .contextMenu {
                            Button("Dupliquer") { selection = controller.duplicateRule(rule.id) }
                            Button("Supprimer", role: .destructive) { controller.deleteRule(rule.id) }
                                .disabled(controller.isLocked(rule.id))
                        }
                }
            }
        }
        .onAppear {
            if selection == nil || controller.rule(id: selection!) == nil {
                selection = controller.config.rules.first?.id
            }
        }
    }
}

private struct RuleDetail: View {
    @Environment(BlockController.self) private var controller
    @Binding var selection: UUID?
    let openGroups: () -> Void

    var body: some View {
        if let id = selection, controller.rule(id: id) != nil {
            RuleEditor(ruleID: id, openGroups: openGroups, onDelete: {
                controller.deleteRule(id)
                selection = controller.config.rules.first?.id
            })
            .id(id)
        } else {
            EmptyDetail(
                title: controller.config.rules.isEmpty ? "Aucun blocage" : "Aucun blocage sélectionné",
                message: "Choisissez des horaires, des apps et des sites à bloquer.",
                systemImage: "lock.square.stack",
                addTitle: "Nouveau blocage",
                onAdd: { selection = controller.addRule() }
            )
        }
    }
}

private struct RuleRow: View {
    let rule: Rule
    let isActive: Bool
    let isLocked: Bool
    var hasDraft = false

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(isActive ? Color.accentColor : (rule.isEnabled ? Color.secondary.opacity(0.4) : .clear))
                .overlay(Circle().strokeBorder(Color.secondary.opacity(0.4), lineWidth: rule.isEnabled ? 0 : 1))
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(rule.name).lineLimit(1)
                    .foregroundStyle(rule.isEnabled ? .primary : .secondary)
                Text(hasDraft ? String(localized: "Modifications non enregistrées")
                              : (rule.isEnabled ? Format.schedule(rule) : String(localized: "Désactivée")))
                    .font(.caption)
                    .foregroundStyle(hasDraft ? Color.orange : .secondary)
                    .lineLimit(1)
            }
            Spacer()
            if isLocked {
                Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary)
                    .help("Règle en cours : débloquez-la pour la modifier")
            }
        }
        .padding(.vertical, 2)
    }
}

private struct RuleEditor: View {
    @Environment(BlockController.self) private var controller
    let ruleID: UUID
    let openGroups: () -> Void
    let onDelete: () -> Void

    @State private var confirmingDelete = false
    /// Plage qui bloquerait immédiatement si on enregistre : demande de confirmation.
    @State private var immediateBlock: DateInterval?

    @Environment(\.requestUnlock) private var requestUnlock

    private var locked: Bool { controller.isLocked(ruleID) }
    private var hasChanges: Bool { controller.hasDraft(ruleID) }

    /// Les modifications vont dans un brouillon : rien n'est appliqué avant « Enregistrer ».
    private var rule: Binding<Rule> {
        Binding(
            get: { controller.draft(for: ruleID) ?? Rule(name: "", days: [], start: TimeOfDay(hour: 0), end: TimeOfDay(hour: 0)) },
            set: { controller.setDraft($0) }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            form
            if hasChanges {
                Divider()
                saveBar
            }
        }
        .confirmationDialog(
            "Cette règle va bloquer immédiatement",
            isPresented: Binding(get: { immediateBlock != nil }, set: { if !$0 { immediateBlock = nil } })
        ) {
            Button("Enregistrer et bloquer") {
                controller.saveDraft(ruleID)
                immediateBlock = nil
            }
            Button("Continuer l'édition", role: .cancel) { immediateBlock = nil }
        } message: {
            if let window = immediateBlock {
                Text("Avec ces horaires, « \(rule.wrappedValue.name) » est déjà dans son créneau : le blocage commencera tout de suite, jusqu'à \(Format.dayTime(window.end)), et la règle sera verrouillée.")
            }
        }
    }

    private var saveBar: some View {
        HStack {
            Label("Modifications non enregistrées", systemImage: "pencil.circle.fill")
                .foregroundStyle(.orange)
            Spacer()
            Button("Annuler") { controller.discardDraft(ruleID) }
                .keyboardShortcut(.cancelAction)
            Button("Enregistrer", action: save)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("s", modifiers: .command)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private func save() {
        if let window = controller.immediateBlockIfSaved(ruleID) {
            immediateBlock = window
        } else {
            controller.saveDraft(ruleID)
        }
    }

    private var form: some View {
        Form {
            if locked {
                Section {
                    HStack {
                        Label("Cette règle est en cours : débloquez-la pour la modifier.",
                              systemImage: "lock.fill")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Débloquer…") { requestUnlock(ruleID) }
                    }
                }
            }

            Section {
                TextField("Nom", text: rule.name)
                Toggle("Règle activée", isOn: rule.isEnabled)
            }
            .disabled(locked)

            Section {
                DayPicker(days: rule.days)
                ForEach(Array(rule.wrappedValue.slots.indices), id: \.self) { index in
                    SlotRow(
                        number: index + 1,
                        slot: rule.slots[index],
                        canRemove: rule.wrappedValue.slots.count > 1,
                        onRemove: { rule.wrappedValue.slots.remove(at: index) }
                    )
                }
                Button {
                    rule.wrappedValue.slots.append(Self.nextSlot(after: rule.wrappedValue.slots.last))
                } label: {
                    Label("Ajouter un créneau", systemImage: "plus.circle")
                }
                .buttonStyle(.borderless)
            } header: {
                Text("Horaires")
            } footer: {
                Text("Chaque créneau s'applique à tous les jours cochés. Pour le week-end, créez une autre règle avec le même groupe.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .disabled(locked)

            groupsSection
                .disabled(locked)

            AppsSection(
                apps: rule.apps,
                title: controller.config.groups.isEmpty ? "Applications" : "Autres applications",
                footer: "Astuce : ajoutez Safari et Firefox pour ne pas contourner le blocage des sites."
            )
            .disabled(locked)

            DomainsSection(
                domains: rule.domains,
                title: controller.config.groups.isEmpty ? "Sites (navigateurs)" : "Autres sites (navigateurs)"
            )
            .disabled(locked)

            Section {
                Button("Supprimer ce blocage", role: .destructive) { confirmingDelete = true }
                    .foregroundStyle(.red)
            }
            .disabled(locked)
        }
        .formStyle(.grouped)
        .confirmationDialog("Supprimer « \(controller.rule(id: ruleID)?.name ?? "") » ?", isPresented: $confirmingDelete) {
            Button("Supprimer", role: .destructive, action: onDelete)
        } message: {
            Text("Cette action est définitive.")
        }
    }

    private var groupsSection: some View {
        Section {
            if controller.config.groups.isEmpty {
                HStack {
                    Text("Aucun groupe pour l'instant.").foregroundStyle(.secondary)
                    Spacer()
                    Button("Créer un groupe…", action: openGroups)
                }
            } else {
                ForEach(controller.config.groups) { group in
                    Toggle(isOn: groupBinding(group.id)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.name)
                            Text(Format.contents(apps: group.apps.count, domains: group.domains.count))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Button("Gérer les groupes…", action: openGroups)
                    .buttonStyle(.link)
            }
        } header: {
            Text("Groupes")
        } footer: {
            Text("Un groupe (ex. « Réseaux sociaux ») se réutilise dans plusieurs règles : 9h–12h puis 14h–18h, sans tout ressaisir.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func groupBinding(_ groupID: UUID) -> Binding<Bool> {
        Binding(
            get: { rule.wrappedValue.groupIDs.contains(groupID) },
            set: { on in
                var current = rule.wrappedValue
                current.groupIDs.removeAll { $0 == groupID }
                if on { current.groupIDs.append(groupID) }
                rule.wrappedValue = current
            }
        )
    }

    /// Nouveau créneau proposé : 2 h après la fin du dernier (14h–18h après 10h–12h).
    static func nextSlot(after last: TimeSlot?) -> TimeSlot {
        guard let last else { return TimeSlot(start: TimeOfDay(hour: 9), end: TimeOfDay(hour: 12)) }
        let start = (last.end.hour + 2) % 24
        let end = (start + 4) % 24
        return TimeSlot(start: TimeOfDay(hour: start, minute: last.end.minute),
                        end: TimeOfDay(hour: end, minute: last.end.minute))
    }
}

private struct SlotRow: View {
    let number: Int
    @Binding var slot: TimeSlot
    let canRemove: Bool
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Créneau \(number)")
                Spacer()
                DatePicker("Début", selection: timeBinding($slot.start), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .accessibilityLabel("Début du créneau \(number)")
                Text("→").foregroundStyle(.secondary)
                DatePicker("Fin", selection: timeBinding($slot.end), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .accessibilityLabel("Fin du créneau \(number)")
                RemoveButton(action: onRemove)
                    .disabled(!canRemove)
                    .opacity(canRemove ? 1 : 0.3)
            }
            if slot.isAllDay {
                Text("Début = fin : ce créneau bloque toute la journée.")
                    .font(.caption).foregroundStyle(.secondary)
            } else if slot.crossesMidnight {
                Text("Se termine le lendemain à \(slot.end.description).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func timeBinding(_ time: Binding<TimeOfDay>) -> Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: time.wrappedValue.hour, minute: time.wrappedValue.minute,
                                      second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                time.wrappedValue = TimeOfDay(hour: c.hour ?? 0, minute: c.minute ?? 0)
            }
        )
    }
}

// MARK: - Groupes

private struct GroupList: View {
    @Environment(BlockController.self) private var controller
    @Binding var selection: UUID?

    var body: some View {
        ListColumn(addTitle: "Nouveau groupe", onAdd: { selection = controller.addGroup() }) {
            List(selection: $selection) {
                ForEach(controller.config.groups) { group in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(group.name).lineLimit(1)
                            Text(Format.contents(apps: group.apps.count, domains: group.domains.count))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if controller.isGroupLocked(group.id) {
                            Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary)
                                .help("Utilisé par un blocage en cours")
                        }
                    }
                    .padding(.vertical, 2)
                    .tag(group.id)
                    .contextMenu {
                        Button("Supprimer", role: .destructive) { controller.deleteGroup(group.id) }
                            .disabled(controller.isGroupLocked(group.id))
                    }
                }
            }
        }
        .onAppear {
            if selection == nil || controller.group(id: selection!) == nil {
                selection = controller.config.groups.first?.id
            }
        }
    }
}

private struct GroupDetail: View {
    @Environment(BlockController.self) private var controller
    @Binding var selection: UUID?

    var body: some View {
        if let id = selection, controller.group(id: id) != nil {
            GroupEditor(groupID: id, onDelete: {
                controller.deleteGroup(id)
                selection = controller.config.groups.first?.id
            })
            .id(id)
        } else {
            EmptyDetail(
                title: controller.config.groups.isEmpty ? "Aucun groupe" : "Aucun groupe sélectionné",
                message: "Créez des listes d'apps et de sites, puis réutilisez-les dans vos règles.",
                systemImage: "square.stack.3d.up",
                addTitle: "Nouveau groupe",
                onAdd: { selection = controller.addGroup() }
            )
        }
    }
}

private struct GroupEditor: View {
    @Environment(BlockController.self) private var controller
    let groupID: UUID
    let onDelete: () -> Void

    @State private var confirmingDelete = false

    private var locked: Bool { controller.isGroupLocked(groupID) }
    private var usedBy: [Rule] { controller.rules(using: groupID) }

    private var group: Binding<BlockGroup> {
        Binding(
            get: { controller.group(id: groupID) ?? BlockGroup(name: "") },
            set: { controller.updateGroup($0) }
        )
    }

    var body: some View {
        Form {
            if locked {
                Section {
                    Label("Ce groupe est utilisé par un blocage en cours. Débloquez-le pour modifier le groupe.",
                          systemImage: "lock.fill")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                TextField("Nom", text: group.name)
                LabeledContent("Utilisé par") {
                    Text(usedBy.isEmpty ? String(localized: "Aucune règle") : usedBy.map(\.name).joined(separator: ", "))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
            }
            .disabled(locked)

            AppsSection(apps: group.apps, title: "Applications", footer: nil)
                .disabled(locked)

            DomainsSection(domains: group.domains, title: "Sites (navigateurs)")
                .disabled(locked)

            Section {
                Button("Supprimer ce groupe", role: .destructive) { confirmingDelete = true }
                    .foregroundStyle(.red)
            }
            .disabled(locked)
        }
        .formStyle(.grouped)
        .confirmationDialog("Supprimer le groupe « \(group.wrappedValue.name) » ?", isPresented: $confirmingDelete) {
            Button("Supprimer", role: .destructive, action: onDelete)
        } message: {
            if usedBy.isEmpty {
                Text("Cette action est définitive.")
            } else {
                Text("Il sera retiré de : \(usedBy.map(\.name).joined(separator: ", ")).")
            }
        }
    }
}

// MARK: - Sections partagées

private struct AppsSection: View {
    @Binding var apps: [String]
    let title: LocalizedStringKey
    let footer: LocalizedStringKey?

    var body: some View {
        Section {
            ForEach(apps, id: \.self) { bundleID in
                let info = AppInfo.info(for: bundleID)
                HStack {
                    if let icon = info.icon {
                        Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                    } else {
                        Image(systemName: "app.dashed").frame(width: 20, height: 20)
                    }
                    Text(info.name)
                    if !info.installed {
                        Text("non installée").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    RemoveButton { apps.removeAll { $0 == bundleID } }
                }
            }
            HStack {
                Button("Choisir une application…", action: pickApps)
                Menu("Apps ouvertes") {
                    ForEach(AppInfo.runningApps(), id: \.id) { app in
                        Button(app.name) { add([app.id]) }
                            .disabled(apps.contains(app.id))
                    }
                }
                .fixedSize()
            }
        } header: {
            Text(title)
        } footer: {
            if let footer {
                Text(footer).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func add(_ ids: [String]) {
        var current = apps
        for id in ids where !current.contains(id) {
            current.append(id)
        }
        apps = current
    }

    private func pickApps() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Applications à bloquer")
        panel.prompt = String(localized: "Ajouter")
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        add(panel.urls.compactMap(AppInfo.bundleID(at:)))
    }
}

private struct DomainsSection: View {
    @Binding var domains: [String]
    let title: LocalizedStringKey

    @State private var newDomain = ""
    @State private var error: String?

    private var canAdd: Bool { !newDomain.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        Section {
            if domains.isEmpty {
                Text("Aucun site bloqué pour l'instant.")
                    .foregroundStyle(.secondary)
            }
            ForEach(domains, id: \.self) { domain in
                HStack {
                    Image(systemName: "globe").foregroundStyle(.secondary)
                    Text(domain)
                    Spacer()
                    RemoveButton { domains.removeAll { $0 == domain } }
                }
            }

            // Saisie : champ encadré bien visible + bouton principal.
            VStack(alignment: .leading, spacing: 6) {
                Text("Ajouter un site")
                    .font(.callout.weight(.medium))
                HStack(spacing: 8) {
                    TextField("Ajouter un site", text: $newDomain, prompt: Text("Ex. : youtube.com, x.com"))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.large)
                        .onSubmit(addTyped)
                    Button(action: addTyped) {
                        Label("Ajouter", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!canAdd)
                }
                if let error {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }
            .padding(.vertical, 4)

            Menu {
                ForEach(DomainPreset.all) { preset in
                    Button("\(preset.name) (\(preset.domains.count) sites)") { add(preset.domains) }
                }
            } label: {
                Label("Ajouter une liste prête à l'emploi", systemImage: "list.bullet.rectangle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        } header: {
            Text(title)
        } footer: {
            Text("Tapez un ou plusieurs sites séparés par des virgules, puis Entrée. Les sous-domaines sont inclus : youtube.com bloque aussi m.youtube.com.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Accepte une adresse complète ou plusieurs sites séparés par virgules / espaces.
    private func addTyped() {
        let entries = newDomain
            .split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace })
            .map(String.init)
        let valid = entries.compactMap(Domain.normalize)
        let invalid = entries.filter { Domain.normalize($0) == nil }

        add(valid)
        if invalid.isEmpty {
            error = nil
            newDomain = ""
        } else {
            // On garde dans le champ ce qui n'a pas pu être ajouté, pour corriger.
            error = String(localized: "Pas un site valide : \(invalid.joined(separator: ", ")) (ex. youtube.com).")
            newDomain = invalid.joined(separator: ", ")
        }
    }

    private func add(_ new: [String]) {
        var current = domains
        for domain in new.compactMap(Domain.normalize) where !current.contains(domain) {
            current.append(domain)
        }
        domains = current
    }
}

private struct RemoveButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: "minus.circle.fill").foregroundStyle(.secondary) }
            .buttonStyle(.borderless)
            .help("Retirer")
            .accessibilityLabel("Retirer")
    }
}

private struct DayPicker: View {
    @Binding var days: Set<Weekday>

    var body: some View {
        LabeledContent("Jours") {
            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 4) {
                    ForEach(Weekday.allCases, id: \.self) { day in
                        let on = days.contains(day)
                        Button {
                            if on { days.remove(day) } else { days.insert(day) }
                        } label: {
                            Text(day.shortName)
                                .font(.caption.weight(.medium))
                                .frame(width: 34, height: 24)
                                .background(on ? Color.accentColor : Color.secondary.opacity(0.15),
                                            in: RoundedRectangle(cornerRadius: 6))
                                .foregroundStyle(on ? Color.white : Color.primary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                HStack(spacing: 12) {
                    Button("Semaine") { days = Weekday.weekdays }
                    Button("Week-end") { days = [.saturday, .sunday] }
                    Button("Tous") { days = Weekday.everyDay }
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
    }
}

// MARK: - Général

/// Mode de déblocage (phrase / attente / les deux). Verrouillé pendant un blocage :
/// sinon il suffirait de passer l'attente à 5 s pour contourner.
private struct UnlockSettingsSection: View {
    @Environment(BlockController.self) private var controller
    @Binding var phrase: String

    private var locked: Bool { controller.state.isBlocking }

    private var settings: Binding<UnlockSettings> {
        Binding(get: { controller.config.unlock }, set: { controller.setUnlockSettings($0) })
    }

    var body: some View {
        Section {
            Picker("Pour débloquer", selection: settings.method) {
                Text("Taper une phrase").tag(UnlockMethod.phrase)
                Text("Attendre").tag(UnlockMethod.wait)
                Text("Les deux").tag(UnlockMethod.both)
            }
            .pickerStyle(.segmented)

            if settings.wrappedValue.method.requiresPhrase {
                LabeledContent("Phrase") {
                    HStack {
                        TextField("Phrase", text: $phrase)
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                        Button("Enregistrer") { controller.setUnlockPhrase(phrase) }
                            .disabled(phrase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                      || phrase == controller.config.unlockPhrase)
                    }
                }
            }

            if settings.wrappedValue.method.requiresWait {
                Picker("Attente", selection: settings.waitSeconds) {
                    ForEach(waitOptions, id: \.self) { seconds in
                        Text(Format.seconds(seconds)).tag(seconds)
                    }
                }
                Toggle("Allonger l'attente à chaque déblocage de la journée", isOn: settings.progressive)
                Text(waitExample)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if locked {
                Label("Modifiable uniquement quand rien n'est bloqué.", systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Déblocage")
        } footer: {
            Text("Ajoute un temps de réflexion avant de débloquer. Plus c'est long, moins on débloque par réflexe.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .disabled(locked)
    }

    /// Choix proposés, plus la valeur actuelle si elle a été mise à la main dans config.json (ex. 45 s).
    private var waitOptions: [Int] {
        Array(Set(UnlockSettings.waitChoices + [settings.wrappedValue.waitSeconds])).sorted()
    }

    /// "Attente : 5 s, puis 10 s, puis 15 s… (10 min max), remise à zéro chaque jour."
    private var waitExample: String {
        let s = settings.wrappedValue
        guard s.progressive else {
            return String(localized: "Toujours \(Format.seconds(s.waitDuration(unlocksToday: 0))) avant de débloquer.")
        }
        let steps = (0..<3).map { Format.seconds(s.waitDuration(unlocksToday: $0)) }
        return String(localized: "Attente : \(steps[0]), puis \(steps[1]), puis \(steps[2]), etc. (10 min max). Remise à zéro chaque jour.")
    }
}

/// Langue de l'interface : appliquée au redémarrage de Bloqus.
private struct LanguageSection: View {
    @Environment(BlockController.self) private var controller
    @State private var language = AppLanguage.saved

    var body: some View {
        Section {
            Picker("Langue", selection: $language) {
                ForEach(AppLanguage.allCases) { option in
                    Text(option.label).tag(option)
                }
            }
            .onChange(of: language) { _, new in AppLanguage.saved = new }

            if language != AppLanguage.atLaunch {
                HStack {
                    Label("Redémarrez Bloqus pour changer de langue.", systemImage: "arrow.clockwise")
                        .foregroundStyle(.secondary)
                    Spacer()
                    if LoginItem.isSupported {
                        Button("Redémarrer") { controller.relaunch() }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
        } header: {
            Text("Langue")
        }
    }
}

private struct GeneralSettings: View {
    @Environment(BlockController.self) private var controller
    @State private var phrase = ""
    @State private var loginEnabled = LoginItem.isEnabled
    @State private var loginError: String?

    var body: some View {
        Form {
            LanguageSection()

            UnlockSettingsSection(phrase: $phrase)

            ImportExportSection()

            Section("Démarrage") {
                Toggle("Lancer Bloqus à l'ouverture de session", isOn: $loginEnabled)
                    .disabled(!LoginItem.isSupported)
                    .onChange(of: loginEnabled) { _, enabled in
                        do {
                            try LoginItem.set(enabled)
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                            loginEnabled = LoginItem.isEnabled
                        }
                    }
                if !LoginItem.isSupported {
                    Text("Disponible uniquement depuis Bloqus.app (scripts/build-app.sh --install).")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }

            Section {
                let installed = SupportedBrowser.installed
                if installed.isEmpty {
                    Text("Aucun navigateur compatible installé.").foregroundStyle(.secondary)
                }
                ForEach(installed, id: \.bundleID) { browser in
                    let status = controller.browserStatuses[browser.bundleID] ?? .idle
                    LabeledContent {
                        Text(Self.statusText(status))
                            .foregroundStyle(status == .notAuthorized ? .orange : .secondary)
                    } label: {
                        HStack(spacing: 6) {
                            Text(browser.name)
                            if !browser.tested {
                                Text("non testé")
                                    .font(.caption)
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(.quaternary, in: Capsule())
                            }
                        }
                    }
                }
                Button("Ouvrir les réglages d'automatisation") { SystemSettings.openAutomationPrivacy() }
            } header: {
                Text("Navigateurs")
            } footer: {
                Text("Sites bloqués dans Chrome, Vivaldi, Brave, Edge, Arc et Chromium. Safari et Firefox ne sont pas pilotables : ajoutez-les aux apps bloquées d'une règle.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Fichiers") {
                LabeledContent("Configuration") {
                    Text(controller.store.url.path)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Button("Afficher dans le Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([controller.store.url])
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { phrase = controller.config.unlockPhrase }
    }

    private static func statusText(_ status: BrowserBlocker.Status) -> String {
        switch status {
        case .idle: String(localized: "En attente")
        case .watching: String(localized: "Surveillance active")
        case .notAuthorized: String(localized: "Autorisation refusée")
        case .error(let message): String(localized: "Erreur : \(message)")
        }
    }
}
