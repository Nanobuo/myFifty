package com.nanobuo.myfifty.domain

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/**
 * Modifica fatta sul telefono e non ancora inviata al server.
 * Gli id dei movimenti sono generati sul telefono, quindi riprovare è sicuro (upsert idempotente).
 */
@Serializable
sealed interface PendingOp {
    val householdId: String

    @Serializable @SerialName("upsert_expense")
    data class UpsertExpense(val expense: ExpenseWrite) : PendingOp {
        override val householdId: String get() = expense.householdId
    }

    @Serializable @SerialName("delete_expense")
    data class DeleteExpense(override val householdId: String, val id: String) : PendingOp

    @Serializable @SerialName("upsert_category")
    data class UpsertCategory(val category: Category) : PendingOp {
        override val householdId: String get() = category.householdId
    }

    @Serializable @SerialName("delete_category")
    data class DeleteCategory(override val householdId: String, val key: String) : PendingOp
}

object Offline {
    /** Applica le modifiche in attesa ai dati (del server o della cache) per mostrarle subito. */
    fun apply(
        expenses: List<Expense>,
        categories: List<Category>,
        ops: List<PendingOp>,
        householdId: String,
        me: String?,
    ): Pair<List<Expense>, List<Category>> {
        val ex = LinkedHashMap<String, Expense>().apply { expenses.forEach { put(it.id, it) } }
        val cats = LinkedHashMap<String, Category>().apply { categories.forEach { put(it.key, it) } }
        ops.filter { it.householdId == householdId }.forEach { op ->
            when (op) {
                is PendingOp.UpsertExpense -> {
                    val w = op.expense
                    val id = w.id ?: return@forEach
                    val old = ex[id]
                    ex[id] = Expense(
                        id = id, householdId = w.householdId, kind = w.kind, description = w.description,
                        category = w.category, amountCents = w.amountCents, date = w.date, paidBy = w.paidBy,
                        splitAmong = w.splitAmong, recurring = w.recurring, notes = w.notes,
                        createdBy = old?.createdBy ?: me, createdAt = old?.createdAt, updatedBy = me,
                        updatedAt = old?.updatedAt,
                    )
                }
                is PendingOp.DeleteExpense -> ex.remove(op.id)
                is PendingOp.UpsertCategory -> cats[op.category.key] = op.category
                is PendingOp.DeleteCategory -> {
                    if (op.key == Category.OTHER) return@forEach
                    cats.remove(op.key)
                    ex.replaceAll { _, e -> if (e.category == op.key) e.copy(category = Category.OTHER) else e }
                }
            }
        }
        val sortedExpenses = ex.values.sortedWith(
            compareByDescending<Expense> { it.date }.thenByDescending { it.createdAt ?: "￿" }
        )
        val sortedCats = cats.values.sortedWith(compareBy<Category> { it.position }.thenBy { it.name.lowercase() })
        return sortedExpenses to sortedCats
    }

    /** Id dei movimenti con modifiche non ancora sincronizzate (per l'icona nella lista). */
    fun pendingExpenseIds(ops: List<PendingOp>): Set<String> =
        ops.mapNotNull { (it as? PendingOp.UpsertExpense)?.expense?.id }.toSet()
}
