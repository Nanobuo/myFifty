import Foundation
import MyFiftyCore

/// Dati finti per la modalità demo (`-demo`), usata per gli screenshot automatici.
enum DemoData {
    static func make(today: Day) -> HouseholdData {
        let h = Household(id: "h", name: "Casa Via Roma", inviteCode: "K7QM2XWP")
        let m = [Member(id: "a", name: "Anna", role: "owner"), Member(id: "b", name: "Bruno"), Member(id: "c", name: "Carla")]
        let now = today.yearMonth
        let prev = now.minus(1)
        var n = 0
        func e(_ kind: ExpenseKind, _ desc: String, _ cat: String, _ cents: Int64, _ day: Day, _ paid: String,
               _ split: [String] = ["a", "b", "c"], rec: Bool = false) -> Expense {
            n += 1
            return Expense(id: "e\(n)", householdId: "h", kind: kind, description: desc, category: cat, amountCents: cents,
                           date: day, paidBy: paid, splitAmong: split, recurring: rec)
        }
        var list = [
            e(.expense, "Spesa Esselunga", "groceries", 8640, today, "a"),
            e(.expense, "Bolletta luce", "electricity", 11230, now.atDay(2), "b", rec: true),
            e(.refund, "Conguaglio gas", "gas", 2400, now.atDay(2), "c"),
            e(.expense, "Fibra", "internet", 2990, now.atDay(1), "a", rec: true),
            e(.expense, "Netflix", "subscriptions", 1399, now.atDay(1), "b", ["a", "b"]),
            e(.expense, "Affitto", "rent", 120000, prev.atDay(1), "a", rec: true),
            e(.expense, "Spesa grande", "groceries", 30000, prev.atDay(20), "a"),
        ]
        for i in 2...11 {
            let mm = now.minus(i)
            list.append(e(.expense, "Spesa", "groceries", 15000 + Int64(i) * 1700, mm.atDay(5), ["a", "b", "c"][i % 3]))
            list.append(e(.expense, "Bolletta gas", "gas", 6000 + Int64(i % 4) * 2500, mm.atDay(12), "b"))
            list.append(e(.expense, "Fibra", "internet", 2990, mm.atDay(1), "a"))
        }
        return HouseholdData(household: h, members: m, expenses: list.sorted { $0.date > $1.date },
                             categories: MyFiftyCore.Category.defaults, loaded: true)
    }
}
