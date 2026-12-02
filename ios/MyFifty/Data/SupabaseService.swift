import Foundation
import MyFiftyCore
import Supabase

struct SupabaseConfig {
    let url: URL
    let key: String

    /// Legge URL e chiave inseriti nell'app in fase di build (Info.plist ← Config/Supabase.xcconfig).
    static func fromBundle(_ bundle: Bundle = .main) -> SupabaseConfig? {
        let rawURL = (bundle.object(forInfoDictionaryKey: "SupabaseURL") as? String ?? "").trimmingCharacters(in: .whitespaces)
        let key = (bundle.object(forInfoDictionaryKey: "SupabaseKey") as? String ?? "").trimmingCharacters(in: .whitespaces)
        // tiene solo schema e host ("https://abc.supabase.co/rest/v1" → "https://abc.supabase.co")
        guard let comps = URLComponents(string: rawURL), let host = comps.host, !host.isEmpty, !key.isEmpty else { return nil }
        var c = URLComponents()
        c.scheme = comps.scheme ?? "https"
        c.host = host
        c.port = comps.port
        guard let url = c.url else { return nil }
        return SupabaseConfig(url: url, key: key)
    }
}

/// Accesso a Supabase: autenticazione, case, membri, categorie, movimenti e realtime.
final class SupabaseService: @unchecked Sendable {
    let client: SupabaseClient

    init(_ config: SupabaseConfig) {
        client = SupabaseClient(
            supabaseURL: config.url,
            supabaseKey: config.key,
            options: SupabaseClientOptions(auth: .init(emitLocalSessionAsInitialSession: true))
        )
    }

    /// Gli id di Postgres sono in minuscolo, UUID di Swift in maiuscolo: normalizziamo.
    var currentUserId: String? { client.auth.currentUser?.id.uuidString.lowercased() }
    var currentEmail: String? { client.auth.currentUser?.email }

    // MARK: Auth

    func signIn(email: String, password: String) async throws {
        _ = try await client.auth.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
    }

    /// true se l'utente è già dentro (conferma email disattivata).
    func signUp(name: String, email: String, password: String) async throws -> Bool {
        let r = try await client.auth.signUp(
            email: email.trimmingCharacters(in: .whitespaces),
            password: password,
            data: ["display_name": .string(name.trimmingCharacters(in: .whitespaces))]
        )
        return r.session != nil
    }

    func resetPassword(email: String) async throws {
        try await client.auth.resetPasswordForEmail(email.trimmingCharacters(in: .whitespaces))
    }

    func signOut() async throws { try await client.auth.signOut() }

    private struct ProfileRow: Decodable { let display_name: String? }

    func myDisplayName() async throws -> String {
        guard let id = currentUserId else { return "" }
        let rows: [ProfileRow] = try await client.from("profiles").select("display_name").eq("id", value: id).execute().value
        return rows.first?.display_name ?? ""
    }

    func updateDisplayName(_ name: String) async throws {
        guard let id = currentUserId else { return }
        try await client.from("profiles").update(["display_name": name.trimmingCharacters(in: .whitespaces)], returning: .minimal)
            .eq("id", value: id).execute()
    }

    // MARK: Case

    func households() async throws -> [Household] {
        try await client.from("households").select().order("created_at").execute().value
    }

    func createHousehold(name: String) async throws -> Household {
        try await client.rpc("create_household", params: ["p_name": name.trimmingCharacters(in: .whitespaces)]).execute().value
    }

    func joinHousehold(code: String) async throws -> Household {
        try await client.rpc("join_household", params: ["p_code": code.trimmingCharacters(in: .whitespaces).uppercased()]).execute().value
    }

    func regenerateInvite(householdId: String) async throws {
        try await client.rpc("regenerate_invite_code", params: ["p_household": householdId]).execute()
    }

    func leaveHousehold(householdId: String) async throws {
        try await client.rpc("leave_household", params: ["p_household": householdId]).execute()
    }

    func renameHousehold(householdId: String, name: String) async throws {
        try await client.from("households").update(["name": name.trimmingCharacters(in: .whitespaces)], returning: .minimal)
            .eq("id", value: householdId).execute()
    }

    private struct MemberRow: Decodable {
        struct Profile: Decodable { let display_name: String? }
        let user_id: String
        let role: String?
        let profiles: Profile?
    }

    func members(householdId: String) async throws -> [Member] {
        let rows: [MemberRow] = try await client.from("household_members")
            .select("user_id, role, profiles(id, display_name)")
            .eq("household_id", value: householdId)
            .execute().value
        return rows.map {
            let name = ($0.profiles?.display_name ?? "").trimmingCharacters(in: .whitespaces)
            return Member(id: $0.user_id.lowercased(), name: name.isEmpty ? "Membro" : name, role: $0.role ?? "member")
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: Registro attività

    /// Attività degli altri membri (di tutte le mie case) successive a `since` (ISO-8601).
    func activity(since: String, excluding me: String) async throws -> [Activity] {
        try await client.from("activity").select()
            .gt("created_at", value: since)
            .neq("actor", value: me)
            .order("created_at")
            .limit(50)
            .execute().value
    }

    /// Attende che la sessione salvata sia caricata (e rinnovata se serve).
    func ensureSession() async -> Bool { (try? await client.auth.session) != nil }

    // MARK: Categorie

    func categories(householdId: String) async throws -> [MyFiftyCore.Category] {
        try await client.from("categories").select().eq("household_id", value: householdId)
            .order("position").order("name").execute().value
    }

    func saveCategory(_ c: MyFiftyCore.Category) async throws {
        try await client.from("categories").upsert(c, returning: .minimal).execute()
    }

    func insertCategories(_ list: [MyFiftyCore.Category]) async throws {
        guard !list.isEmpty else { return }
        try await client.from("categories").upsert(list, returning: .minimal).execute()
    }

    /// I movimenti della categoria passano ad "Altro" (trigger lato server).
    func deleteCategory(householdId: String, key: String) async throws {
        try await client.from("categories").delete(returning: .minimal)
            .eq("household_id", value: householdId).eq("key", value: key).execute()
    }

    // MARK: Movimenti

    func expenses(householdId: String) async throws -> [Expense] {
        let page = 1000
        var out: [Expense] = []
        var from = 0
        while true {
            let chunk: [Expense] = try await client.from("expenses").select()
                .eq("household_id", value: householdId)
                .order("expense_date", ascending: false)
                .order("created_at", ascending: false)
                .range(from: from, to: from + page - 1)
                .execute().value
            out += chunk
            if chunk.count < page { break }
            from += page
        }
        return out
    }

    func insertExpense(_ e: ExpenseWrite) async throws {
        try await client.from("expenses").insert(e, returning: .minimal).execute()
    }

    func updateExpense(_ e: ExpenseWrite) async throws {
        try await client.from("expenses").update(e, returning: .minimal).eq("id", value: e.id).execute()
    }

    func upsertExpenses(_ list: [ExpenseWrite]) async throws {
        var i = 0
        while i < list.count {
            let chunk = Array(list[i..<min(i + 500, list.count)])
            try await client.from("expenses").upsert(chunk, returning: .minimal).execute()
            i += 500
        }
    }

    func deleteExpense(id: String) async throws {
        try await client.from("expenses").delete(returning: .minimal).eq("id", value: id).execute()
    }

    // MARK: Realtime

    /// Un evento ogni volta che qualcuno modifica movimenti, membri o categorie della casa.
    func changes(householdId: String) -> AsyncStream<Void> {
        AsyncStream { continuation in
            let client = self.client
            let task = Task {
                let channel = client.channel("household-\(householdId)-\(UUID().uuidString)")
                let filter = RealtimePostgresFilter.eq("household_id", value: householdId)
                let expenses = channel.postgresChange(AnyAction.self, schema: "public", table: "expenses", filter: filter)
                let members = channel.postgresChange(AnyAction.self, schema: "public", table: "household_members", filter: filter)
                let categories = channel.postgresChange(AnyAction.self, schema: "public", table: "categories", filter: filter)
                // gli eventi DELETE non sono filtrabili lato server
                let expenseDeletes = channel.postgresChange(DeleteAction.self, schema: "public", table: "expenses")
                let categoryDeletes = channel.postgresChange(DeleteAction.self, schema: "public", table: "categories")
                try? await channel.subscribeWithError()
                await withTaskGroup(of: Void.self) { group in
                    group.addTask { for await _ in expenses { continuation.yield() } }
                    group.addTask { for await _ in members { continuation.yield() } }
                    group.addTask { for await _ in categories { continuation.yield() } }
                    group.addTask { for await _ in expenseDeletes { continuation.yield() } }
                    group.addTask { for await _ in categoryDeletes { continuation.yield() } }
                }
                await client.removeChannel(channel)
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// Controllo aggiornamenti dalle GitHub Releases (repository pubblico).
enum UpdateService {
    static func latest(repo: String) async throws -> AppRelease? {
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("myFifty-ios", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 15
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { return nil }
        guard (200..<300).contains(code) else { throw URLError(.badServerResponse) }
        return AppRelease.parse(data)
    }
}
