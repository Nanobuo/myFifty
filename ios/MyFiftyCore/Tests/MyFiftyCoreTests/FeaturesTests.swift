import XCTest
@testable import MyFiftyCore

final class FeaturesTests: XCTestCase {
    let names = ["a": "Anna", "b": "Bruno", "c": "Carla"]
    let today = Day("2026-12-02")!

    func e(_ id: String, _ desc: String, _ cents: Int64, _ date: String, paid: String = "a",
           kind: ExpenseKind = .expense, cat: String = "groceries", notes: String? = nil) -> Expense {
        Expense(id: id, householdId: "h", kind: kind, description: desc, category: cat, amountCents: cents,
                date: Day(date)!, paidBy: paid, splitAmong: ["a", "b", "c"], notes: notes)
    }

    lazy var list = [
        e("1", "Spesa Esselunga", 8640, "2026-12-01"),
        e("2", "Caffè e biscotti", 450, "2026-11-20", paid: "b", notes: "colazione"),
        e("3", "Conguaglio", 2400, "2026-11-03", paid: "c", kind: .refund, cat: "gas"),
        e("4", "Bolletta", 11230, "2026-09-02", paid: "b", cat: "electricity"),
        e("5", "Saldo", 3000, "2025-12-31", paid: "c", kind: .settlement, cat: "other"),
    ]

    func ids(_ f: ExpenseFilter) -> [String] {
        Search.run(list, filter: f, today: today,
                   categoryName: { k in Category.defaults.first { $0.key == k }?.name ?? "Altro" },
                   memberName: { names[$0] ?? "?" }).groups.flatMap { $0.expenses.map(\.id) }
    }

    func testSearchText() {
        XCTAssertEqual(ids(ExpenseFilter(query: "CAFFE")), ["2"])
        XCTAssertEqual(ids(ExpenseFilter(query: "colazione")), ["2"])
        XCTAssertEqual(ids(ExpenseFilter(query: "luce")), ["4"])
        XCTAssertEqual(ids(ExpenseFilter(query: "bruno")), ["2", "4"])
        XCTAssertEqual(ids(ExpenseFilter(query: "86,40")), ["1"])
        XCTAssertEqual(ids(ExpenseFilter(query: "spesa esse")), ["1"])
    }

    func testSearchFilters() {
        XCTAssertEqual(ids(ExpenseFilter(kinds: [.refund])), ["3"])
        XCTAssertEqual(ids(ExpenseFilter(payers: ["b"])), ["2", "4"])
        XCTAssertEqual(ids(ExpenseFilter(period: .thisMonth)), ["1"])
        XCTAssertEqual(ids(ExpenseFilter(period: .last3Months)), ["1", "2", "3"])
        XCTAssertEqual(ids(ExpenseFilter(period: .thisYear)), ["1", "2", "3", "4"])
        XCTAssertEqual(ids(ExpenseFilter(categories: ["electricity"])), ["4"])
        XCTAssertTrue(ExpenseFilter().isEmpty)
    }

    func testOfflineOps() throws {
        var edit = list[0].write; edit.amountCents = 9000
        let ops: [PendingOp] = [
            .upsertExpense(e("9", "Pizza", 3000, "2026-12-02").write),
            .upsertExpense(edit),
            .deleteExpense(householdId: "h", id: "4"),
            .upsertCategory(Category(householdId: "h", key: "c_x", name: "Pizza night")),
            .deleteCategory(householdId: "h", key: "gas"),
            .deleteExpense(householdId: "altra", id: "1"),
        ]
        let r = Offline.apply(expenses: list, categories: Category.defaults, ops: ops, householdId: "h", me: "a")
        XCTAssertEqual(r.expenses.map(\.id), ["9", "1", "2", "3", "5"])
        XCTAssertEqual(r.expenses.first { $0.id == "1" }?.amountCents, 9000)
        XCTAssertEqual(r.expenses.first { $0.id == "3" }?.category, "other")
        XCTAssertTrue(r.categories.contains { $0.key == "c_x" })
        XCTAssertFalse(r.categories.contains { $0.key == "gas" })
        XCTAssertEqual(Offline.pendingExpenseIds(ops), ["9", "1"])
        // la coda sopravvive al salvataggio su file
        let data = try JSONEncoder().encode(ops)
        XCTAssertEqual(try JSONDecoder().decode([PendingOp].self, from: data), ops)
    }

    func testActivityMessages() {
        func a(_ action: String, desc: String? = "Spesa", amount: Int64? = 8640, old: Int64? = nil, kind: String = "expense") -> String {
            Activity(id: 1, householdId: "h", actor: "b", actorName: "Bruno", action: action, kind: kind,
                     description: desc, amountCents: amount, oldAmountCents: old, createdAt: "2026-12-02T10:00:00Z").message()
        }
        XCTAssertEqual(a("expense_added"), "Bruno ha aggiunto «Spesa» · 86,40\u{00A0}€")
        XCTAssertEqual(a("expense_updated", old: 8000), "Bruno ha modificato «Spesa»: 80,00\u{00A0}€ → 86,40\u{00A0}€")
        XCTAssertEqual(a("expense_deleted", desc: ""), "Bruno ha eliminato una spesa · 86,40\u{00A0}€")
        XCTAssertEqual(a("member_joined", desc: nil, amount: nil), "Bruno è entrato nella casa")
    }
}
