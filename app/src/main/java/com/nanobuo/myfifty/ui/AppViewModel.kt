package com.nanobuo.myfifty.ui

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.nanobuo.myfifty.BuildConfig
import com.nanobuo.myfifty.data.ApkInstaller
import com.nanobuo.myfifty.data.AppRelease
import com.nanobuo.myfifty.data.LocalCache
import com.nanobuo.myfifty.data.LocalStore
import com.nanobuo.myfifty.data.Repository
import com.nanobuo.myfifty.data.Snapshot
import com.nanobuo.myfifty.data.UpdateChecker
import com.nanobuo.myfifty.data.SettingsStore
import com.nanobuo.myfifty.data.SupabaseConfig
import com.nanobuo.myfifty.data.ThemeMode
import com.nanobuo.myfifty.domain.Category
import com.nanobuo.myfifty.domain.Expense
import com.nanobuo.myfifty.domain.ExpenseKind
import com.nanobuo.myfifty.domain.ExpenseWrite
import com.nanobuo.myfifty.domain.Household
import com.nanobuo.myfifty.domain.Ledger
import com.nanobuo.myfifty.domain.Member
import com.nanobuo.myfifty.domain.Offline
import com.nanobuo.myfifty.domain.PendingOp
import com.nanobuo.myfifty.domain.toWrite
import com.nanobuo.myfifty.domain.Recurring
import com.nanobuo.myfifty.io.ImportExport
import io.github.jan.supabase.auth.status.SessionStatus
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import android.net.ConnectivityManager
import android.net.Network
import java.io.IOException
import java.time.Instant
import java.time.LocalDate
import java.time.YearMonth
import java.util.UUID

sealed interface UpdateState {
    data object Idle : UpdateState
    data object Checking : UpdateState
    data object UpToDate : UpdateState
    data class Available(val release: AppRelease) : UpdateState
    data class Downloading(val release: AppRelease, val progress: Float) : UpdateState
    data class NeedsPermission(val release: AppRelease) : UpdateState
    data class Ready(val release: AppRelease) : UpdateState
    data class Failed(val message: String, val release: AppRelease?) : UpdateState
}

enum class Gate { LOADING, NEEDS_CONFIG, SIGNED_OUT, NO_HOUSEHOLD, READY }

data class HouseholdData(
    val household: Household,
    val members: List<Member> = emptyList(),
    val expenses: List<Expense> = emptyList(),
    val loaded: Boolean = false,
    val categories: List<Category> = Category.defaults,
) {
    private val categoryByKey: Map<String, Category> by lazy { categories.associateBy { it.key } }
    fun categoryOf(key: String): Category = categoryByKey[key] ?: Category.unknown(key)
    val memberIds: List<String> get() = members.map { it.id }
    val memberById: Map<String, Member> by lazy { members.associateBy { it.id } }
    fun nameOf(id: String): String = memberById[id]?.name ?: "Ex membro"
    val balances: Map<String, Long> by lazy { Ledger.balances(expenses, members.map { it.id }) }
}

@OptIn(ExperimentalCoroutinesApi::class, FlowPreview::class)
class AppViewModel(app: Application) : AndroidViewModel(app) {

    val settings = SettingsStore(app)
    private val store = LocalStore(app)

    val theme: StateFlow<ThemeMode> = settings.theme.stateIn(viewModelScope, SharingStarted.Eagerly, ThemeMode.SYSTEM)

    private val configLoaded = MutableStateFlow(false)
    private val _repo = MutableStateFlow<Repository?>(null)
    val repo: StateFlow<Repository?> = _repo.asStateFlow()

    private val session: StateFlow<SessionStatus?> = _repo
        .flatMapLatest { it?.sessionStatus ?: flowOf(null) }
        .stateIn(viewModelScope, SharingStarted.Eagerly, null)

    /** Sessione valida, oppure salvata ma non rinnovabile ora (offline): in entrambi i casi l'app si usa. */
    private fun SessionStatus?.isSignedIn() = this is SessionStatus.Authenticated || this is SessionStatus.RefreshFailure

    private val _households = MutableStateFlow<List<Household>?>(null)
    val households: StateFlow<List<Household>?> = _households.asStateFlow()

    private val _data = MutableStateFlow<HouseholdData?>(null)
    val data: StateFlow<HouseholdData?> = _data.asStateFlow()

    private val _busy = MutableStateFlow(false)
    val busy: StateFlow<Boolean> = _busy.asStateFlow()

    private val _refreshing = MutableStateFlow(false)
    val refreshing: StateFlow<Boolean> = _refreshing.asStateFlow()

    private val _initError = MutableStateFlow<String?>(null)
    /** Errore di inizializzazione del client (configurazione di build errata). */
    val initError: StateFlow<String?> = _initError.asStateFlow()

    private val _loadError = MutableStateFlow<String?>(null)
    val loadError: StateFlow<String?> = _loadError.asStateFlow()

    fun retryLoad() = viewModelScope.launch { _loadError.value = null; loadHouseholds() }

    private val _myName = MutableStateFlow("")
    val myName: StateFlow<String> = _myName.asStateFlow()

    private val _messages = Channel<String>(Channel.BUFFERED)
    val messages = _messages.receiveAsFlow()

    // ------------------------------------------------------------ offline

    private var cache: LocalCache? = null
    private val cacheMutex = Mutex()
    private val syncMutex = Mutex()

    private val _offline = MutableStateFlow(false)
    /** true se l'ultimo tentativo di contattare il server è fallito per mancanza di rete. */
    val offline: StateFlow<Boolean> = _offline.asStateFlow()

    private val _pending = MutableStateFlow<List<PendingOp>>(emptyList())
    /** Modifiche fatte sul telefono non ancora inviate al server. */
    val pending: StateFlow<List<PendingOp>> = _pending.asStateFlow()

    // ------------------------------------------------------------ invito tramite link

    private val _pendingInvite = MutableStateFlow<String?>(null)
    /** Codice ricevuto da un link d'invito, in attesa di conferma (o del login). */
    val pendingInvite: StateFlow<String?> = _pendingInvite.asStateFlow()

    fun onInviteLink(code: String) {
        val c = code.uppercase().filter { it.isLetterOrDigit() }.take(8)
        if (c.length == 8) _pendingInvite.value = c
    }

    fun dismissInvite() { _pendingInvite.value = null }

    fun acceptInvite() {
        val code = _pendingInvite.value ?: return
        _pendingInvite.value = null
        joinHousehold(code)
    }

    private var previewUserId: String? = null
    private var previewToday: LocalDate? = null

    /** Data odierna (simulabile negli screenshot). */
    fun today(): LocalDate = previewToday ?: LocalDate.now()
    val myId: String? get() = _repo.value?.currentUserId ?: cache?.userId?.takeIf { it.isNotBlank() } ?: previewUserId

    /** Solo per test e screenshot: mostra dati finti senza Supabase. */
    @androidx.annotation.VisibleForTesting
    fun showPreview(d: HouseholdData, userId: String, today: LocalDate? = null, offline: Boolean = false) {
        previewToday = today
        previewUserId = userId
        _data.value = d
        _households.value = listOf(d.household)
        _myName.value = d.nameOf(userId)
        _offline.value = offline
    }
    val myEmail: String? get() = _repo.value?.currentEmail

    val gate: StateFlow<Gate> = combine(configLoaded, _repo, session, _households) { loaded, repo, s, hh ->
        when {
            !loaded -> Gate.LOADING
            repo == null -> Gate.NEEDS_CONFIG
            s == null || s is SessionStatus.Initializing -> Gate.LOADING
            !s.isSignedIn() -> Gate.SIGNED_OUT
            hh == null -> Gate.LOADING
            hh.isEmpty() -> Gate.NO_HOUSEHOLD
            else -> Gate.READY
        }
    }.stateIn(viewModelScope, SharingStarted.Eagerly, Gate.LOADING)

    private var realtimeJob: Job? = null

    // ------------------------------------------------------------ aggiornamenti

    private val updater = UpdateChecker(BuildConfig.UPDATE_REPO)
    private val _update = MutableStateFlow<UpdateState>(UpdateState.Idle)
    val update: StateFlow<UpdateState> = _update.asStateFlow()
    private var updateJob: Job? = null

    /** [manual] = dal pulsante in "Altro": mostra anche "nessun aggiornamento" ed errori. */
    fun checkForUpdates(manual: Boolean) {
        if (updateJob?.isActive == true) return
        updateJob = viewModelScope.launch {
            if (!manual) {
                val last = settings.lastUpdateCheck.first()
                if (System.currentTimeMillis() - last < 12 * 3600_000L) return@launch
            } else _update.value = UpdateState.Checking
            runCatching { updater.latest() }
                .onSuccess { r ->
                    settings.setLastUpdateCheck(System.currentTimeMillis())
                    _update.value = when {
                        r != null && UpdateChecker.isNewer(r.version, BuildConfig.VERSION_NAME) -> UpdateState.Available(r)
                        manual -> UpdateState.UpToDate
                        else -> UpdateState.Idle
                    }
                }
                .onFailure {
                    if (it is kotlinx.coroutines.CancellationException) throw it
                    _update.value = if (manual) UpdateState.Failed("Controllo non riuscito: ${friendly(it)}", null) else UpdateState.Idle
                }
        }
    }

    fun downloadUpdate(release: AppRelease) {
        if (updateJob?.isActive == true) return
        val ctx = getApplication<Application>()
        updateJob = viewModelScope.launch {
            _update.value = UpdateState.Downloading(release, 0f)
            val file = ApkInstaller.updateFile(ctx)
            runCatching {
                updater.download(release, file) { p -> _update.value = UpdateState.Downloading(release, p) }
            }.onSuccess { installUpdate(release) }
                .onFailure {
                    if (it is kotlinx.coroutines.CancellationException) throw it
                    _update.value = UpdateState.Failed("Download non riuscito: ${friendly(it)}", release)
                }
        }
    }

    /** Chiamata anche al ritorno dalle impostazioni del permesso "installa app sconosciute". */
    fun installUpdate(release: AppRelease) {
        val ctx = getApplication<Application>()
        val file = ApkInstaller.updateFile(ctx)
        if (!file.exists()) { downloadUpdate(release); return }
        if (!ApkInstaller.canInstall(ctx)) { _update.value = UpdateState.NeedsPermission(release); return }
        runCatching { ApkInstaller.install(ctx, file) }
            .onSuccess { _update.value = UpdateState.Ready(release) }
            .onFailure { _update.value = UpdateState.Failed(it.message ?: "Installazione non riuscita", release) }
    }

    fun openInstallPermission() = ApkInstaller.openInstallPermissionSettings(getApplication())

    fun openReleasePage(release: AppRelease) = ApkInstaller.openInBrowser(getApplication(), release.pageUrl)

    fun dismissUpdate() {
        updateJob?.cancel()
        _update.value = UpdateState.Idle
    }

    init {
        viewModelScope.launch {
            val cfg = SupabaseConfig.fromBuild()
            if (cfg == null) {
                _initError.value = "Questa versione è stata compilata senza i dati del server Supabase."
            } else {
                runCatching { Repository(cfg) }
                    .onSuccess { _repo.value = it }
                    .onFailure { _initError.value = "Impossibile collegarsi a ${cfg.url}: ${it.message ?: it}" }
            }
            configLoaded.value = true
        }
        viewModelScope.launch {
            session.map { it.isSignedIn() }.distinctUntilChanged().collect { signedIn ->
                if (signedIn) onSignedIn() else {
                    realtimeJob?.cancel()
                    cache = null
                    _pending.value = emptyList()
                    _households.value = null
                    _data.value = null
                }
            }
        }
        viewModelScope.launch {
            combine(_households, settings.householdId) { hh, sel ->
                hh?.let { list -> list.firstOrNull { it.id == sel } ?: list.firstOrNull() }
            }.distinctUntilChanged { a, b -> a?.id == b?.id }.collect { h -> openHousehold(h) }
        }
        // Al ritorno della rete: invia le modifiche in attesa e ricarica.
        runCatching {
            val cm = app.getSystemService(ConnectivityManager::class.java)
            cm.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    viewModelScope.launch {
                        if (_offline.value || _pending.value.isNotEmpty()) refresh(showSpinner = false)
                    }
                }
                override fun onLost(network: Network) { _offline.value = true }
            })
        }
    }

    private suspend fun onSignedIn() {
        val repo = _repo.value ?: return
        val c = cacheMutex.withLock {
            store.load(repo.currentUserId).also { cache = it }
        }
        _pending.value = c.pending
        if (c.households.isNotEmpty()) {
            // apre subito con i dati salvati, poi aggiorna dal server
            _households.value = c.households
            _myName.value = c.myName
        }
        loadHouseholds()
        runCatching { repo.myDisplayName() }.getOrNull()?.takeIf { it.isNotBlank() }?.let { name ->
            _myName.value = name
            updateCache { it.copy(myName = name) }
        }
    }

    private fun openHousehold(h: Household?) {
        realtimeJob?.cancel()
        if (previewUserId != null) return
        if (h == null) { _data.value = null; return }
        val snap = cache?.snapshots?.get(h.id)
        _data.value = null
        publish(snap?.copy(household = h) ?: Snapshot(h))
        val repo = _repo.value ?: return
        realtimeJob = viewModelScope.launch {
            launch { refresh(showSpinner = false) }
            repo.changes(h.id).debounce(400).collect { refresh(showSpinner = false) }
        }
    }

    /** Mostra i dati di una casa con sopra le modifiche ancora in attesa. */
    private fun publish(snap: Snapshot, loaded: Boolean = _data.value?.loaded == true) {
        val (expenses, categories) = Offline.apply(snap.expenses, snap.categories, _pending.value, snap.household.id, myId)
        _data.value = HouseholdData(snap.household, snap.members, expenses, loaded || snap.expenses.isNotEmpty(), categories)
    }

    private suspend fun updateCache(change: (LocalCache) -> LocalCache) {
        cacheMutex.withLock {
            val c = cache ?: return
            val n = change(c)
            cache = n
            runCatching { store.save(n) }
        }
    }

    private fun isNetwork(t: Throwable): Boolean {
        var e: Throwable? = t
        while (e != null) {
            if (e is IOException) return true
            e = e.cause
        }
        return false
    }

    // ------------------------------------------------------------ loading

    private suspend fun loadHouseholds() {
        val repo = _repo.value ?: return
        runCatching { repo.households() }
            .onSuccess { hh ->
                _households.value = hh
                _loadError.value = null
                _offline.value = false
                updateCache { c -> c.copy(households = hh, snapshots = c.snapshots.filterKeys { k -> hh.any { it.id == k } }) }
            }
            .onFailure {
                if (it is kotlinx.coroutines.CancellationException) throw it
                if (isNetwork(it)) _offline.value = true
                when {
                    _households.value != null -> if (!isNetwork(it)) report(it)
                    else -> _loadError.value = friendly(it)
                }
            }
    }

    fun refresh() = viewModelScope.launch { refresh(showSpinner = true) }

    private suspend fun refresh(showSpinner: Boolean) {
        val repo = _repo.value ?: return
        val current = _data.value ?: return
        if (showSpinner) _refreshing.value = true
        try {
            sync()
            val id = current.household.id
            val hh = repo.households()
            _households.value = hh
            val h = hh.firstOrNull { it.id == id } ?: return
            val members = repo.members(id)
            val categories = repo.categories(id).ifEmpty { Category.defaults }
            val expenses = repo.expenses(id)
            _offline.value = false
            val snap = Snapshot(h, members, categories, expenses)
            updateCache { c -> c.copy(households = hh, snapshots = c.snapshots + (id to snap)) }
            if (_data.value?.household?.id == id) publish(snap, loaded = true)
            // ciò che si vede ora è "già visto": le notifiche mostreranno solo le novità successive
            settings.setLastActivitySeen(Instant.now().toString())
        } catch (t: Throwable) {
            if (t is kotlinx.coroutines.CancellationException) throw t
            if (isNetwork(t)) {
                _offline.value = true
                if (showSpinner) _messages.trySend("Sei offline: vedi i dati salvati sul telefono")
            } else report(t)
        } finally {
            _refreshing.value = false
        }
    }

    // ------------------------------------------------------------ coda offline

    /** Aggiunge modifiche alla coda, le mostra subito e prova a inviarle. */
    private fun enqueue(vararg ops: PendingOp) {
        _pending.value = _pending.value + ops
        viewModelScope.launch {
            updateCache { it.copy(pending = _pending.value) }
            _data.value?.let { d ->
                val snap = cache?.snapshots?.get(d.household.id) ?: Snapshot(d.household, d.members, d.categories, d.expenses)
                publish(snap)
            }
            refresh(showSpinner = false)
        }
    }

    /** Invia al server le modifiche in attesa, in ordine. Si ferma alla prima mancanza di rete. */
    private suspend fun sync() = syncMutex.withLock {
        val repo = _repo.value ?: return@withLock
        while (true) {
            val op = _pending.value.firstOrNull() ?: break
            try {
                when (op) {
                    is PendingOp.UpsertExpense -> repo.upsertExpenses(listOf(op.expense))
                    is PendingOp.DeleteExpense -> repo.deleteExpense(op.id)
                    is PendingOp.UpsertCategory -> repo.saveCategory(op.category)
                    is PendingOp.DeleteCategory -> repo.deleteCategory(op.householdId, op.key)
                }
            } catch (t: Throwable) {
                if (t is kotlinx.coroutines.CancellationException) throw t
                if (isNetwork(t)) { _offline.value = true; break }
                // rifiutata dal server (es. membro uscito dalla casa): la scartiamo per non bloccare la coda
                _messages.trySend("Una modifica non è stata salvata: ${friendly(t)}")
            }
            _pending.value = _pending.value.drop(1)
            updateCache { it.copy(pending = _pending.value) }
        }
    }

    // ------------------------------------------------------------ helpers

    private fun report(t: Throwable) { _messages.trySend(friendly(t)) }

    fun toast(msg: String) { _messages.trySend(msg) }

    /** Operazioni che richiedono il server (account, case): niente coda offline. */
    private fun launchBusy(block: suspend (Repository) -> Unit): Job = viewModelScope.launch {
        val repo = _repo.value ?: return@launch
        _busy.value = true
        try { block(repo) } catch (t: Throwable) {
            if (t is kotlinx.coroutines.CancellationException) throw t
            if (isNetwork(t)) _messages.trySend("Serve una connessione a Internet per questa operazione") else report(t)
        } finally { _busy.value = false }
    }

    // ------------------------------------------------------------ config / tema

    fun setTheme(mode: ThemeMode) = viewModelScope.launch { settings.setTheme(mode) }

    // ------------------------------------------------------------ notifiche

    fun setNotifyActivity(on: Boolean) = viewModelScope.launch {
        settings.setNotifyActivity(on)
        com.nanobuo.myfifty.notify.ActivityWorker.schedule(getApplication())
    }

    fun setNotifyReminders(on: Boolean) = viewModelScope.launch {
        settings.setNotifyReminders(on)
        com.nanobuo.myfifty.notify.ActivityWorker.schedule(getApplication())
    }

    // ------------------------------------------------------------ auth

    fun signIn(email: String, password: String) = launchBusy { it.signIn(email, password) }

    fun signUp(name: String, email: String, password: String) = launchBusy {
        val loggedIn = it.signUp(name, email, password)
        if (!loggedIn) _messages.send("Registrazione completata: conferma l'indirizzo dal link che ti abbiamo inviato via email, poi accedi.")
    }

    fun resetPassword(email: String) = launchBusy {
        it.resetPassword(email)
        _messages.send("Se l'indirizzo è registrato riceverai un'email per reimpostare la password.")
    }

    /** Esce dall'account; le modifiche non sincronizzate vengono perse (la UI avvisa prima). */
    fun signOut() = viewModelScope.launch {
        val repo = _repo.value ?: return@launch
        _busy.value = true
        try {
            runCatching { repo.signOut() }
            cacheMutex.withLock { cache = null; store.clear() }
            _pending.value = emptyList()
            settings.setHouseholdId(null)
        } finally { _busy.value = false }
    }

    fun updateName(name: String) = launchBusy {
        it.updateDisplayName(name)
        _myName.value = name.trim()
        updateCache { c -> c.copy(myName = name.trim()) }
        refresh(false)
    }

    // ------------------------------------------------------------ case

    fun createHousehold(name: String) = launchBusy {
        val h = it.createHousehold(name)
        settings.setHouseholdId(h.id)
        loadHouseholds()
    }

    fun joinHousehold(code: String) = launchBusy {
        val h = it.joinHousehold(code)
        settings.setHouseholdId(h.id)
        loadHouseholds()
        _messages.send("Sei entrato in \"${h.name}\"")
    }

    fun selectHousehold(id: String) = viewModelScope.launch { settings.setHouseholdId(id) }

    fun renameHousehold(name: String) = launchBusy {
        val h = _data.value?.household ?: return@launchBusy
        it.renameHousehold(h.id, name)
        refresh(false)
    }

    fun regenerateInvite() = launchBusy {
        val h = _data.value?.household ?: return@launchBusy
        it.regenerateInvite(h.id)
        refresh(false)
        _messages.send("Nuovo codice invito generato")
    }

    fun leaveHousehold() = launchBusy {
        val h = _data.value?.household ?: return@launchBusy
        it.leaveHousehold(h.id)
        _pending.value = _pending.value.filter { op -> op.householdId != h.id }
        updateCache { c -> c.copy(pending = _pending.value, snapshots = c.snapshots - h.id) }
        settings.setHouseholdId(null)
        loadHouseholds()
    }

    // ------------------------------------------------------------ movimenti (funzionano anche offline)

    fun saveExpense(e: ExpenseWrite, onDone: () -> Unit) {
        enqueue(PendingOp.UpsertExpense(e.copy(id = e.id ?: UUID.randomUUID().toString())))
        onDone()
    }

    fun deleteExpense(id: String, onDone: () -> Unit) {
        val h = _data.value?.household ?: return
        enqueue(PendingOp.DeleteExpense(h.id, id))
        onDone()
    }

    fun pendingRecurring(month: YearMonth): List<Expense> =
        _data.value?.let { Recurring.pending(it.expenses, month) }.orEmpty()

    fun addRecurring(month: YearMonth) {
        val list = pendingRecurring(month).map { e -> Recurring.copyInto(e, month) }
        if (list.isEmpty()) return
        enqueue(*list.map { PendingOp.UpsertExpense(it) }.toTypedArray())
        _messages.trySend(if (list.size == 1) "Aggiunta 1 spesa ricorrente" else "Aggiunte ${list.size} spese ricorrenti")
    }

    // ------------------------------------------------------------ categorie (funzionano anche offline)

    /** Crea o aggiorna una categoria; restituisce la chiave (utile per selezionarla subito). */
    fun saveCategory(c: Category, onDone: (String) -> Unit = {}) {
        val h = _data.value?.household ?: return
        val cat = c.copy(householdId = h.id, name = c.name.trim().take(40))
        enqueue(PendingOp.UpsertCategory(cat))
        onDone(cat.key)
    }

    fun deleteCategory(key: String) {
        val h = _data.value?.household ?: return
        enqueue(PendingOp.DeleteCategory(h.id, key))
        _messages.trySend("Categoria eliminata: i suoi movimenti sono ora in \"Altro\"")
    }

    // ------------------------------------------------------------ saldo di fine mese

    /** Registra un pagamento tra membri: oggi se si salda il mese in corso, altrimenti l'ultimo giorno del mese. */
    fun recordTransfer(t: Ledger.Transfer, month: YearMonth) {
        val h = _data.value?.household ?: return
        enqueue(
            PendingOp.UpsertExpense(
                ExpenseWrite(
                    id = UUID.randomUUID().toString(), householdId = h.id, kind = ExpenseKind.SETTLEMENT.key,
                    description = "Saldo", category = Category.OTHER, amountCents = t.amountCents,
                    date = minOf(month.atEndOfMonth(), LocalDate.now()).toString(),
                    paidBy = t.from, splitAmong = listOf(t.to),
                    recurring = false, notes = "",
                )
            )
        )
        _messages.trySend("Saldo registrato")
    }

    // ------------------------------------------------------------ import / export

    fun exportJson(): String? = _data.value?.let { ImportExport.exportJson(it.household, it.members, it.categories, it.expenses) }

    fun exportCsv(): String? = _data.value?.let { ImportExport.exportCsv(it.members, it.categories, it.expenses) }

    fun prepareImport(text: String): Result<ImportExport.ImportResult> = runCatching {
        val d = requireNotNull(_data.value) { "Nessuna casa selezionata" }
        ImportExport.parse(text, d.household, d.members, d.categories, d.expenses)
    }

    fun applyImport(result: ImportExport.ImportResult) {
        enqueue(
            *(result.newCategories.map { PendingOp.UpsertCategory(it) } +
                result.toWrite.map { PendingOp.UpsertExpense(it.copy(id = it.id ?: UUID.randomUUID().toString())) }).toTypedArray()
        )
        _messages.trySend("Import completato: ${result.newCount} nuovi, ${result.updatedCount} aggiornati")
    }

    suspend fun awaitReady() { gate.first { it != Gate.LOADING } }

    companion object {
        fun friendly(t: Throwable): String {
            val m = (t.message ?: t.toString())
            return when {
                m.contains("Invalid login credentials", true) -> "Email o password non corretti"
                m.contains("Email not confirmed", true) -> "Devi prima confermare l'email (controlla la posta)"
                m.contains("User already registered", true) -> "Esiste già un account con questa email"
                m.contains("Password should be", true) -> "La password deve avere almeno 6 caratteri"
                m.contains("codice invito non valido", true) -> "Codice invito non valido"
                m.contains("Unable to resolve host", true) || m.contains("UnknownHost", true) ||
                    m.contains("timeout", true) || m.contains("Failed to connect", true) ->
                    "Connessione assente o server non raggiungibile"
                m.contains("JWT", true) -> "Sessione scaduta, accedi di nuovo"
                m.contains("relation", true) && m.contains("does not exist", true) ||
                    m.contains("Could not find the function", true) || m.contains("schema cache", true) ->
                    "Il database non è configurato: esegui supabase/schema.sql nel progetto Supabase"
                else -> m.lineSequence().firstOrNull()?.take(200) ?: "Errore sconosciuto"
            }
        }
    }
}
