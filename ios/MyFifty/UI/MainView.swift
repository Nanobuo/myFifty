import SwiftUI
import MyFiftyCore

/// Movimento da aprire nell'editor (nuovo o esistente).
struct EditorTarget: Identifiable {
    let id = UUID()
    let expense: Expense?
    let month: YearMonth
}

struct MainView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0
    @State private var month = YearMonth.current()
    @State private var editor: EditorTarget?
    @State private var addHousehold = false
    @State private var showSearch = false

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                MonthView(month: $month, editor: $editor)
                    .toolbar {
                        householdMenu
                        ToolbarItem(placement: .topBarTrailing) {
                            NavigationLink { SearchView(editor: $editor) } label: { Image(systemName: "magnifyingglass") }
                                .accessibilityLabel("Cerca movimenti")
                        }
                    }
            }
                .tabItem { Label("Movimenti", systemImage: "list.bullet.rectangle") }.tag(0)
            NavigationStack { StatsView().toolbar { householdMenu } }
                .tabItem { Label("Statistiche", systemImage: "chart.bar") }.tag(1)
            NavigationStack { SettingsView(addHousehold: $addHousehold).toolbar { householdMenu } }
                .tabItem { Label("Altro", systemImage: "gearshape") }.tag(2)
        }
        .sheet(item: $editor) { t in ExpenseEditorView(existing: t.expense, month: t.month) }
        .sheet(isPresented: $addHousehold) { HouseholdSetupView(isSheet: true) }
        .sheet(isPresented: $showSearch) { NavigationStack { SearchView(editor: $editor) } }
        .onChange(of: scenePhase) { _, phase in
            // al ritorno in primo piano ricarica (il realtime potrebbe essersi disconnesso)
            if phase == .active { Task { await model.refresh(spinner: false) } }
        }
        .onAppear {
            // screenshot automatici: -demoTab N, -demoEditor
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-demoTab"), i + 1 < args.count, let n = Int(args[i + 1]) { tab = n }
            if args.contains("-demoEditor") { editor = EditorTarget(expense: nil, month: month) }
            if args.contains("-demoSearch") { showSearch = true }
        }
    }

    @ToolbarContentBuilder
    private var householdMenu: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Menu {
                ForEach(model.households ?? []) { h in
                    Button { model.selectHousehold(h.id) } label: {
                        if h.id == model.data?.household.id { Label(h.name, systemImage: "checkmark") } else { Text(h.name) }
                    }
                }
                Divider()
                Button { addHousehold = true } label: { Label("Crea o entra in un'altra casa", systemImage: "plus") }
            } label: {
                HStack(spacing: 8) {
                    LogoView(size: 28)
                    Text(model.data?.household.name ?? "myFifty").font(.headline).foregroundStyle(.primary).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            .tint(.primary)
        }
    }
}

struct MonthView: View {
    @Environment(AppModel.self) private var model
    @Binding var month: YearMonth
    @Binding var editor: EditorTarget?

    var body: some View {
        Group {
            if let d = model.data {
                content(d)
            } else {
                ProgressView()
            }
        }
        .background(Color.appBackground)
        .navigationBarTitleDisplayMode(.inline)
        .overlay(alignment: .bottomTrailing) {
            Button { editor = EditorTarget(expense: nil, month: month) } label: {
                Label("Aggiungi", systemImage: "plus")
                    .font(.headline)
                    .padding(.horizontal, 20).padding(.vertical, 16)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .foregroundStyle(Color.appBackground)
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
            }
            .padding(20)
        }
    }

    private func content(_ d: HouseholdData) -> some View {
        let me = model.myId
        let monthExpenses = d.expenses.filter { $0.yearMonth == month }
        let summary = Ledger.summary(monthExpenses)
        let monthBalance = me.flatMap { Ledger.balances(monthExpenses)[$0] } ?? 0
        let pending = Recurring.pending(d.expenses, target: month)
        let byDay = Dictionary(grouping: monthExpenses, by: \.date).sorted { $0.key > $1.key }
        let settle: (YearMonth, [Ledger.Transfer])? = {
            guard let target = MonthlySettlement.monthToSettle(d.expenses, members: d.memberIds, today: model.today()),
                  month == model.today().yearMonth || month == target else { return nil }
            let t = MonthlySettlement.transfers(d.expenses, month: target, members: d.memberIds)
            return t.isEmpty ? nil : (target, t)
        }()

        let pendingIds = Offline.pendingExpenseIds(model.pending)

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if model.offline || !model.pending.isEmpty {
                    SyncBanner(offline: model.offline, pendingCount: model.pending.count)
                }
                HStack {
                    Button { month = month.minus(1) } label: { Image(systemName: "chevron.left").padding(10) }
                    Spacer()
                    Text(month.longLabel).font(.headline).onTapGesture { month = .current() }
                    Spacer()
                    Button { month = month.plus(1) } label: { Image(systemName: "chevron.right").padding(10) }
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Spese del mese").font(.subheadline.weight(.medium))
                    Text(Money.format(summary.totalCents, currency: d.currency)).font(.system(size: 38, weight: .regular))
                    HStack {
                        StatTile(label: "La tua quota", value: Money.format(me.flatMap { summary.shareOf[$0] } ?? 0, currency: d.currency),
                                 color: .onPrimaryContainer)
                        StatTile(label: "Hai pagato", value: Money.format(me.flatMap { summary.paidBy[$0] } ?? 0, currency: d.currency),
                                 color: .onPrimaryContainer)
                        StatTile(label: "Saldo mese", value: Money.formatSigned(monthBalance, currency: d.currency),
                                 color: monthBalance == 0 ? .onPrimaryContainer : balanceColor(monthBalance))
                    }
                }
                .foregroundStyle(Color.onPrimaryContainer)
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primaryContainer, in: RoundedRectangle(cornerRadius: 28, style: .continuous))

                if let settle {
                    SettlementCard(month: settle.0, transfers: settle.1, data: d)
                }

                if !pending.isEmpty {
                    HStack(spacing: 12) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pending.count == 1 ? "1 spesa ricorrente da aggiungere" : "\(pending.count) spese ricorrenti da aggiungere")
                                .font(.subheadline.weight(.semibold))
                            Text(pending.map { $0.description.isEmpty ? d.categoryOf($0.category).name : $0.description }.joined(separator: ", "))
                                .font(.caption).lineLimit(2)
                        }
                        Spacer()
                        Button("Aggiungi") { Task { await model.addRecurring(month) } }.buttonStyle(.bordered)
                    }
                    .foregroundStyle(Color.onGoldContainer)
                    .padding(16)
                    .background(Color.goldContainer, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }

                if monthExpenses.isEmpty {
                    EmptyStateView(title: "Nessun movimento a \(month.monthName)",
                                   subtitle: "Tocca \"Aggiungi\" per registrare una spesa o un rimborso.")
                }

                ForEach(byDay, id: \.key) { entry in
                    Text(dayLabel(entry.key)).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                        .padding(.top, 10).padding(.leading, 4)
                    ForEach(entry.value) { e in
                        Button { editor = EditorTarget(expense: e, month: month) } label: {
                            ExpenseRow(expense: e, data: d, me: me, pending: pendingIds.contains(e.id))
                        }
                            .buttonStyle(.plain)
                    }
                }
                Color.clear.frame(height: 90)
            }
            .padding(.horizontal, 16)
        }
        .refreshable { await model.refresh() }
    }

    private func dayLabel(_ day: Day) -> String {
        let today = model.today()
        if day == today { return "Oggi" }
        if day == today.adding(days: -1) { return "Ieri" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "it_IT")
        f.dateFormat = "EEEE d MMMM"
        return f.string(from: day.date()).capitalized(with: Locale(identifier: "it_IT"))
    }
}

struct ExpenseRow: View {
    let expense: Expense
    let data: HouseholdData
    let me: String?
    var pending = false
    var showDate = false

    var body: some View {
        let e = expense
        let cur = data.currency
        let myEffect = me.flatMap { Ledger.effect(e)[$0] } ?? 0
        HStack(spacing: 12) {
            switch e.kind {
            case .settlement: CategoryBadge(category: data.categoryOf(MyFiftyCore.Category.other), symbol: "hands.clap")
            case .refund: CategoryBadge(category: data.categoryOf(e.category), symbol: "arrow.uturn.backward")
            case .expense: CategoryBadge(category: data.categoryOf(e.category))
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if e.recurring { Image(systemName: "arrow.triangle.2.circlepath").font(.caption2).foregroundStyle(.secondary) }
                    if pending {
                        Image(systemName: "icloud.and.arrow.up").font(.caption2).foregroundStyle(Color.accentColor)
                            .accessibilityLabel("Non ancora sincronizzato")
                    }
                }
                Text(showDate ? "\(shortDate(e.date)) · \(subtitle)" : subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text((e.kind == .refund ? "−" : "") + Money.format(e.amountCents, currency: cur))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(e.kind == .refund ? Color.positive : Color.primary)
                if myEffect != 0 {
                    Text(myEffect > 0 ? "ti spettano \(Money.format(myEffect, currency: cur))" : "devi \(Money.format(-myEffect, currency: cur))")
                        .font(.caption2).foregroundStyle(balanceColor(myEffect))
                }
            }
        }
        .padding(12)
        .background(Color.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(Rectangle())
    }

    private func shortDate(_ d: Day) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "it_IT")
        f.dateFormat = "d MMM"
        return f.string(from: d.date())
    }

    private var title: String {
        switch expense.kind {
        case .settlement: "\(data.nameOf(expense.paidBy)) → \(data.nameOf(expense.splitAmong.first ?? ""))"
        default: expense.description.isEmpty ? data.categoryOf(expense.category).name : expense.description
        }
    }

    private var subtitle: String {
        let payer = expense.paidBy == me ? "te" : data.nameOf(expense.paidBy)
        switch expense.kind {
        case .expense:
            return "Pagato da \(payer) · " + (expense.splitAmong.count == data.members.count ? "diviso tra tutti" : "diviso tra \(expense.splitAmong.count)")
        case .refund:
            return "Rimborso ricevuto da \(payer)"
        case .settlement:
            return expense.description.isEmpty || expense.description == "Saldo" ? "Saldo di fine mese" : expense.description
        }
    }
}

/// Saldo di fine mese: i pagamenti minimi per pareggiare i conti.
struct SettlementCard: View {
    @Environment(AppModel.self) private var model
    let month: YearMonth
    let transfers: [Ledger.Transfer]
    let data: HouseholdData
    @State private var confirm: Ledger.Transfer?

    var body: some View {
        let me = model.myId
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "hands.clap").font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Saldo di \(month.monthName)").font(.headline)
                    Text(month == model.today().yearMonth ? "Il mese sta finendo: ecco come pareggiare i conti."
                                                          : "Il mese è finito: ecco come pareggiare i conti.")
                        .font(.caption)
                }
            }
            ForEach(Array(transfers.enumerated()), id: \.offset) { i, t in
                if i > 0 { Divider().overlay(Color.onGoldContainer.opacity(0.2)) }
                HStack(spacing: 6) {
                    AvatarView(name: data.nameOf(t.from), size: 30)
                    Image(systemName: "arrow.right").font(.caption)
                    AvatarView(name: data.nameOf(t.to), size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.from == me ? "Devi dare a \(data.nameOf(t.to))"
                             : t.to == me ? "\(data.nameOf(t.from)) ti deve dare"
                             : "\(data.nameOf(t.from)) → \(data.nameOf(t.to))")
                            .font(.subheadline.weight(t.from == me || t.to == me ? .semibold : .regular))
                        Text(Money.format(t.amountCents, currency: data.currency)).font(.headline)
                    }
                    .padding(.leading, 6)
                    Spacer()
                    if data.member(t.from) != nil && data.member(t.to) != nil {
                        Button("Pagato") { confirm = t }.buttonStyle(.bordered)
                    }
                }
            }
        }
        .foregroundStyle(Color.onGoldContainer)
        .padding(18)
        .background(Color.goldContainer, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .confirmationDialog("Segnare come pagato?", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                            titleVisibility: .visible, presenting: confirm) { t in
            Button("Registra") { Task { await model.recordTransfer(t, month: month) } }
            Button("Annulla", role: .cancel) {}
        } message: { t in
            Text("Verrà registrato un saldo di \(Money.format(t.amountCents, currency: data.currency)) da \(data.nameOf(t.from)) a \(data.nameOf(t.to)) nel mese di \(month.monthName).")
        }
    }
}

/// "Offline · 2 modifiche in attesa" / "Sincronizzazione in corso…"
struct SyncBanner: View {
    let offline: Bool
    let pendingCount: Int
    var body: some View {
        let n = pendingCount == 1 ? "1 modifica" : "\(pendingCount) modifiche"
        HStack(spacing: 12) {
            Image(systemName: offline ? "icloud.slash" : "icloud.and.arrow.up")
            Text(offline && pendingCount == 0 ? "Sei offline: vedi i dati salvati sul telefono"
                 : offline ? "Offline · \(n) in attesa di sincronizzazione"
                 : "Sincronizzazione di \(n)…")
                .font(.footnote)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Color.surfaceHigh, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
