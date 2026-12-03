package com.nanobuo.myfifty.domain

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import java.time.LocalDate
import java.time.YearMonth

@Serializable
data class Household(
    val id: String,
    val name: String,
    @SerialName("invite_code") val inviteCode: String = "",
    val currency: String = "EUR",
    @SerialName("created_by") val createdBy: String? = null,
    @SerialName("created_at") val createdAt: String? = null,
)

@Serializable
data class Member(
    val id: String,
    val name: String,
    val role: String = "member",
)

enum class ExpenseKind(val key: String, val label: String) {
    EXPENSE("expense", "Spesa"),
    REFUND("refund", "Rimborso"),
    /** pagamento tra membri per pareggiare i conti (creato dal saldo di fine mese) */
    SETTLEMENT("settlement", "Saldo");

    companion object {
        fun fromKey(key: String): ExpenseKind = entries.firstOrNull { it.key == key } ?: EXPENSE
    }
}

/** Movimento così come è salvato su Supabase (tabella `expenses`). */
@Serializable
data class Expense(
    val id: String,
    @SerialName("household_id") val householdId: String,
    val kind: String = ExpenseKind.EXPENSE.key,
    val description: String = "",
    val category: String = Category.OTHER,
    @SerialName("amount_cents") val amountCents: Long,
    @SerialName("expense_date") val date: String,
    @SerialName("paid_by") val paidBy: String,
    @SerialName("split_among") val splitAmong: List<String>,
    val recurring: Boolean = false,
    val notes: String? = null,
    @SerialName("created_by") val createdBy: String? = null,
    @SerialName("created_at") val createdAt: String? = null,
    @SerialName("updated_by") val updatedBy: String? = null,
    @SerialName("updated_at") val updatedAt: String? = null,
) {
    val kindEnum: ExpenseKind get() = ExpenseKind.fromKey(kind)
    val localDate: LocalDate get() = LocalDate.parse(date.take(10))
    val yearMonth: YearMonth get() = YearMonth.from(localDate)
}

/** Payload di scrittura (insert / update / upsert). */
@Serializable
data class ExpenseWrite(
    val id: String? = null,
    @SerialName("household_id") val householdId: String,
    val kind: String,
    val description: String,
    val category: String,
    @SerialName("amount_cents") val amountCents: Long,
    @SerialName("expense_date") val date: String,
    @SerialName("paid_by") val paidBy: String,
    @SerialName("split_among") val splitAmong: List<String>,
    val recurring: Boolean,
    val notes: String,
)

fun Expense.toWrite(): ExpenseWrite = ExpenseWrite(
    id = id, householdId = householdId, kind = kind, description = description,
    category = category, amountCents = amountCents, date = date, paidBy = paidBy,
    splitAmong = splitAmong, recurring = recurring, notes = notes.orEmpty(),
)

/** Una riga del registro attività (tabella `activity`). */
@Serializable
data class Activity(
    val id: Long,
    @SerialName("household_id") val householdId: String,
    val actor: String? = null,
    @SerialName("actor_name") val actorName: String = "",
    val action: String,
    val kind: String? = null,
    val description: String? = null,
    @SerialName("amount_cents") val amountCents: Long? = null,
    @SerialName("old_amount_cents") val oldAmountCents: Long? = null,
    @SerialName("created_at") val createdAt: String,
) {
    /** Testo della notifica, es. "Bruno ha aggiunto «Spesa» · 86,40 €". */
    fun message(currency: String = "EUR"): String {
        val who = actorName.ifBlank { "Un membro" }
        val what = description?.takeIf { it.isNotBlank() }?.let { "«$it»" }
            ?: when (kind) { "refund" -> "un rimborso"; "settlement" -> "un saldo"; else -> "una spesa" }
        val amount = amountCents?.let { " · " + Money.format(it, currency) } ?: ""
        return when (action) {
            "expense_added" -> if (kind == "settlement") "$who ha registrato un saldo$amount" else "$who ha aggiunto $what$amount"
            "expense_updated" ->
                if (oldAmountCents != null && amountCents != null && oldAmountCents != amountCents)
                    "$who ha modificato $what: ${Money.format(oldAmountCents, currency)} → ${Money.format(amountCents, currency)}"
                else "$who ha modificato $what"
            "expense_deleted" -> "$who ha eliminato $what$amount"
            "member_joined" -> "$who è entrato nella casa"
            "member_left" -> "$who ha lasciato la casa"
            else -> "$who ha fatto una modifica"
        }
    }
}
