package com.nanobuo.myfifty.notify

import android.content.Context
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.nanobuo.myfifty.data.Repository
import com.nanobuo.myfifty.data.SettingsStore
import com.nanobuo.myfifty.data.SupabaseConfig
import com.nanobuo.myfifty.domain.Money
import com.nanobuo.myfifty.domain.MonthlySettlement
import com.nanobuo.myfifty.domain.Recurring
import kotlinx.coroutines.flow.first
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.YearMonth
import java.time.format.TextStyle
import java.util.Locale
import java.util.concurrent.TimeUnit

/**
 * Controllo periodico in background (circa ogni 15 minuti, quando c'è rete):
 *  - attività degli altri membri dopo l'ultima già vista → una notifica riassuntiva;
 *  - negli ultimi giorni del mese (dalle 18) → promemoria del saldo, se i conti non sono in pari;
 *  - nei primi giorni del mese (dalle 9) → promemoria delle spese ricorrenti da aggiungere.
 * Le notifiche push "istantanee" richiederebbero Firebase/APNs: questo approccio non richiede
 * nessuna configurazione esterna.
 */
class ActivityWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {

    override suspend fun doWork(): Result {
        val settings = SettingsStore(applicationContext)
        val wantActivity = settings.notifyActivity.first()
        val wantReminders = settings.notifyReminders.first()
        if (!wantActivity && !wantReminders) return Result.success()
        if (!Notifications.canNotify(applicationContext)) return Result.success()
        val cfg = SupabaseConfig.fromBuild() ?: return Result.success()
        val repo = Repository(cfg)
        try {
            repo.awaitSession()
            val me = repo.currentUserId ?: return Result.success()
            if (wantActivity) checkActivity(repo, settings, me)
            if (wantReminders) checkReminders(repo, settings)
            return Result.success()
        } catch (e: Exception) {
            return Result.retry()
        } finally {
            repo.close()
        }
    }

    private suspend fun checkActivity(repo: Repository, settings: SettingsStore, me: String) {
        val since = settings.lastActivitySeen.first()
        if (since == null) {
            // prima esecuzione: parte da adesso, senza notificare lo storico
            settings.setLastActivitySeen(Instant.now().toString())
            return
        }
        val list = repo.activitySince(since, me)
        if (list.isEmpty()) return
        val households = repo.households().associateBy { it.id }
        val multi = households.size > 1
        val lines = list.map { a ->
            val h = households[a.householdId]
            val msg = a.message(h?.currency ?: "EUR")
            if (multi && h != null) "${h.name}: $msg" else msg
        }
        Notifications.showActivity(applicationContext, lines)
        settings.setLastActivitySeen(list.last().createdAt)
    }

    private suspend fun checkReminders(repo: Repository, settings: SettingsStore) {
        val today = LocalDate.now()
        val now = LocalTime.now()
        val month = YearMonth.from(today)
        val endWindow = today.dayOfMonth > month.lengthOfMonth() - 3 && now.hour >= 18
        val startWindow = today.dayOfMonth <= 3 && now.hour >= 9
        if (!endWindow && !startWindow) return
        val sent = settings.remindersSent.first()
        for (h in repo.households()) {
            val settleKey = "settle:${h.id}:$month"
            val recurringKey = "recurring:${h.id}:$month"
            if ((endWindow && settleKey !in sent) || (startWindow && recurringKey !in sent)) {
                val members = repo.members(h.id).map { it.id }
                val expenses = repo.expenses(h.id)
                if (endWindow && settleKey !in sent) {
                    val transfers = MonthlySettlement.transfers(expenses, month, members)
                    if (transfers.isNotEmpty()) {
                        val total = transfers.sumOf { it.amountCents }
                        Notifications.showSettleReminder(
                            applicationContext, month.month.getDisplayName(TextStyle.FULL, Locale.ITALIAN),
                            "${h.name}: il mese sta finendo, ci sono ${transfers.size} pagamenti da fare " +
                                "(${Money.format(total, h.currency)}). Apri myFifty per pareggiare i conti.",
                        )
                    }
                    settings.addReminderSent(settleKey)
                }
                if (startWindow && recurringKey !in sent) {
                    val pending = Recurring.pending(expenses, month)
                    if (pending.isNotEmpty()) {
                        Notifications.showRecurringReminder(
                            applicationContext,
                            "${h.name}: ${pending.size} spese ricorrenti da aggiungere a " +
                                month.month.getDisplayName(TextStyle.FULL, Locale.ITALIAN) + " (" +
                                pending.joinToString { it.description.ifBlank { "senza descrizione" } } + ").",
                        )
                    }
                    settings.addReminderSent(recurringKey)
                }
            }
        }
    }

    companion object {
        private const val NAME = "myfifty-activity"

        /** Pianifica (o annulla) il controllo periodico secondo le preferenze. */
        suspend fun schedule(context: Context) {
            val s = SettingsStore(context)
            val wm = WorkManager.getInstance(context)
            if (!s.notifyActivity.first() && !s.notifyReminders.first()) {
                wm.cancelUniqueWork(NAME)
                return
            }
            val req = PeriodicWorkRequestBuilder<ActivityWorker>(15, TimeUnit.MINUTES)
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .build()
            wm.enqueueUniquePeriodicWork(NAME, ExistingPeriodicWorkPolicy.UPDATE, req)
        }
    }
}
