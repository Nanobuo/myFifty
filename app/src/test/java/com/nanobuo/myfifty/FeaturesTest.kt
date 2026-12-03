package com.nanobuo.myfifty

import com.nanobuo.myfifty.domain.Activity
import com.nanobuo.myfifty.domain.Category
import com.nanobuo.myfifty.domain.Expense
import com.nanobuo.myfifty.domain.ExpenseFilter
import com.nanobuo.myfifty.domain.ExpenseKind
import com.nanobuo.myfifty.domain.Offline
import com.nanobuo.myfifty.domain.PendingOp
import com.nanobuo.myfifty.domain.Search
import com.nanobuo.myfifty.domain.toWrite
import com.nanobuo.myfifty.data.AppJson
import kotlinx.serialization.builtins.ListSerializer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDate

class FeaturesTest {
    private val names = mapOf("a" to "Anna", "b" to "Bruno", "c" to "Carla")
    private val cat = { k: String -> Category.defaults.firstOrNull { it.key == k }?.name ?: "Altro" }
    private val mem = { id: String -> names[id] ?: "?" }
    private val today = LocalDate.of(2026, 12, 2)

    private fun e(id: String, desc: String, cents: Long, date: String, paid: String = "a",
                  kind: String = "expense", category: String = "groceries", notes: String? = null) =
        Expense(id, "h", kind, desc, category, cents, date, paid, listOf("a", "b", "c"), notes = notes)

    private val list = listOf(
        e("1", "Spesa Esselunga", 8640, "2026-12-01"),
        e("2", "Caffè e biscotti", 450, "2026-11-20", paid = "b", notes = "colazione"),
        e("3", "Conguaglio", 2400, "2026-11-03", paid = "c", kind = "refund", category = "gas"),
        e("4", "Bolletta", 11230, "2026-09-02", paid = "b", category = "electricity"),
        e("5", "Saldo", 3000, "2025-12-31", paid = "c", kind = "settlement", category = "other"),
    )

    private fun ids(f: ExpenseFilter) = Search.run(list, f, today, cat, mem).groups.flatMap { g -> g.expenses.map { it.id } }

    @Test fun searchByTextIgnoresAccentsAndCase() {
        assertEquals(listOf("2"), ids(ExpenseFilter(query = "CAFFE")))
        assertEquals(listOf("2"), ids(ExpenseFilter(query = "colazione")))          // note
        assertEquals(listOf("4"), ids(ExpenseFilter(query = "luce")))               // nome categoria
        assertEquals(listOf("2", "4"), ids(ExpenseFilter(query = "bruno")))         // chi ha pagato
        assertEquals(listOf("1"), ids(ExpenseFilter(query = "86,40")))              // importo
        assertEquals(listOf("1"), ids(ExpenseFilter(query = "spesa esse")))         // più parole
    }

    @Test fun searchFilters() {
        assertEquals(listOf("3"), ids(ExpenseFilter(kinds = setOf(ExpenseKind.REFUND))))
        assertEquals(listOf("2", "4"), ids(ExpenseFilter(payers = setOf("b"))))
        assertEquals(listOf("1"), ids(ExpenseFilter(period = ExpenseFilter.Period.THIS_MONTH)))
        assertEquals(listOf("1", "2", "3"), ids(ExpenseFilter(period = ExpenseFilter.Period.LAST_3_MONTHS)))
        assertEquals(listOf("1", "2", "3", "4"), ids(ExpenseFilter(period = ExpenseFilter.Period.THIS_YEAR)))
        assertEquals(listOf("4"), ids(ExpenseFilter(categories = setOf("electricity"))))
        val r = Search.run(list, ExpenseFilter(), today, cat, mem)
        assertEquals(5, r.count)
        assertEquals(8640L + 450 + 11230, r.expenseCents)
        assertEquals(2400L, r.refundCents)
        assertTrue(ExpenseFilter().isEmpty)
        assertFalse(ExpenseFilter(query = "x").isEmpty)
    }

    @Test fun offlineOpsAppliedOnTopOfServerData() {
        val new = e("9", "Pizza", 3000, "2026-12-02").toWrite()
        val edit = list[0].toWrite().copy(amountCents = 9000)
        val ops = listOf(
            PendingOp.UpsertExpense(new),
            PendingOp.UpsertExpense(edit),
            PendingOp.DeleteExpense("h", "4"),
            PendingOp.UpsertCategory(Category("h", "c_x", "Pizza night")),
            PendingOp.DeleteCategory("h", "gas"),
            PendingOp.DeleteExpense("altra-casa", "1"),   // ignorata: altra casa
        )
        val (ex, cats) = Offline.apply(list, Category.defaults, ops, "h", me = "a")
        assertEquals(listOf("9", "1", "2", "3", "5"), ex.map { it.id })
        assertEquals(9000L, ex.first { it.id == "1" }.amountCents)
        assertEquals("other", ex.first { it.id == "3" }.category)
        assertTrue(cats.any { it.key == "c_x" })
        assertFalse(cats.any { it.key == "gas" })
        assertEquals(setOf("9", "1"), Offline.pendingExpenseIds(ops))
    }

    @Test fun pendingOpsSurviveSerialization() {
        val ops: List<PendingOp> = listOf(
            PendingOp.UpsertExpense(list[0].toWrite()),
            PendingOp.DeleteExpense("h", "2"),
            PendingOp.UpsertCategory(Category("h", "c_x", "X")),
            PendingOp.DeleteCategory("h", "c_x"),
        )
        val json = AppJson.encodeToString(ListSerializer(PendingOp.serializer()), ops)
        assertEquals(ops, AppJson.decodeFromString(ListSerializer(PendingOp.serializer()), json))
    }

    @Test fun activityMessages() {
        fun a(action: String, desc: String? = "Spesa", amount: Long? = 8640, old: Long? = null, kind: String = "expense") =
            Activity(1, "h", "b", "Bruno", action, kind, desc, amount, old, "2026-12-02T10:00:00Z").message()
        assertEquals("Bruno ha aggiunto «Spesa» · 86,40 €", a("expense_added"))
        assertEquals("Bruno ha modificato «Spesa»: 80,00 € → 86,40 €", a("expense_updated", old = 8000))
        assertEquals("Bruno ha eliminato una spesa · 86,40 €", a("expense_deleted", desc = ""))
        assertEquals("Bruno è entrato nella casa", a("member_joined", desc = null, amount = null))
        assertEquals("Bruno ha registrato un saldo · 86,40 €", a("expense_added", kind = "settlement"))
    }
}
