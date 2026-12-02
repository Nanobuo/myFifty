package com.nanobuo.myfifty.data

import android.content.Context
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.longPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map

enum class ThemeMode(val label: String) { SYSTEM("Sistema"), LIGHT("Chiaro"), DARK("Scuro") }

data class SupabaseConfig(val url: String, val anonKey: String) {
    companion object {
        /** URL e chiave sono inseriti nell'APK al momento della build (vedi supabase.properties). */
        fun fromBuild(): SupabaseConfig? {
            val url = normalizeUrl(com.nanobuo.myfifty.BuildConfig.SUPABASE_URL)
            val key = com.nanobuo.myfifty.BuildConfig.SUPABASE_ANON_KEY.trim().trim('"')
            return if (url.isBlank() || key.isBlank()) null else SupabaseConfig(url, key)
        }

        /**
         * Tiene solo schema e host: "xyz.supabase.co/rest/v1/" -> "https://xyz.supabase.co".
         * (supabase-kt rifiuta URL che contengono /rest/v1, /auth/v1, ...)
         */
        fun normalizeUrl(raw: String): String {
            val s = raw.trim().trim('"').trim()
            if (s.isEmpty()) return ""
            val scheme = if (s.startsWith("http://")) "http://" else "https://"
            val host = s.substringAfter("://").substringBefore('/').substringBefore('?').trim()
            return if (host.isEmpty()) "" else scheme + host
        }
    }
}

private val Context.dataStore by preferencesDataStore("myfifty_settings")

class SettingsStore(private val context: Context) {
    private val kTheme = stringPreferencesKey("theme")
    private val kHousehold = stringPreferencesKey("household_id")
    private val kLastUpdateCheck = longPreferencesKey("last_update_check")
    private val kNotifyActivity = booleanPreferencesKey("notify_activity")
    private val kNotifyReminders = booleanPreferencesKey("notify_reminders")
    private val kAskedNotifications = booleanPreferencesKey("asked_notifications")
    private val kLastActivitySeen = stringPreferencesKey("last_activity_seen")
    private val kRemindersSent = stringPreferencesKey("reminders_sent")

    val theme: Flow<ThemeMode> = context.dataStore.data.map { p ->
        p[kTheme]?.let { runCatching { ThemeMode.valueOf(it) }.getOrNull() } ?: ThemeMode.SYSTEM
    }

    val householdId: Flow<String?> = context.dataStore.data.map { it[kHousehold] }

    suspend fun setTheme(mode: ThemeMode) = context.dataStore.edit { it[kTheme] = mode.name }

    /** Notifiche delle attività dei coinquilini (attive di default). */
    val notifyActivity: Flow<Boolean> = context.dataStore.data.map { it[kNotifyActivity] ?: true }
    /** Promemoria: saldo di fine mese e spese ricorrenti (attivi di default). */
    val notifyReminders: Flow<Boolean> = context.dataStore.data.map { it[kNotifyReminders] ?: true }
    val askedNotifications: Flow<Boolean> = context.dataStore.data.map { it[kAskedNotifications] ?: false }
    /** Ultima attività già vista (ISO-8601): le notifiche mostrano solo le successive. */
    val lastActivitySeen: Flow<String?> = context.dataStore.data.map { it[kLastActivitySeen] }
    /** Promemoria già inviati, es. "settle:<casa>:2026-11", separati da "|". */
    val remindersSent: Flow<Set<String>> = context.dataStore.data.map {
        it[kRemindersSent].orEmpty().split('|').filter { s -> s.isNotBlank() }.toSet()
    }

    suspend fun setNotifyActivity(on: Boolean) = context.dataStore.edit { it[kNotifyActivity] = on }
    suspend fun setNotifyReminders(on: Boolean) = context.dataStore.edit { it[kNotifyReminders] = on }
    suspend fun setAskedNotifications() = context.dataStore.edit { it[kAskedNotifications] = true }
    suspend fun setLastActivitySeen(iso: String) = context.dataStore.edit { it[kLastActivitySeen] = iso }
    suspend fun addReminderSent(key: String) = context.dataStore.edit {
        // tiene solo gli ultimi 50
        val list = it[kRemindersSent].orEmpty().split('|').filter { s -> s.isNotBlank() } + key
        it[kRemindersSent] = list.takeLast(50).joinToString("|")
    }

    val lastUpdateCheck: Flow<Long> = context.dataStore.data.map { it[kLastUpdateCheck] ?: 0L }

    suspend fun setLastUpdateCheck(millis: Long) = context.dataStore.edit { it[kLastUpdateCheck] = millis }

    suspend fun setHouseholdId(id: String?) = context.dataStore.edit {
        if (id == null) it.remove(kHousehold) else it[kHousehold] = id
    }
}
