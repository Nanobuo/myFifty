import Foundation
import Observation
import SwiftUI
import MyFiftyCore

enum Gate { case loading, notConfigured, signedOut, noHousehold, ready }

enum ThemeMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String {
        switch self { case .system: "Sistema"; case .light: "Chiaro"; case .dark: "Scuro" }
    }
    var colorScheme: ColorScheme? {
        switch self { case .system: nil; case .light: .light; case .dark: .dark }
    }
}

enum UpdateState: Equatable {
    case idle, checking, upToDate
    case available(AppRelease)
    case failed(String)
}

/// Dati della casa selezionata.
struct HouseholdData {
    var household: Household
    var members: [Member] = []
    var expenses: [Expense] = []
    var categories: [MyFiftyCore.Category] = MyFiftyCore.Category.defaults
    var loaded = false

    func categoryOf(_ key: String) -> MyFiftyCore.Category {
        categories.first { $0.key == key } ?? .unknown(key)
    }
    func member(_ id: String) -> Member? { members.first { $0.id == id } }
    func nameOf(_ id: String) -> String { member(id)?.name ?? "Ex membro" }
    var memberIds: [String] { members.map(\.id) }
    var currency: String { household.currency }
}

/// Stato e azioni dell'app (stessa logica di AppViewModel su Android).
@MainActor
@Observable
final class AppModel {
    var theme: ThemeMode {
        didSet { if !isDemo { UserDefaults.standard.set(theme.rawValue, forKey: "theme") } }
    }

    private(set) var service: SupabaseService?
    private(set) var initError: String?
    private(set) var isAuthenticated: Bool?   // nil = sessione in caricamento
    private(set) var households: [Household]?
    private(set) var loadError: String?
    private(set) var data: HouseholdData?
    private(set) var busy = false
    private(set) var refreshing = false
    private(set) var myName = ""
    var toast: String?
    var update: UpdateState = .idle

    // modalità demo (screenshot / prova senza server)
    private(set) var isDemo = false
    private var demoUserId: String?
    private var todayOverride: Day?

    private var authTask: Task<Void, Never>?
    private var realtimeTask: Task<Void, Never>?

    private var selectedHouseholdId: String? {
        get { UserDefaults.standard.string(forKey: "household_id") }
        set { UserDefaults.standard.set(newValue, forKey: "household_id") }
    }

    var gate: Gate {
        if isDemo { return .ready }
        if service == nil { return initError == nil ? .loading : .notConfigured }
        guard let authed = isAuthenticated else { return .loading }
        if !authed { return .signedOut }
        guard let hh = households else { return .loading }
        return hh.isEmpty ? .noHousehold : .ready
    }

    var myId: String? { demoUserId ?? service?.currentUserId }
    var myEmail: String? { isDemo ? "anna@esempio.it" : service?.currentEmail }
    func today() -> Day { todayOverride ?? Day.today() }

    static var appVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0" }

    init() {
        theme = ThemeMode(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .system
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-demo") {
            loadDemo(dark: args.contains("-demoDark"))
            return
        }
        configure()
    }

    private func configure() {
        guard let cfg = SupabaseConfig.fromBundle() else {
            initError = "Questa versione è stata compilata senza i dati del server Supabase."
            return
        }
        let s = SupabaseService(cfg)
        service = s
        authTask = Task { [weak self] in
            for await (_, session) in s.client.auth.authStateChanges {
                await self?.onAuth(authenticated: session != nil)
            }
        }
    }

    private func onAuth(authenticated: Bool) async {
        let was = isAuthenticated
        isAuthenticated = authenticated
        guard was != authenticated else { return }
        if authenticated {
            await loadHouseholds()
            myName = (try? await service?.myDisplayName()) ?? ""
        } else {
            realtimeTask?.cancel()
            households = nil
            data = nil
        }
    }

    // MARK: caricamento

    func loadHouseholds() async {
        guard let s = service else { return }
        do {
            let hh = try await s.households()
            households = hh
            loadError = nil
            selectCurrent()
        } catch is CancellationError {
        } catch {
            if households == nil { loadError = Self.friendly(error) } else { show(error) }
        }
    }

    func retryLoad() { loadError = nil; Task { await loadHouseholds() } }

    private func selectCurrent() {
        guard let hh = households else { return }
        let h = hh.first { $0.id == selectedHouseholdId } ?? hh.first
        guard let h else { data = nil; return }
        if data?.household.id != h.id { open(h) } else { data?.household = h }
    }

    private func open(_ h: Household) {
        realtimeTask?.cancel()
        data = HouseholdData(household: h)
        guard let s = service else { return }
        realtimeTask = Task { [weak self] in
            await self?.refresh(spinner: false)
            var pending: Task<Void, Never>?
            for await _ in s.changes(householdId: h.id) {
                // raggruppa raffiche di eventi
                pending?.cancel()
                pending = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(400))
                    guard !Task.isCancelled else { return }
                    await self?.refresh(spinner: false)
                }
            }
        }
    }

    func refresh(spinner: Bool = true) async {
        guard !isDemo, let s = service, let current = data else { return }
        if spinner { refreshing = true }
        defer { refreshing = false }
        do {
            let id = current.household.id
            let hh = try await s.households()
            households = hh
            guard let h = hh.first(where: { $0.id == id }) else { selectCurrent(); return }
            async let members = s.members(householdId: id)
            async let categories = s.categories(householdId: id)
            async let expenses = s.expenses(householdId: id)
            let (m, c, e) = try await (members, categories, expenses)
            if data?.household.id == id {
                data = HouseholdData(household: h, members: m, expenses: e,
                                     categories: c.isEmpty ? MyFiftyCore.Category.defaults : c, loaded: true)
            }
        } catch is CancellationError {
        } catch {
            show(error)
        }
    }

    // MARK: helpers

    func show(_ message: String) { toast = message }
    private func show(_ error: Error) { toast = Self.friendly(error) }

    /// Esegue un'azione sul server mostrando l'attesa e gli errori. Restituisce true se riuscita.
    @discardableResult
    private func run(_ action: (SupabaseService) async throws -> Void) async -> Bool {
        if isDemo { show("Modalità demo: le modifiche non vengono salvate"); return false }
        guard let s = service else { return false }
        busy = true
        defer { busy = false }
        do { try await action(s); return true } catch is CancellationError { return false } catch { show(error); return false }
    }

    // MARK: auth

    func signIn(email: String, password: String) async {
        await run { try await $0.signIn(email: email, password: password) }
    }

    func signUp(name: String, email: String, password: String) async {
        await run { s in
            let loggedIn = try await s.signUp(name: name, email: email, password: password)
            if !loggedIn { show("Registrazione completata: conferma l'indirizzo dal link che ti abbiamo inviato via email, poi accedi.") }
        }
    }

    func resetPassword(email: String) async {
        if await run({ try await $0.resetPassword(email: email) }) {
            show("Se l'indirizzo è registrato riceverai un'email per reimpostare la password.")
        }
    }

    func signOut() async {
        await run { try await $0.signOut() }
        selectedHouseholdId = nil
    }

    func updateName(_ name: String) async {
        if await run({ try await $0.updateDisplayName(name) }) {
            myName = name.trimmingCharacters(in: .whitespaces)
            await refresh(spinner: false)
        }
    }

    // MARK: case

    func createHousehold(name: String) async -> Bool {
        await run { s in
            let h = try await s.createHousehold(name: name)
            selectedHouseholdId = h.id
            await loadHouseholds()
        }
    }

    func joinHousehold(code: String) async -> Bool {
        await run { s in
            let h = try await s.joinHousehold(code: code)
            selectedHouseholdId = h.id
            await loadHouseholds()
            show("Sei entrato in \"\(h.name)\"")
        }
    }

    func selectHousehold(_ id: String) {
        selectedHouseholdId = id
        selectCurrent()
    }

    func renameHousehold(_ name: String) async {
        guard let h = data?.household else { return }
        if await run({ try await $0.renameHousehold(householdId: h.id, name: name) }) { await refresh(spinner: false) }
    }

    func regenerateInvite() async {
        guard let h = data?.household else { return }
        if await run({ try await $0.regenerateInvite(householdId: h.id) }) {
            await refresh(spinner: false)
            show("Nuovo codice invito generato")
        }
    }

    func leaveHousehold() async {
        guard let h = data?.household else { return }
        if await run({ try await $0.leaveHousehold(householdId: h.id) }) {
            realtimeTask?.cancel()
            data = nil
            selectedHouseholdId = nil
            await loadHouseholds()
        }
    }

    // MARK: movimenti

    func saveExpense(_ e: ExpenseWrite, isNew: Bool) async -> Bool {
        let ok = await run { s in
            if isNew { try await s.insertExpense(e) } else { try await s.updateExpense(e) }
        }
        if ok { await refresh(spinner: false) }
        return ok
    }

    func deleteExpense(id: String) async -> Bool {
        let ok = await run { try await $0.deleteExpense(id: id) }
        if ok { await refresh(spinner: false) }
        return ok
    }

    func pendingRecurring(_ month: YearMonth) -> [Expense] {
        data.map { Recurring.pending($0.expenses, target: month) } ?? []
    }

    func addRecurring(_ month: YearMonth) async {
        let list = pendingRecurring(month).map { Recurring.copy($0, into: month) }
        guard !list.isEmpty else { return }
        if await run({ try await $0.upsertExpenses(list) }) {
            await refresh(spinner: false)
            show(list.count == 1 ? "Aggiunta 1 spesa ricorrente" : "Aggiunte \(list.count) spese ricorrenti")
        }
    }

    /// Registra un pagamento tra membri: oggi se si salda il mese in corso, altrimenti l'ultimo giorno del mese.
    func recordTransfer(_ t: Ledger.Transfer, month: YearMonth) async {
        guard let h = data?.household else { return }
        let day = min(month.atEndOfMonth, today())
        let w = ExpenseWrite(householdId: h.id, kind: .settlement, description: "Saldo", category: MyFiftyCore.Category.other,
                             amountCents: t.amountCents, date: day, paidBy: t.from, splitAmong: [t.to],
                             recurring: false, notes: "")
        if await run({ try await $0.insertExpense(w) }) {
            await refresh(spinner: false)
            show("Saldo registrato")
        }
    }

    // MARK: categorie

    /// Crea o aggiorna una categoria; restituisce la chiave salvata.
    func saveCategory(_ c: MyFiftyCore.Category) async -> String? {
        guard let h = data?.household else { return nil }
        var cat = c
        cat.householdId = h.id
        cat.name = String(c.name.trimmingCharacters(in: .whitespaces).prefix(40))
        if await run({ try await $0.saveCategory(cat) }) {
            await refresh(spinner: false)
            return cat.key
        }
        return nil
    }

    func deleteCategory(_ key: String) async {
        guard let h = data?.household else { return }
        if await run({ try await $0.deleteCategory(householdId: h.id, key: key) }) {
            await refresh(spinner: false)
            show("Categoria eliminata: i suoi movimenti sono ora in \"Altro\"")
        }
    }

    // MARK: import / export

    func exportJSON() throws -> Data {
        guard let d = data else { throw CocoaError(.fileNoSuchFile) }
        return try ImportExport.exportJSON(household: d.household, members: d.members, categories: d.categories, expenses: d.expenses)
    }

    func exportCSV() -> Data {
        guard let d = data else { return Data() }
        return Data(ImportExport.exportCSV(members: d.members, categories: d.categories, expenses: d.expenses).utf8)
    }

    func prepareImport(_ text: String) throws -> ImportExport.ImportResult {
        guard let d = data else { throw CocoaError(.fileReadUnknown) }
        return try ImportExport.parse(text, household: d.household, members: d.members, categories: d.categories, existing: d.expenses)
    }

    func applyImport(_ r: ImportExport.ImportResult) async {
        if await run({ s in
            try await s.insertCategories(r.newCategories)
            try await s.upsertExpenses(r.toWrite)
        }) {
            await refresh(spinner: false)
            show("Import completato: \(r.newCount) nuovi, \(r.updatedCount) aggiornati")
        }
    }

    // MARK: aggiornamenti

    private var lastUpdateCheck: Date {
        get { UserDefaults.standard.object(forKey: "last_update_check") as? Date ?? .distantPast }
        set { UserDefaults.standard.set(newValue, forKey: "last_update_check") }
    }

    func checkForUpdates(manual: Bool) async {
        if isDemo { return }
        if !manual && Date().timeIntervalSince(lastUpdateCheck) < 12 * 3600 { return }
        if manual { update = .checking }
        let repo = Bundle.main.object(forInfoDictionaryKey: "UpdateRepo") as? String ?? "Nanobuo/myFifty"
        do {
            let r = try await UpdateService.latest(repo: repo)
            lastUpdateCheck = Date()
            if let r, Versions.isNewer(r.version, than: Self.appVersion) { update = .available(r) }
            else { update = manual ? .upToDate : .idle }
        } catch {
            update = manual ? .failed("Controllo non riuscito: \(Self.friendly(error))") : .idle
        }
    }

    // MARK: errori

    static func friendly(_ error: Error) -> String {
        let m = "\(error.localizedDescription) \(error)"
        func has(_ s: String) -> Bool { m.range(of: s, options: .caseInsensitive) != nil }
        if has("Invalid login credentials") { return "Email o password non corretti" }
        if has("Email not confirmed") { return "Devi prima confermare l'email (controlla la posta)" }
        if has("User already registered") { return "Esiste già un account con questa email" }
        if has("Password should be") { return "La password deve avere almeno 6 caratteri" }
        if has("codice invito non valido") { return "Codice invito non valido" }
        if (error as? URLError) != nil || has("offline") || has("timed out") || has("could not connect") {
            return "Connessione assente o server non raggiungibile"
        }
        if has("JWT") { return "Sessione scaduta, accedi di nuovo" }
        if (has("relation") && has("does not exist")) || has("Could not find the function") || has("schema cache") {
            return "Il database non è configurato: esegui supabase/schema.sql nel progetto Supabase"
        }
        return String(error.localizedDescription.prefix(200))
    }

    // MARK: demo

    private func loadDemo(dark: Bool) {
        isDemo = true
        if dark { theme = .dark }
        demoUserId = "a"
        let t = Day.today()
        todayOverride = t.yearMonth.atDay(3)   // inizio mese: mostra il saldo del mese precedente
        let d = DemoData.make(today: todayOverride!)
        data = d
        households = [d.household]
        myName = "Anna"
        isAuthenticated = true
    }
}
