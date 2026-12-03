import XCTest
@testable import MyFiftyCore

final class CoreTests: XCTestCase {
    let h = Household(id: "h1", name: "Casa", inviteCode: "ABCD2345")
    let members = [Member(id: "a", name: "Anna"), Member(id: "b", name: "Bruno"), Member(id: "c", name: "Carla")]
    let cats = Category.defaults + [Category(key: "c_pets", name: "Animali", icon: "pets", color: "#AA5500")]

    func e(_ id: String, _ kind: ExpenseKind, _ cents: Int64, _ paid: String, _ split: [String],
           date: String = "2026-11-05", rec: Bool = false, desc: String = "x", cat: String = "groceries") -> Expense {
        Expense(id: id, householdId: "h1", kind: kind, description: desc, category: cat, amountCents: cents,
                date: Day(date)!, paidBy: paid, splitAmong: split, recurring: rec)
    }

    func testSplitDistributesRemainderDeterministically() {
        let s = Ledger.split(1000, among: ["c", "a", "b"])
        XCTAssertEqual(s, ["a": 334, "b": 333, "c": 333])
    }

    func testBalancesSumToZero() {
        let list = [
            e("1", .expense, 9000, "a", ["a", "b", "c"]),
            e("2", .refund, 1500, "b", ["a", "b", "c"]),
            e("3", .settlement, 2000, "c", ["a"]),
            e("4", .expense, 1001, "c", ["b", "c"]),
        ]
        let b = Ledger.balances(list, members: members.map(\.id))
        XCTAssertEqual(b.values.reduce(0, +), 0)
        XCTAssertEqual(b["a"], 4500)
    }

    func testSettleUpZeroesBalances() {
        let bal: [String: Int64] = ["a": 4500, "b": -3000, "c": -1500]
        let t = Ledger.settleUp(bal)
        var after = bal
        for x in t { after[x.from]! += x.amountCents; after[x.to]! -= x.amountCents }
        XCTAssertTrue(after.values.allSatisfy { $0 == 0 })
        XCTAssertEqual(t.count, 2)
    }

    func testSummaryExcludesSettlements() {
        let s = Ledger.summary([
            e("1", .expense, 9000, "a", ["a", "b", "c"]),
            e("2", .refund, 1500, "b", ["a", "b", "c"]),
            e("3", .settlement, 2000, "c", ["a"]),
        ])
        XCTAssertEqual(s.totalCents, 7500)
        XCTAssertEqual(s.shareOf["a"], 2500)
        XCTAssertEqual(s.paidBy["b"], -1500)
    }

    func testMoneyParsing() {
        XCTAssertEqual(Money.parse("12,50"), 1250)
        XCTAssertEqual(Money.parse("12.5"), 1250)
        XCTAssertEqual(Money.parse("1.234,56"), 123456)
        XCTAssertEqual(Money.parse("1,234.56"), 123456)
        XCTAssertEqual(Money.parse("-5"), -500)
        XCTAssertEqual(Money.parse("0,005"), 1)
        XCTAssertNil(Money.parse("abc"))
        XCTAssertNil(Money.parse(""))
        XCTAssertEqual(Money.plain(1250), "12,50")
        XCTAssertEqual(Money.format(123456), "1.234,56\u{00A0}€")
        XCTAssertEqual(Money.format(-5), "-0,05\u{00A0}€")
        XCTAssertEqual(Money.format(123456789), "1.234.567,89\u{00A0}€")
    }

    func testDays() {
        XCTAssertNil(Day("2026-02-30"))
        XCTAssertEqual(YearMonth(year: 2024, month: 2).lengthOfMonth, 29)
        XCTAssertEqual(YearMonth(year: 2026, month: 1).minus(1), YearMonth(year: 2025, month: 12))
        XCTAssertEqual(YearMonth(year: 2026, month: 11).longLabel, "Novembre 2026")
    }

    func testRecurringCopiesOnlyMissing() {
        let list = [
            e("1", .expense, 50000, "a", ["a", "b"], date: "2026-10-31", rec: true, desc: "Affitto"),
            e("2", .expense, 3000, "a", ["a", "b"], date: "2026-10-03", rec: true, desc: "Internet"),
            e("3", .expense, 3000, "a", ["a", "b"], date: "2026-11-03", rec: true, desc: "internet"),
        ]
        let pending = Recurring.pending(list, target: YearMonth(year: 2026, month: 11))
        XCTAssertEqual(pending.map(\.id), ["1"])
        XCTAssertEqual(Recurring.copy(pending[0], into: YearMonth(year: 2026, month: 11)).date.description, "2026-11-30")
    }

    func testMonthlySettlementWindow() {
        let ids = members.map(\.id)
        let list = [e("1", .expense, 9000, "a", ids, date: "2026-10-10")]
        XCTAssertEqual(MonthlySettlement.monthToSettle(list, members: ids, today: Day("2026-11-05")!), YearMonth(year: 2026, month: 10))
        XCTAssertNil(MonthlySettlement.monthToSettle(list, members: ids, today: Day("2026-11-15")!))
        XCTAssertEqual(MonthlySettlement.monthToSettle(list, members: ids, today: Day("2026-11-29")!), YearMonth(year: 2026, month: 11))
        let paid = MonthlySettlement.transfers(list, month: YearMonth(year: 2026, month: 10), members: ids).enumerated().map {
            e("s\($0.offset)", .settlement, $0.element.amountCents, $0.element.from, [$0.element.to], date: "2026-10-31")
        }
        XCTAssertNil(MonthlySettlement.monthToSettle(list + paid, members: ids, today: Day("2026-11-05")!))
    }

    func testJSONRoundTripKeepsIdsInSameHousehold() throws {
        let list = [e("11111111-1111-1111-1111-111111111111", .expense, 1234, "a", ["a", "b"])]
        let json = String(decoding: try ImportExport.exportJSON(household: h, members: members, categories: cats, expenses: list), as: UTF8.self)
        let r = try ImportExport.parse(json, household: h, members: members, categories: cats, existing: list)
        XCTAssertEqual(r.updatedCount, 1)
        XCTAssertEqual(r.toWrite.first?.id, list[0].id)
    }

    func testJSONImportIntoOtherHouseholdMapsByNameAndCreatesCategories() throws {
        let list = [e("x1", .expense, 1234, "a", ["a", "b"], cat: "c_pets")]
        let json = String(decoding: try ImportExport.exportJSON(household: h, members: members, categories: cats, expenses: list), as: UTF8.self)
        let other = Household(id: "h2", name: "Altra")
        let r = try ImportExport.parse(json, household: other, members: [Member(id: "z", name: "anna"), Member(id: "y", name: "Bruno")],
                                       categories: Category.defaults, existing: [])
        XCTAssertEqual(r.toWrite.first?.paidBy, "z")
        XCTAssertEqual(Set(r.toWrite.first?.splitAmong ?? []), ["z", "y"])
        XCTAssertEqual(r.newCategories.map(\.name), ["Animali"])
        XCTAssertEqual(r.toWrite.first?.category, r.newCategories.first?.key)
    }

    /// Backup prodotto dall'app Android (stessi nomi di campo): deve importarsi su iOS.
    func testImportsAndroidBackup() throws {
        let android = """
        {"format":"myfifty","version":1,"exportedAt":"2026-11-23T10:00:00Z",
         "household":{"id":"h1","name":"Casa","currency":"EUR"},
         "members":[{"id":"a","name":"Anna"},{"id":"b","name":"Bruno"}],
         "categories":[{"key":"gas","name":"Gas","icon":"fire","color":"#E07B39"}],
         "expenses":[{"id":"e1","kind":"refund","description":"Conguaglio","category":"gas","amountCents":2400,
                      "date":"2026-11-03","paidBy":"b","splitAmong":["a","b"],"recurring":false,"notes":""}]}
        """
        let r = try ImportExport.parse(android, household: h, members: members, categories: cats, existing: [])
        XCTAssertEqual(r.toWrite.count, 1)
        XCTAssertEqual(r.toWrite[0].kind, .refund)
        XCTAssertEqual(r.toWrite[0].category, "gas")
        XCTAssertTrue(r.newCategories.isEmpty)
    }

    func testCSVRoundTrip() throws {
        let list = [
            e("e1", .expense, 1234, "a", ["a", "b"], desc: "Spesa; \"grande\""),
            e("e2", .settlement, 500, "b", ["a"], desc: "Saldo"),
        ]
        let csv = ImportExport.exportCSV(members: members, categories: cats, expenses: list)
        let r = try ImportExport.parse(csv, household: h, members: members, categories: cats, existing: list)
        XCTAssertEqual(r.skipped, [])
        XCTAssertEqual(r.updatedCount, 2)
        XCTAssertEqual(r.toWrite[0].description, "Spesa; \"grande\"")
        XCTAssertEqual(r.toWrite[1].kind, .settlement)
    }

    func testCSVMinimalWithNegativeAmountAndNewCategory() throws {
        let csv = "data,importo,pagato_da,descrizione,categoria\n05/11/2026,\"-12,50\",Carla,Conguaglio,Palestra\n2026-11-06,10,Pippo,x,\n"
        let r = try ImportExport.parse(csv, household: h, members: members, categories: cats, existing: [])
        XCTAssertEqual(r.toWrite.count, 1)
        XCTAssertEqual(r.toWrite[0].kind, .refund)
        XCTAssertEqual(r.toWrite[0].amountCents, 1250)
        XCTAssertEqual(r.toWrite[0].splitAmong.count, 3)
        XCTAssertEqual(r.skipped.count, 1)
        XCTAssertEqual(r.newCategories.map(\.name), ["Palestra"])
    }

    func testVersions() {
        XCTAssertTrue(Versions.isNewer("1.0.1", than: "1.0.0"))
        XCTAssertTrue(Versions.isNewer("1.10.0", than: "1.9.9"))
        XCTAssertTrue(Versions.isNewer("v1.0.0", than: "1.0.0-dev.12"))
        XCTAssertFalse(Versions.isNewer("1.0.0", than: "1.0.0"))
        XCTAssertEqual(Versions.compare("1.0", "1.0.0"), 0)
    }

    func testParsesGithubRelease() {
        let json = """
        {"tag_name":"v1.2.0","body":"Novità","draft":false,"prerelease":false,
         "html_url":"https://github.com/o/r/releases/tag/v1.2.0",
         "assets":[{"name":"myFifty-1.2.0.apk","browser_download_url":"https://x/app.apk"},
                   {"name":"myFifty-1.2.0.ipa","browser_download_url":"https://x/app.ipa"}]}
        """
        let r = AppRelease.parse(Data(json.utf8))
        XCTAssertEqual(r?.version, "1.2.0")
        XCTAssertEqual(r?.assetURL, "https://x/app.ipa")
        XCTAssertNil(AppRelease.parse(Data(json.replacingOccurrences(of: "\"prerelease\":false", with: "\"prerelease\":true").utf8)))
    }
}
