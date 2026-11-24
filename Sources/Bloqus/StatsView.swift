import BloqusCore
import Charts
import SwiftUI

struct StatsSettings: View {
    @Environment(BlockController.self) private var controller
    @State private var period = 7

    private var summary: StatsSummary {
        controller.stats.summary(lastDays: period, now: controller.state.date)
    }

    var body: some View {
        let summary = summary
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    StatTile(title: "Temps protégé", value: Format.duration(summary.total.protectedSeconds),
                             systemImage: "shield.lefthalf.filled")
                    StatTile(title: "Tentatives bloquées", value: "\(summary.total.attempts)",
                             systemImage: "hand.raised.fill")
                    StatTile(title: "Déblocages", value: "\(summary.total.unlocks)",
                             detail: summary.total.unlocks > 0 ? String(localized: "\(Format.duration(summary.total.unlockedSeconds)) de pause") : nil,
                             systemImage: "lock.open.fill")
                    StatTile(title: "Série sans déblocage", value: String(localized: "\(summary.streak) j", comment: "Nombre de jours (abrégé)"),
                             systemImage: "flame.fill")
                }

                if summary.total.protectedSeconds == 0 && summary.total.attempts == 0 {
                    ContentUnavailableView("Pas encore de données",
                                           systemImage: "chart.bar",
                                           description: Text("Les statistiques se remplissent dès qu'un blocage est actif. Elles restent sur ce Mac."))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                } else {
                    Card(title: "Temps protégé par jour") {
                        Chart(summary.perDay, id: \.date) { day in
                            BarMark(
                                x: .value("Jour", day.date, unit: .day),
                                y: .value("Heures", Double(day.stats.protectedSeconds) / 3600)
                            )
                            .foregroundStyle(Color.accentColor.gradient)
                            .cornerRadius(3)
                        }
                        .chartYAxis {
                            AxisMarks { value in
                                AxisGridLine()
                                AxisValueLabel { Text("\(value.as(Double.self).map { Int($0) } ?? 0) h") }
                            }
                        }
                        .chartXAxis {
                            AxisMarks(values: .stride(by: .day, count: period > 7 ? 5 : 1)) { _ in
                                AxisValueLabel(format: .dateTime.weekday(.abbreviated).day(), centered: true)
                            }
                        }
                        .frame(height: 180)
                    }

                    Card(title: "Distractions les plus tentées") {
                        if summary.topDistractions.isEmpty {
                            Text("Aucune tentative sur la période.").foregroundStyle(.secondary)
                        } else {
                            let maxCount = summary.topDistractions.map(\.count).max() ?? 1
                            VStack(spacing: 10) {
                                ForEach(summary.topDistractions, id: \.id) { item in
                                    DistractionRow(item: item, maxCount: maxCount)
                                }
                            }
                        }
                    }
                }

                Text("Une tentative = une app bloquée à l'ouverture (au plus une fois toutes les 20 s) ou un onglet de navigateur redirigé. La série compte les jours avec un blocage actif et sans aucun déblocage.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(24)
        }
        .toolbar {
            ToolbarItem {
                Picker("Période", selection: $period) {
                    Text("7 jours").tag(7)
                    Text("30 jours").tag(30)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }
}

private struct StatTile: View {
    let title: LocalizedStringKey
    let value: String
    var detail: String? = nil
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(.title.weight(.semibold))
                .monospacedDigit()
            if let detail {
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct Card<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct DistractionRow: View {
    let item: StatsSummary.Distraction
    let maxCount: Int

    var body: some View {
        HStack(spacing: 10) {
            icon.frame(width: 20, height: 20)
            Text(name).lineLimit(1).frame(width: 170, alignment: .leading)
            GeometryReader { proxy in
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.accentColor.opacity(0.7))
                    .frame(width: max(4, proxy.size.width * CGFloat(item.count) / CGFloat(maxCount)))
            }
            .frame(height: 8)
            Text("\(item.count)")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .trailing)
        }
    }

    private var name: String {
        item.kind == .app ? AppInfo.info(for: item.id).name : item.id
    }

    @ViewBuilder private var icon: some View {
        if item.kind == .app, let image = AppInfo.info(for: item.id).icon {
            Image(nsImage: image).resizable()
        } else {
            Image(systemName: item.kind == .app ? "app.dashed" : "globe").foregroundStyle(.secondary)
        }
    }
}
