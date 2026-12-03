import SwiftUI
import MyFiftyCore

/// Ricerca su tutti i movimenti, con filtri per periodo, categoria, chi ha pagato e tipo.
struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Binding var editor: EditorTarget?
    @State private var filter = ExpenseFilter()

    var body: some View {
        Group {
            if let d = model.data { content(d) } else { ProgressView() }
        }
        .background(Color.appBackground)
        .navigationTitle("Cerca")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $filter.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Cerca movimenti")
    }

    private func content(_ d: HouseholdData) -> some View {
        let result = Search.run(d.expenses, filter: filter, today: model.today(),
                                categoryName: { d.categoryOf($0).name }, memberName: { d.nameOf($0) })
        let pendingIds = Offline.pendingExpenseIds(model.pending)
        let cur = d.currency

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Menu {
                            Picker("Periodo", selection: $filter.period) {
                                ForEach(ExpenseFilter.Period.allCases) { Text($0.rawValue).tag($0) }
                            }
                        } label: { FilterChipLabel(text: filter.period.rawValue, active: filter.period != .all) }

                        multiMenu("Categoria", selection: $filter.categories, options: d.categories.map { ($0.key, $0.name) })
                        multiMenu("Pagato da", selection: $filter.payers, options: d.members.map { ($0.id, $0.name) })

                        Menu {
                            ForEach([(ExpenseKind.expense, "Spese"), (.refund, "Rimborsi"), (.settlement, "Saldi")], id: \.0) { item in
                                Button {
                                    if filter.kinds.contains(item.0) { filter.kinds.remove(item.0) } else { filter.kinds.insert(item.0) }
                                } label: {
                                    if filter.kinds.contains(item.0) { Label(item.1, systemImage: "checkmark") } else { Text(item.1) }
                                }
                            }
                        } label: {
                            FilterChipLabel(text: filter.kinds.isEmpty ? "Tipo" : "Tipo (\(filter.kinds.count))", active: !filter.kinds.isEmpty)
                        }

                        if !filter.isEmpty {
                            Button("Azzera") { filter = ExpenseFilter() }.font(.subheadline)
                        }
                    }
                    .padding(.vertical, 2)
                }

                if result.count == 0 {
                    EmptyStateView(title: filter.isEmpty ? "Nessun movimento" : "Nessun risultato",
                                   subtitle: filter.isEmpty ? "Non ci sono ancora movimenti in questa casa." : "Prova a cambiare parole o filtri.")
                } else {
                    CardView {
                        Text(result.count == 1 ? "1 movimento" : "\(result.count) movimenti").font(.headline)
                        HStack {
                            StatTile(label: "Spese", value: Money.format(result.expenseCents, currency: cur))
                            if result.refundCents > 0 { StatTile(label: "Rimborsi", value: Money.format(result.refundCents, currency: cur)) }
                        }
                    }
                    ForEach(result.groups) { g in
                        HStack {
                            Text(g.month.longLabel)
                            Spacer()
                            Text(Money.format(g.netCents, currency: cur))
                        }
                        .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                        .padding(.top, 10).padding(.horizontal, 4)
                        ForEach(g.expenses) { e in
                            Button { editor = EditorTarget(expense: e, month: e.yearMonth) } label: {
                                ExpenseRow(expense: e, data: d, me: model.myId, pending: pendingIds.contains(e.id), showDate: true)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func multiMenu(_ label: String, selection: Binding<Set<String>>, options: [(String, String)]) -> some View {
        let sel = selection.wrappedValue
        let text: String = switch sel.count {
        case 0: label
        case 1: options.first { sel.contains($0.0) }?.1 ?? label
        default: "\(label) (\(sel.count))"
        }
        return Menu {
            ForEach(options, id: \.0) { item in
                Button {
                    if selection.wrappedValue.contains(item.0) { selection.wrappedValue.remove(item.0) } else { selection.wrappedValue.insert(item.0) }
                } label: {
                    if sel.contains(item.0) { Label(item.1, systemImage: "checkmark") } else { Text(item.1) }
                }
            }
        } label: { FilterChipLabel(text: text, active: !sel.isEmpty) }
    }
}

private struct FilterChipLabel: View {
    let text: String
    let active: Bool
    var body: some View {
        HStack(spacing: 4) {
            Text(text).lineLimit(1)
            Image(systemName: "chevron.down").font(.caption2.weight(.semibold))
        }
        .font(.subheadline)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(active ? Color.goldContainer : Color.clear, in: Capsule())
        .overlay(Capsule().strokeBorder(active ? Color.clear : Color.secondary.opacity(0.35)))
        .foregroundStyle(active ? Color.onGoldContainer : Color.primary)
        .fixedSize()
    }
}
