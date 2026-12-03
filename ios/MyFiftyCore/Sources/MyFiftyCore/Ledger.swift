import Foundation

/// Calcoli su divisioni, saldi e statistiche (stessa logica dell'app Android).
public enum Ledger {

    /// Divide l'importo in parti uguali; i centesimi avanzati vanno ai primi id in ordine,
    /// così tutti i dispositivi calcolano le stesse quote.
    public static func split(_ amountCents: Int64, among participants: [String]) -> [String: Int64] {
        let ids = Array(Set(participants)).sorted()
        guard !ids.isEmpty else { return [:] }
        let n = Int64(ids.count)
        let base = amountCents / n
        let rest = Int(amountCents % n)
        var out: [String: Int64] = [:]
        for (i, id) in ids.enumerated() { out[id] = base + (i < rest ? 1 : 0) }
        return out
    }

    /// Effetto di un movimento sul saldo di ciascuno: positivo = gli altri gli devono soldi.
    public static func effect(_ e: Expense) -> [String: Int64] {
        var out: [String: Int64] = [:]
        switch e.kind {
        case .expense, .settlement:
            out[e.paidBy, default: 0] += e.amountCents
            for (id, s) in split(e.amountCents, among: e.splitAmong) { out[id, default: 0] -= s }
        case .refund:
            out[e.paidBy, default: 0] -= e.amountCents
            for (id, s) in split(e.amountCents, among: e.splitAmong) { out[id, default: 0] += s }
        }
        return out
    }

    public static func balances(_ expenses: [Expense], members: [String] = []) -> [String: Int64] {
        var out: [String: Int64] = [:]
        for m in members { out[m] = 0 }
        for e in expenses { for (id, v) in effect(e) { out[id, default: 0] += v } }
        return out
    }

    public struct Transfer: Hashable, Sendable {
        public let from: String
        public let to: String
        public let amountCents: Int64
        public init(from: String, to: String, amountCents: Int64) { self.from = from; self.to = to; self.amountCents = amountCents }
    }

    /// Suggerisce il minor numero (circa) di pagamenti per azzerare i saldi.
    public static func settleUp(_ balances: [String: Int64]) -> [Transfer] {
        func sorted(_ l: [(String, Int64)]) -> [(String, Int64)] {
            l.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
        }
        var debtors = sorted(balances.filter { $0.value < 0 }.map { ($0.key, -$0.value) })
        var creditors = sorted(balances.filter { $0.value > 0 }.map { ($0.key, $0.value) })
        var result: [Transfer] = []
        var i = 0, j = 0
        while i < debtors.count && j < creditors.count {
            let x = min(debtors[i].1, creditors[j].1)
            if x > 0 { result.append(Transfer(from: debtors[i].0, to: creditors[j].0, amountCents: x)) }
            debtors[i].1 -= x; creditors[j].1 -= x
            if debtors[i].1 == 0 { i += 1 }
            if creditors[j].1 == 0 { j += 1 }
        }
        return result
    }

    /// Costo netto per la casa (spese − rimborsi; i saldi tra membri non contano).
    public static func netCost(_ e: Expense) -> Int64 {
        switch e.kind {
        case .expense: e.amountCents
        case .refund: -e.amountCents
        case .settlement: 0
        }
    }

    public struct Summary: Sendable {
        public let totalCents: Int64
        /// chiave categoria → totale netto, in ordine decrescente
        public let byCategory: [(key: String, cents: Int64)]
        /// quanto ciascuno ha effettivamente pagato (spese pagate − rimborsi incassati)
        public let paidBy: [String: Int64]
        /// la quota di costo di ciascuno
        public let shareOf: [String: Int64]
        public let count: Int
        public let largest: Expense?
    }

    public static func summary(_ expenses: [Expense]) -> Summary {
        let costs = expenses.filter { $0.kind != .settlement }
        var byCat: [String: Int64] = [:]
        var paid: [String: Int64] = [:]
        var share: [String: Int64] = [:]
        for e in costs {
            byCat[e.category, default: 0] += netCost(e)
            let sign: Int64 = e.kind == .refund ? -1 : 1
            paid[e.paidBy, default: 0] += sign * e.amountCents
            for (id, s) in split(e.amountCents, among: e.splitAmong) { share[id, default: 0] += sign * s }
        }
        let cats = byCat.filter { $0.value != 0 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .map { (key: $0.key, cents: $0.value) }
        return Summary(
            totalCents: costs.reduce(0) { $0 + netCost($1) },
            byCategory: cats, paidBy: paid, shareOf: share, count: costs.count,
            largest: costs.filter { $0.kind == .expense }.max { $0.amountCents < $1.amountCents }
        )
    }

    public static func monthlyTotals(_ expenses: [Expense], months: [YearMonth]) -> [(month: YearMonth, cents: Int64)] {
        var grouped: [YearMonth: Int64] = [:]
        for e in expenses { grouped[e.yearMonth, default: 0] += netCost(e) }
        return months.map { (month: $0, cents: grouped[$0] ?? 0) }
    }
}

/// Saldo di fine mese: chi deve dare cosa a chi, considerando tutto fino all'ultimo giorno del mese.
public enum MonthlySettlement {
    public static func closingBalances(_ expenses: [Expense], month: YearMonth, members: [String]) -> [String: Int64] {
        Ledger.balances(expenses.filter { $0.yearMonth <= month }, members: members)
    }

    public static func transfers(_ expenses: [Expense], month: YearMonth, members: [String]) -> [Ledger.Transfer] {
        Ledger.settleUp(closingBalances(expenses, month: month, members: members))
    }

    /// Mese da proporre: il corrente negli ultimi `lastDays` giorni, il precedente nei primi
    /// `firstDays` giorni se non è in pari; altrimenti nil.
    public static func monthToSettle(_ expenses: [Expense], members: [String], today: Day,
                                     lastDays: Int = 3, firstDays: Int = 10) -> YearMonth? {
        let current = today.yearMonth
        if today.day > current.lengthOfMonth - lastDays,
           !transfers(expenses, month: current, members: members).isEmpty { return current }
        let prev = current.minus(1)
        if today.day <= firstDays, !transfers(expenses, month: prev, members: members).isEmpty { return prev }
        return nil
    }
}

public enum Recurring {
    private struct Key: Hashable { let kind: ExpenseKind; let category: String; let description: String }
    private static func key(_ e: Expense) -> Key {
        Key(kind: e.kind, category: e.category, description: e.description.trimmingCharacters(in: .whitespaces).lowercased())
    }

    /// Ricorrenti del mese precedente non ancora presenti nel mese `target`.
    public static func pending(_ all: [Expense], target: YearMonth) -> [Expense] {
        let prev = target.minus(1)
        let existing = Set(all.filter { $0.yearMonth == target }.map(key))
        var seen = Set<Key>()
        return all.filter { e in
            guard e.recurring, e.yearMonth == prev else { return false }
            let k = key(e)
            guard !existing.contains(k), !seen.contains(k) else { return false }
            seen.insert(k)
            return true
        }
    }

    public static func copy(_ e: Expense, into target: YearMonth) -> ExpenseWrite {
        var w = e.write
        w.id = UUID().uuidString.lowercased()
        w.date = target.atDay(e.date.day)
        return w
    }
}

/// Confronto tra versioni per il controllo aggiornamenti ("1.2.3", "1.2.3-dev.4").
public enum Versions {
    public static func compare(_ a: String, _ b: String) -> Int {
        func split(_ v: String) -> ([Int], String?) {
            var clean = v.trimmingCharacters(in: .whitespaces)
            if clean.hasPrefix("v") { clean.removeFirst() }
            let main = clean.split(separator: "-", maxSplits: 1).first.map(String.init) ?? ""
            let pre = clean.contains("-") ? String(clean[clean.index(after: clean.firstIndex(of: "-")!)...]) : nil
            return (main.split(separator: ".").map { Int($0) ?? 0 }, pre)
        }
        let (na, pa) = split(a), (nb, pb) = split(b)
        for i in 0..<max(na.count, nb.count) {
            let x = i < na.count ? na[i] : 0, y = i < nb.count ? nb[i] : 0
            if x != y { return x < y ? -1 : 1 }
        }
        switch (pa, pb) {
        case (nil, nil): return 0
        case (nil, _): return 1
        case (_, nil): return -1
        case let (x?, y?): return x == y ? 0 : (x < y ? -1 : 1)
        }
    }

    public static func isNewer(_ candidate: String, than installed: String) -> Bool { compare(candidate, installed) > 0 }
}
