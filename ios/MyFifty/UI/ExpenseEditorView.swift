import SwiftUI
import MyFiftyCore

struct ExpenseEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let existing: Expense?
    let month: YearMonth

    @State private var isRefund = false
    @State private var amount = ""
    @State private var description = ""
    @State private var category = MyFiftyCore.Category.other
    @State private var date = Date()
    @State private var paidBy = ""
    @State private var split: Set<String> = []
    @State private var recipient = ""
    @State private var recurring = false
    @State private var notes = ""
    @State private var newCategory = false
    @State private var confirmDelete = false
    @State private var loaded = false

    /// I saldi tra membri nascono dalla scheda di fine mese; qui si possono solo correggere.
    private var isSettlement: Bool { existing?.kind == .settlement }
    private var kind: ExpenseKind { isSettlement ? .settlement : isRefund ? .refund : .expense }

    var body: some View {
        NavigationStack {
            if let d = model.data {
                form(d)
                    .onAppear { if !loaded { load(d); loaded = true } }
            }
        }
    }

    private func load(_ d: HouseholdData) {
        let me = model.myId ?? d.members.first?.id ?? ""
        if let e = existing {
            isRefund = e.kind == .refund
            amount = Money.plain(e.amountCents)
            description = e.description
            category = e.category
            date = e.date.date()
            paidBy = e.paidBy
            split = Set(e.splitAmong)
            recipient = e.kind == .settlement ? (e.splitAmong.first ?? "") : (d.memberIds.first { $0 != me } ?? me)
            recurring = e.recurring
            notes = e.notes ?? ""
        } else {
            category = d.categories.first { !$0.isOther }?.key ?? MyFiftyCore.Category.other
            let today = model.today()
            date = (month == today.yearMonth ? today : month.atDay(1)).date()
            paidBy = me
            split = Set(d.memberIds)
            recipient = d.memberIds.first { $0 != me } ?? me
        }
    }

    private func form(_ d: HouseholdData) -> some View {
        let cents = Money.parse(amount)
        let participants = isSettlement ? [recipient] : d.memberIds.filter { split.contains($0) }
        let valid = (cents ?? 0) > 0 && !participants.isEmpty && !paidBy.isEmpty && !(isSettlement && recipient == paidBy)
        let me = model.myId

        return Form {
            if isSettlement {
                Section { Text("Pagamento registrato per pareggiare i conti di fine mese.").font(.footnote).foregroundStyle(.secondary) }
            }
            Section {
                HStack {
                    TextField("Importo", text: $amount)
                        .keyboardType(.decimalPad)
                        .font(.system(size: 30, weight: .semibold))
                        .onChange(of: amount) { _, v in
                            let clean = String(v.filter { $0.isNumber || $0 == "," || $0 == "." }.prefix(12))
                            if clean != v { amount = clean }
                        }
                    Text(d.currency == "EUR" ? "€" : d.currency).font(.title2).foregroundStyle(.secondary)
                }
                TextField(isSettlement ? "Descrizione (facoltativa)" : "Descrizione (es. Spesa Esselunga)", text: $description)
                    .onChange(of: description) { _, v in if v.count > 120 { description = String(v.prefix(120)) } }
                DatePicker("Data", selection: $date, displayedComponents: .date)
                    .environment(\.locale, Locale(identifier: "it_IT"))
            }

            if !isSettlement {
                Section {
                    Toggle(isOn: $isRefund) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("È un rimborso")
                                Text("Soldi ricevuti (es. conguaglio di una bolletta, reso) da dividere tra i membri.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: "arrow.uturn.backward") }
                    }
                }

                Section("Categoria") {
                    FlowLayout(spacing: 8) {
                        ForEach(d.categories) { c in
                            Chip(label: c.name, symbol: c.symbol, tint: c.uiColor, selected: category == c.key) { category = c.key }
                        }
                        Button { newCategory = true } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "plus")
                                Text("Nuova").lineLimit(1)
                            }
                            .font(.subheadline)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.35)))
                            .fixedSize()
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                }
            }

            Section(isSettlement ? "Da" : isRefund ? "Ricevuto da" : "Pagato da") {
                FlowLayout(spacing: 8) {
                    ForEach(d.members) { m in
                        Chip(label: m.id == me ? "\(m.name) (tu)" : m.name, selected: paidBy == m.id) { paidBy = m.id }
                    }
                }
                .padding(.vertical, 4)
            }

            if isSettlement {
                Section("A") {
                    FlowLayout(spacing: 8) {
                        ForEach(d.members.filter { $0.id != paidBy }) { m in
                            Chip(label: m.name, selected: recipient == m.id) { recipient = m.id }
                        }
                    }
                    .padding(.vertical, 4)
                }
            } else {
                Section {
                    FlowLayout(spacing: 8) {
                        ForEach(d.members) { m in
                            Chip(label: m.name, selected: split.contains(m.id)) {
                                if split.contains(m.id) { split.remove(m.id) } else { split.insert(m.id) }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    if let c = cents, c > 0, !participants.isEmpty {
                        ForEach(Ledger.split(c, among: participants).sorted { d.nameOf($0.key) < d.nameOf($1.key) }, id: \.key) { entry in
                            LabeledContent(d.nameOf(entry.key), value: Money.format(entry.value, currency: d.currency))
                        }
                    }
                } header: {
                    HStack {
                        Text(isRefund ? "Spetta a" : "Diviso tra")
                        Spacer()
                        Button(split.count == d.members.count ? "Nessuno" : "Tutti") {
                            split = split.count == d.members.count ? [] : Set(d.memberIds)
                        }
                        .font(.caption.weight(.semibold))
                        .textCase(nil)
                    }
                }

                Section {
                    Toggle(isOn: $recurring) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Spesa ricorrente")
                            Text("Ogni mese ti verrà proposto di ricopiarla (es. affitto, internet).")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("Note") {
                TextField("Note", text: $notes, axis: .vertical).lineLimit(2...6)
            }

            if let e = existing {
                Section {
                    if let by = e.updatedBy {
                        Text("Ultima modifica di \(d.nameOf(by))").font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Elimina movimento", role: .destructive) { confirmDelete = true }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.appBackground)
        .navigationTitle(isSettlement ? "Saldo tra membri" : existing == nil ? "Nuova spesa" : "Modifica")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                if model.busy { ProgressView() } else {
                    Button("Salva") { save(d, cents: cents ?? 0, participants: participants) }.disabled(!valid)
                }
            }
        }
        .sheet(isPresented: $newCategory) {
            CategoryEditorView(initial: nil, existingNames: d.categories.map(\.name)) { key in category = key }
        }
        .confirmationDialog("Eliminare il movimento?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Elimina", role: .destructive) {
                Task { if let e = existing, await model.deleteExpense(id: e.id) { dismiss() } }
            }
        } message: { Text("L'operazione non si può annullare e sparirà anche per gli altri membri.") }
    }

    private func save(_ d: HouseholdData, cents: Int64, participants: [String]) {
        let trimmed = description.trimmingCharacters(in: .whitespaces)
        let w = ExpenseWrite(
            id: existing?.id ?? UUID().uuidString.lowercased(),
            householdId: d.household.id,
            kind: kind,
            description: trimmed.isEmpty && kind == .settlement ? "Saldo" : trimmed,
            category: kind == .settlement ? MyFiftyCore.Category.other : category,
            amountCents: cents,
            date: Day(date: date),
            paidBy: paidBy,
            splitAmong: participants,
            recurring: recurring && kind != .settlement,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        Task { if await model.saveExpense(w, isNew: existing == nil) { dismiss() } }
    }
}

/// Crea o modifica una categoria: nome, icona e colore.
struct CategoryEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let initial: MyFiftyCore.Category?
    let existingNames: [String]
    var onSaved: (String) -> Void = { _ in }

    @State private var name = ""
    @State private var icon = "tag"
    @State private var color = MyFiftyCore.Category.palette[0]
    @State private var confirmDelete = false

    private var duplicate: Bool {
        let n = name.trimmingCharacters(in: .whitespaces)
        return existingNames.contains { $0.caseInsensitiveCompare(n) == .orderedSame && $0.caseInsensitiveCompare(initial?.name ?? "") != .orderedSame }
    }
    private var preview: MyFiftyCore.Category {
        var c = initial ?? MyFiftyCore.Category(key: MyFiftyCore.Category.newKey(), name: "")
        c.name = name; c.icon = icon; c.color = color
        return c
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        CategoryBadge(category: preview, size: 44)
                        TextField("Nome", text: $name)
                            .onChange(of: name) { _, v in if v.count > 40 { name = String(v.prefix(40)) } }
                    }
                    if duplicate { Text("Esiste già una categoria con questo nome").font(.caption).foregroundStyle(Color.negative) }
                }
                Section("Icona") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 10) {
                        ForEach(CategoryIcons.all, id: \.key) { item in
                            Button { icon = item.key } label: {
                                Image(systemName: item.symbol)
                                    .frame(width: 40, height: 40)
                                    .foregroundStyle(icon == item.key ? preview.uiColor : .secondary)
                                    .background(icon == item.key ? preview.uiColor.opacity(0.22) : .clear, in: Circle())
                                    .overlay(Circle().strokeBorder(icon == item.key ? preview.uiColor : Color.secondary.opacity(0.3)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section("Colore") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 10) {
                        ForEach(MyFiftyCore.Category.palette, id: \.self) { hex in
                            Button { color = hex } label: {
                                Circle().fill(Color(hex: hex)).frame(width: 36, height: 36)
                                    .overlay {
                                        if hex.caseInsensitiveCompare(color) == .orderedSame {
                                            Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
                if let initial, !initial.isOther {
                    Section {
                        Button("Elimina categoria", role: .destructive) { confirmDelete = true }
                    } footer: { Text("I movimenti di questa categoria passeranno ad \"Altro\".") }
                }
            }
            .navigationTitle(initial == nil ? "Nuova categoria" : "Modifica categoria")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") {
                        Task {
                            if let key = await model.saveCategory(preview) { onSaved(key); dismiss() }
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || duplicate || model.busy)
                }
            }
            .confirmationDialog("Eliminare la categoria?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Elimina", role: .destructive) {
                    Task { if let initial { await model.deleteCategory(initial.key) }; dismiss() }
                }
            } message: { Text("I suoi movimenti passeranno ad \"Altro\".") }
            .onAppear {
                if let initial { name = initial.name; icon = initial.icon; color = initial.color }
            }
        }
    }
}
