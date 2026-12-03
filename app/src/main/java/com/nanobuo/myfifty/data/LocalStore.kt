package com.nanobuo.myfifty.data

import android.content.Context
import com.nanobuo.myfifty.domain.Category
import com.nanobuo.myfifty.domain.Expense
import com.nanobuo.myfifty.domain.Household
import com.nanobuo.myfifty.domain.Member
import com.nanobuo.myfifty.domain.PendingOp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import java.io.File

/** Copia locale dei dati di una casa, per aprire e usare l'app senza rete. */
@Serializable
data class Snapshot(
    val household: Household,
    val members: List<Member> = emptyList(),
    val categories: List<Category> = Category.defaults,
    val expenses: List<Expense> = emptyList(),
)

@Serializable
data class LocalCache(
    val userId: String,
    val myName: String = "",
    val households: List<Household> = emptyList(),
    val snapshots: Map<String, Snapshot> = emptyMap(),
    /** modifiche fatte offline, in ordine, da inviare al server */
    val pending: List<PendingOp> = emptyList(),
)

/** Salva la cache in un file JSON privato dell'app (scrittura atomica). */
class LocalStore(context: Context) {
    private val file = File(context.filesDir, "myfifty-cache.json")
    private val mutex = Mutex()

    /** [userId] null (sessione non rinnovabile offline): usa la cache presente. */
    suspend fun load(userId: String?): LocalCache = mutex.withLock {
        withContext(Dispatchers.IO) {
            runCatching { AppJson.decodeFromString(LocalCache.serializer(), file.readText()) }
                .getOrNull()?.takeIf { userId == null || it.userId == userId } ?: LocalCache(userId.orEmpty())
        }
    }

    suspend fun save(cache: LocalCache) = mutex.withLock {
        withContext(Dispatchers.IO) {
            val tmp = File(file.path + ".tmp")
            tmp.writeText(AppJson.encodeToString(LocalCache.serializer(), cache))
            if (!tmp.renameTo(file)) { file.delete(); tmp.renameTo(file) }
        }
    }

    suspend fun clear() = mutex.withLock { withContext(Dispatchers.IO) { file.delete() } }
}
