import SwiftUI
import Charts
import MyFiftyCore

private enum Period: String, CaseIterable, Identifiable {
    case month = "Mese", last12 = "12 mesi", year = "Anno", all = "Tutto"
    var id: String { rawValue }
}

struct StatsView: View {
    @Environment(AppModel.self) private var model
    @State private var period: Period = .last12
    @State private var selectedMonth: String?

    var body: some View {
        Group {
            if let d = model.data { content(d) } else { ProgressView() }
        }
        .background(Color.appBackground)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func months(_ d: HouseholdData) -> [YearMonth] {
        let now = model.today().yearMonth
        switch period {
        case .month: return [now]
        case .last12: return (0..<12).reversed().map { now.minus($0) }
        case .year: return (1...now.month).map { YearMonth(year: now.year, month: $0) }
        case .all:
            var m = d.expenses.map(\.yearMonth).min() ?? now
            var out: [YearMonth] = []
            while m <= now { out.append(m); m = m.plus(1) }
            return Array(out.suffix(120))
        }
    }

    private func content(_ d: HouseholdData) -> some View {
        let ms = months(d)
        let set = Set(ms)
        let inRange = d.expenses.filter { set.contains($0.yearMonth) }
        let summary = Ledger.summary(inRange)
        let monthly = Ledger.monthlyTotals(inRange, months: ms)
        let activeMonths = max(1, monthly.filter { $0.cents != 0 }.count)
        let cur = d.currency

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Periodo", selection: $period) {
                    ForEach(Period.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                if summary.count == 0 {
                    EmptyStateView(title: "Ancora nessun dato", subtitle: "Le statistiche compariranno quando avrete registrato qualche spesa.")
                } else {
                    CardView(title: "Riepilogo") {
                        HStack {
                            StatTile(label: "Totale", value: Money.format(summary.totalCents, currency: cur))
                            if ms.count > 1 { StatTile(label: "Media mensile", value: Money.format(summary.totalCents / Int64(activeMonths), currency: cur)) }
                        }
                        HStack {
                            StatTile(label: "Movimenti", value: "\(summary.count)")
                            StatTile(label: "Per persona", value: Money.format(d.members.isEmpty ? 0 : summary.totalCents / Int64(d.members.count), currency: cur))
                        }
                        if let e = summary.largest {
                            Text("Spesa più alta: \(e.description.isEmpty ? d.categoryOf(e.category).name : e.description) · \(Money.format(e.amountCents, currency: cur))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }

                    if ms.count > 1 {
                        CardView(title: "Andamento mensile") {
                            let shown = Array(monthly.suffix(12))
                            let sel = shown.first { $0.month.description == selectedMonth } ?? shown.last
                            if let sel {
                                Text("\(sel.month.longLabel): \(Money.format(sel.cents, currency: cur))")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                            Chart(shown, id: \.month) { item in
                                BarMark(
                                    x: .value("Mese", item.month.description),
                                    y: .value("Totale", Double(max(0, item.cents)) / 100)
                                )
                                .foregroundStyle(item.month == sel?.month ? Color("GoldContainer").gradient : Color.accentColor.gradient)
                                .cornerRadius(6)
                            }
                            .chartXAxis {
                                AxisMarks { value in
                                    AxisValueLabel {
                                        if let s = value.as(String.self), let m = YearMonth(s) { Text(m.shortLabel).font(.caption2) }
                                    }
                                }
                            }
                            .chartYAxis(.hidden)
                            .chartXSelection(value: $selectedMonth)
                            .frame(height: 170)
                        }
                    }

                    CardView(title: "Per categoria") {
                        let items = summary.byCategory.filter { $0.cents > 0 }
                        let total = max(1, items.reduce(Int64(0)) { $0 + $1.cents })
                        HStack(alignment: .center, spacing: 16) {
                            Chart(items, id: \.key) { item in
                                SectorMark(angle: .value("Totale", Double(item.cents)), innerRadius: .ratio(0.62), angularInset: 1.2)
                                    .foregroundStyle(d.categoryOf(item.key).uiColor)
                            }
                            .chartLegend(.hidden)
                            .frame(width: 130, height: 130)
                            .overlay {
                                Text(Money.format(total, currency: cur).replacingOccurrences(of: ",00", with: ""))
                                    .font(.caption.weight(.semibold)).minimumScaleFactor(0.6).padding(24)
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(items.prefix(8), id: \.key) { item in
                                    HStack(spacing: 6) {
                                        Circle().fill(d.categoryOf(item.key).uiColor).frame(width: 9, height: 9)
                                        Text(d.categoryOf(item.key).name).font(.caption).lineLimit(1)
                                        Spacer()
                                        let pct = item.cents * 100 / total
                                        Text(pct == 0 ? "<1%" : "\(pct)%").font(.caption.weight(.medium))
                                    }
                                }
                            }
                        }
                        let maxCat = max(1, summary.byCategory.map(\.cents).max() ?? 1)
                        ForEach(summary.byCategory, id: \.key) { item in
                            let c = d.categoryOf(item.key)
                            HStack(spacing: 12) {
                                CategoryBadge(category: c, size: 32)
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(c.name).font(.subheadline)
                                        Spacer()
                                        Text(Money.format(item.cents, currency: cur)).font(.subheadline.weight(.medium))
                                    }
                                    HBar(fraction: Double(item.cents) / Double(maxCat), color: c.uiColor)
                                }
                            }
                        }
                    }

                    CardView(title: "Chi ha pagato cosa") {
                        let maxPaid = max(1, d.members.map { summary.paidBy[$0.id] ?? 0 }.max() ?? 1)
                        ForEach(d.members) { m in
                            let paid = summary.paidBy[m.id] ?? 0
                            HStack(spacing: 12) {
                                AvatarView(name: m.name, size: 32)
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(m.name).font(.subheadline)
                                        Spacer()
                                        Text(Money.format(paid, currency: cur)).font(.subheadline.weight(.medium))
                                    }
                                    HBar(fraction: Double(paid) / Double(maxPaid), color: .accentColor)
                                    Text("Quota di spesa: \(Money.format(summary.shareOf[m.id] ?? 0, currency: cur))")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    if period != .month {
                        CardView(title: "Mese per mese") {
                            ForEach(monthly.filter { $0.cents != 0 }.reversed(), id: \.month) { item in
                                LabeledContent(item.month.longLabel, value: Money.format(item.cents, currency: cur)).font(.subheadline)
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .refreshable { await model.refresh() }
    }
}
