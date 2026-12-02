package com.nanobuo.myfifty.domain

import java.text.Normalizer
import java.time.LocalDate
import java.time.YearMonth

/** Filtri della ricerca movimenti. Insiemi vuoti = nessun filtro su quel campo. */
data class ExpenseFilter(
    val query: String = "",
    val categories: Set<String> = emptySet(),
    val payers: Set<String> = emptySet(),
    val kinds: Set<ExpenseKind> = emptySet(),
    val period: Period = Period.ALL,
) {
    enum class Period(val label: String) {
        ALL("Sempre"), THIS_MONTH("Questo mese"), LAST_3_MONTHS("Ultimi 3 mesi"), THIS_YEAR("Quest'anno")
    }

    val isEmpty: Boolean
        get() = query.isBlank() && categories.isEmpty() && payers.isEmpty() && kinds.isEmpty() && period == Period.ALL

    fun matches(
        e: Expense,
        today: LocalDate,
        categoryName: (String) -> String,
        memberName: (String) -> String,
    ): Boolean {
        if (categories.isNotEmpty() && e.category !in categories) return false
        if (payers.isNotEmpty() && e.paidBy !in payers) return false
        if (kinds.isNotEmpty() && e.kindEnum !in kinds) return false
        val now = YearMonth.from(today)
        when (period) {
            Period.ALL -> {}
            Period.THIS_MONTH -> if (e.yearMonth != now) return false
            Period.LAST_3_MONTHS -> if (e.yearMonth.isBefore(now.minusMonths(2)) || e.yearMonth.isAfter(now)) return false
            Period.THIS_YEAR -> if (e.yearMonth.year != today.year) return false
        }
        val tokens = normalize(query).split(' ').filter { it.isNotBlank() }
        if (tokens.isEmpty()) return true
        val haystack = normalize(
            listOf(
                e.description, e.notes.orEmpty(), categoryName(e.category), memberName(e.paidBy),
                e.kindEnum.label,
                Money.plain(e.amountCents), (e.amountCents / 100).toString(),
            ).joinToString(" ")
        )
        return tokens.all { it in haystack }
    }

    companion object {
        /** minuscolo e senza accenti: "Caffè" → "caffe" */
        fun normalize(s: String): String =
            Normalizer.normalize(s.lowercase(), Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "")
    }
}

object Search {
    data class MonthGroup(val month: YearMonth, val expenses: List<Expense>, val netCents: Long)

    data class Result(val groups: List<MonthGroup>, val count: Int, val expenseCents: Long, val refundCents: Long)

    fun run(
        expenses: List<Expense>,
        filter: ExpenseFilter,
        today: LocalDate,
        categoryName: (String) -> String,
        memberName: (String) -> String,
    ): Result {
        val hits = expenses.filter { filter.matches(it, today, categoryName, memberName) }
            .sortedWith(compareByDescending<Expense> { it.date }.thenByDescending { it.createdAt.orEmpty() })
        val groups = hits.groupBy { it.yearMonth }.toSortedMap(compareByDescending { it })
            .map { (m, l) -> MonthGroup(m, l, l.sumOf { Ledger.netCost(it) }) }
        return Result(
            groups = groups,
            count = hits.size,
            expenseCents = hits.filter { it.kindEnum == ExpenseKind.EXPENSE }.sumOf { it.amountCents },
            refundCents = hits.filter { it.kindEnum == ExpenseKind.REFUND }.sumOf { it.amountCents },
        )
    }
}
