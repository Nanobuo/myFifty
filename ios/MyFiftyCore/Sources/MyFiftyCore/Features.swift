import Foundation

// MARK: - Ricerca

/// Filtri della ricerca movimenti. Insiemi vuoti = nessun filtro su quel campo.
public struct ExpenseFilter: Equatable, Sendable {
    public enum Period: String, CaseIterable, Identifiable, Sendable {
        case all = "Sempre", thisMonth = "Questo mese", last3Months = "Ultimi 3 mesi", thisYear = "Quest'anno"
        public var id: String { rawValue }
    }

    public var query: String
    public var categories: Set<String>
    public var payers: Set<String>
    public var kinds: Set<ExpenseKind>
    public var period: Period

    public init(query: String = "", categories: Set<String> = [], payers: Set<String> = [],
                kinds: Set<ExpenseKind> = [], period: Period = .all) {
        self.query = query; self.categories = categories; self.payers = payers; self.kinds = kinds; self.period = period
    }

    public var isEmpty: Bool {
        query.trimmingCharacters(in: .whitespaces).isEmpty && categories.isEmpty && payers.isEmpty && kinds.isEmpty && period == .all
    }

    /// minuscolo e senza accenti: "Caffè" → "caffe"
    public static func normalize(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "it_IT")).lowercased()
    }

    public func matches(_ e: Expense, today: Day, categoryName: (String) -> String, memberName: (String) -> String) -> Bool {
        if !categories.isEmpty && !categories.contains(e.category) { return false }
        if !payers.isEmpty && !payers.contains(e.paidBy) { return false }
        if !kinds.isEmpty && !kinds.contains(e.kind) { return false }
        let now = today.yearMonth
        switch period {
        case .all: break
        case .thisMonth: if e.yearMonth != now { return false }
        case .last3Months: if e.yearMonth < now.minus(2) || e.yearMonth > now { return false }
        case .thisYear: if e.date.year != today.year { return false }
        }
        let tokens = Self.normalize(query).split(separator: " ").map(String.init).filter { !$0.isEmpty }
        if tokens.isEmpty { return true }
        let haystack = Self.normalize([
            e.description, e.notes ?? "", categoryName(e.category), memberName(e.paidBy), e.kind.label,
            Money.plain(e.amountCents), String(e.amountCents / 100),
        ].joined(separator: " "))
        return tokens.allSatisfy { haystack.contains($0) }
    }
}

public enum Search {
    public struct MonthGroup: Identifiable, Sendable {
        public let month: YearMonth
        public let expenses: [Expense]
        public let netCents: Int64
        public var id: String { month.description }
    }

    public struct Result: Sendable {
        public let groups: [MonthGroup]
        public let count: Int
        public let expenseCents: Int64
        public let refundCents: Int64
    }

    public static func run(_ expenses: [Expense], filter: ExpenseFilter, today: Day,
                           categoryName: (String) -> String, memberName: (String) -> String) -> Result {
        let hits = expenses.filter { filter.matches($0, today: today, categoryName: categoryName, memberName: memberName) }
            .sorted { $0.date > $1.date }
        let grouped = Dictionary(grouping: hits, by: \.yearMonth)
        let groups = grouped.keys.sorted(by: >).map { m in
            MonthGroup(month: m, expenses: grouped[m]!, netCents: grouped[m]!.reduce(0) { $0 + Ledger.netCost($1) })
        }
        return Result(
            groups: groups, count: hits.count,
            expenseCents: hits.filter { $0.kind == .expense }.reduce(0) { $0 + $1.amountCents },
            refundCents: hits.filter { $0.kind == .refund }.reduce(0) { $0 + $1.amountCents }
        )
    }
}

// MARK: - Offline

/// Modifica fatta sul telefono e non ancora inviata al server (gli id sono generati sul telefono:
/// riprovare è sicuro).
public enum PendingOp: Codable, Equatable, Sendable {
    case upsertExpense(ExpenseWrite)
    case deleteExpense(householdId: String, id: String)
    case upsertCategory(Category)
    case deleteCategory(householdId: String, key: String)

    public var householdId: String {
        switch self {
        case .upsertExpense(let w): w.householdId
        case .deleteExpense(let h, _): h
        case .upsertCategory(let c): c.householdId
        case .deleteCategory(let h, _): h
        }
    }
}

public enum Offline {
    /// Applica le modifiche in attesa ai dati (del server o della cache) per mostrarle subito.
    public static func apply(expenses: [Expense], categories: [Category], ops: [PendingOp],
                             householdId: String, me: String?) -> (expenses: [Expense], categories: [Category]) {
        var ex = expenses
        var cats = categories
        for op in ops where op.householdId == householdId {
            switch op {
            case .upsertExpense(let w):
                let e = Expense(id: w.id, householdId: w.householdId, kind: w.kind, description: w.description,
                                category: w.category, amountCents: w.amountCents, date: w.date, paidBy: w.paidBy,
                                splitAmong: w.splitAmong, recurring: w.recurring, notes: w.notes, updatedBy: me)
                if let i = ex.firstIndex(where: { $0.id == w.id }) { ex[i] = e } else { ex.append(e) }
            case .deleteExpense(_, let id):
                ex.removeAll { $0.id == id }
            case .upsertCategory(let c):
                if let i = cats.firstIndex(where: { $0.key == c.key }) { cats[i] = c } else { cats.append(c) }
            case .deleteCategory(_, let key):
                guard key != Category.other else { continue }
                cats.removeAll { $0.key == key }
                for i in ex.indices where ex[i].category == key { ex[i].category = Category.other }
            }
        }
        // ordinamento stabile per data decrescente
        let sortedEx = ex.enumerated().sorted { a, b in
            a.element.date != b.element.date ? a.element.date > b.element.date : a.offset < b.offset
        }.map(\.element)
        let sortedCats = cats.sorted { $0.position != $1.position ? $0.position < $1.position : $0.name.lowercased() < $1.name.lowercased() }
        return (sortedEx, sortedCats)
    }

    public static func pendingExpenseIds(_ ops: [PendingOp]) -> Set<String> {
        Set(ops.compactMap { if case .upsertExpense(let w) = $0 { return w.id } else { return nil } })
    }
}

// MARK: - Registro attività

/// Una riga del registro attività (tabella `activity`).
public struct Activity: Codable, Identifiable, Sendable {
    public let id: Int64
    public let householdId: String
    public let actor: String?
    public let actorName: String
    public let action: String
    public let kind: String?
    public let description: String?
    public let amountCents: Int64?
    public let oldAmountCents: Int64?
    public let createdAt: String

    public init(id: Int64, householdId: String, actor: String?, actorName: String, action: String, kind: String?,
                description: String?, amountCents: Int64?, oldAmountCents: Int64?, createdAt: String) {
        self.id = id; self.householdId = householdId; self.actor = actor; self.actorName = actorName
        self.action = action; self.kind = kind; self.description = description
        self.amountCents = amountCents; self.oldAmountCents = oldAmountCents; self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, actor, action, kind, description
        case householdId = "household_id"
        case actorName = "actor_name"
        case amountCents = "amount_cents"
        case oldAmountCents = "old_amount_cents"
        case createdAt = "created_at"
    }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int64.self, forKey: .id)
        householdId = try c.decode(String.self, forKey: .householdId)
        actor = try c.decodeIfPresent(String.self, forKey: .actor)
        actorName = try c.decodeIfPresent(String.self, forKey: .actorName) ?? ""
        action = try c.decode(String.self, forKey: .action)
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
        description = try c.decodeIfPresent(String.self, forKey: .description)
        amountCents = try c.decodeIfPresent(Int64.self, forKey: .amountCents)
        oldAmountCents = try c.decodeIfPresent(Int64.self, forKey: .oldAmountCents)
        createdAt = try c.decode(String.self, forKey: .createdAt)
    }

    /// Testo della notifica, es. "Bruno ha aggiunto «Spesa» · 86,40 €" (uguale ad Android).
    public func message(currency: String = "EUR") -> String {
        let who = actorName.trimmingCharacters(in: .whitespaces).isEmpty ? "Un membro" : actorName
        let what: String = {
            if let d = description, !d.trimmingCharacters(in: .whitespaces).isEmpty { return "«\(d)»" }
            switch kind { case "refund": return "un rimborso"; case "settlement": return "un saldo"; default: return "una spesa" }
        }()
        let amount = amountCents.map { " · " + Money.format($0, currency: currency) } ?? ""
        switch action {
        case "expense_added": return kind == "settlement" ? "\(who) ha registrato un saldo\(amount)" : "\(who) ha aggiunto \(what)\(amount)"
        case "expense_updated":
            if let o = oldAmountCents, let n = amountCents, o != n {
                return "\(who) ha modificato \(what): \(Money.format(o, currency: currency)) → \(Money.format(n, currency: currency))"
            }
            return "\(who) ha modificato \(what)"
        case "expense_deleted": return "\(who) ha eliminato \(what)\(amount)"
        case "member_joined": return "\(who) è entrato nella casa"
        case "member_left": return "\(who) ha lasciato la casa"
        default: return "\(who) ha fatto una modifica"
        }
    }
}
