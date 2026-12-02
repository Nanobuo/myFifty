import Foundation

public struct Household: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var inviteCode: String
    public var currency: String
    public var createdBy: String?

    public init(id: String, name: String, inviteCode: String = "", currency: String = "EUR", createdBy: String? = nil) {
        self.id = id; self.name = name; self.inviteCode = inviteCode; self.currency = currency; self.createdBy = createdBy
    }

    enum CodingKeys: String, CodingKey {
        case id, name, currency
        case inviteCode = "invite_code"
        case createdBy = "created_by"
    }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        inviteCode = try c.decodeIfPresent(String.self, forKey: .inviteCode) ?? ""
        currency = try c.decodeIfPresent(String.self, forKey: .currency) ?? "EUR"
        createdBy = try c.decodeIfPresent(String.self, forKey: .createdBy)
    }
}

public struct Member: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var role: String
    public init(id: String, name: String, role: String = "member") { self.id = id; self.name = name; self.role = role }
}

public enum ExpenseKind: String, Codable, CaseIterable, Sendable {
    case expense, refund
    /// pagamento tra membri per pareggiare i conti (creato dal saldo di fine mese)
    case settlement

    public var label: String {
        switch self {
        case .expense: "Spesa"
        case .refund: "Rimborso"
        case .settlement: "Saldo"
        }
    }

    public static func from(_ key: String) -> ExpenseKind { ExpenseKind(rawValue: key) ?? .expense }
}

/// Movimento così come è salvato su Supabase (tabella `expenses`).
public struct Expense: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var householdId: String
    public var kind: ExpenseKind
    public var description: String
    public var category: String
    public var amountCents: Int64
    public var date: Day
    public var paidBy: String
    public var splitAmong: [String]
    public var recurring: Bool
    public var notes: String?
    public var updatedBy: String?
    public var updatedAt: String?

    public init(
        id: String, householdId: String, kind: ExpenseKind = .expense, description: String = "",
        category: String = Category.other, amountCents: Int64, date: Day, paidBy: String,
        splitAmong: [String], recurring: Bool = false, notes: String? = nil,
        updatedBy: String? = nil, updatedAt: String? = nil
    ) {
        self.id = id; self.householdId = householdId; self.kind = kind; self.description = description
        self.category = category; self.amountCents = amountCents; self.date = date; self.paidBy = paidBy
        self.splitAmong = splitAmong; self.recurring = recurring; self.notes = notes
        self.updatedBy = updatedBy; self.updatedAt = updatedAt
    }

    public var yearMonth: YearMonth { date.yearMonth }

    enum CodingKeys: String, CodingKey {
        case id, kind, description, category, recurring, notes
        case householdId = "household_id"
        case amountCents = "amount_cents"
        case date = "expense_date"
        case paidBy = "paid_by"
        case splitAmong = "split_among"
        case updatedBy = "updated_by"
        case updatedAt = "updated_at"
    }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        householdId = try c.decode(String.self, forKey: .householdId)
        kind = ExpenseKind.from(try c.decodeIfPresent(String.self, forKey: .kind) ?? "expense")
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? Category.other
        amountCents = try c.decode(Int64.self, forKey: .amountCents)
        date = try c.decode(Day.self, forKey: .date)
        paidBy = try c.decode(String.self, forKey: .paidBy)
        splitAmong = try c.decode([String].self, forKey: .splitAmong)
        recurring = try c.decodeIfPresent(Bool.self, forKey: .recurring) ?? false
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        updatedBy = try c.decodeIfPresent(String.self, forKey: .updatedBy)
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
    }

    public var write: ExpenseWrite {
        ExpenseWrite(id: id, householdId: householdId, kind: kind, description: description, category: category,
                     amountCents: amountCents, date: date, paidBy: paidBy, splitAmong: splitAmong,
                     recurring: recurring, notes: notes ?? "")
    }
}

/// Payload di scrittura (insert / update / upsert).
public struct ExpenseWrite: Codable, Hashable, Sendable {
    public var id: String
    public var householdId: String
    public var kind: ExpenseKind
    public var description: String
    public var category: String
    public var amountCents: Int64
    public var date: Day
    public var paidBy: String
    public var splitAmong: [String]
    public var recurring: Bool
    public var notes: String

    public init(id: String = UUID().uuidString.lowercased(), householdId: String, kind: ExpenseKind, description: String,
                category: String, amountCents: Int64, date: Day, paidBy: String, splitAmong: [String],
                recurring: Bool, notes: String) {
        self.id = id; self.householdId = householdId; self.kind = kind; self.description = description
        self.category = category; self.amountCents = amountCents; self.date = date; self.paidBy = paidBy
        self.splitAmong = splitAmong; self.recurring = recurring; self.notes = notes
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, description, category, recurring, notes
        case householdId = "household_id"
        case amountCents = "amount_cents"
        case date = "expense_date"
        case paidBy = "paid_by"
        case splitAmong = "split_among"
    }
}

/// Categoria di spesa di una casa (tabella `categories`).
public struct Category: Codable, Hashable, Identifiable, Sendable {
    public var householdId: String
    public var key: String
    public var name: String
    public var icon: String
    public var color: String
    public var position: Int

    public var id: String { key }
    public var isOther: Bool { key == Category.other }

    public static let other = "other"

    public init(householdId: String = "", key: String, name: String, icon: String = "tag",
                color: String = "#8A8F98", position: Int = 100) {
        self.householdId = householdId; self.key = key; self.name = name
        self.icon = icon; self.color = color; self.position = position
    }

    enum CodingKeys: String, CodingKey {
        case key, name, icon, color, position
        case householdId = "household_id"
    }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        householdId = try c.decodeIfPresent(String.self, forKey: .householdId) ?? ""
        key = try c.decode(String.self, forKey: .key)
        name = try c.decode(String.self, forKey: .name)
        icon = try c.decodeIfPresent(String.self, forKey: .icon) ?? "tag"
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? "#8A8F98"
        position = try c.decodeIfPresent(Int.self, forKey: .position) ?? 100
    }

    /// Componenti RGB 0...1 del colore esadecimale.
    public var rgb: (red: Double, green: Double, blue: Double) {
        let hex = color.hasPrefix("#") ? String(color.dropFirst()) : color
        let v = Int(hex, radix: 16) ?? 0x8A8F98
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }

    /// Le stesse categorie create da `seed_categories` su Supabase.
    public static let defaults: [Category] = [
        Category(key: "groceries", name: "Alimentari", icon: "cart", color: "#4E9E6E", position: 1),
        Category(key: "electricity", name: "Luce", icon: "bolt", color: "#E6B23C", position: 2),
        Category(key: "gas", name: "Gas", icon: "fire", color: "#E07B39", position: 3),
        Category(key: "water", name: "Acqua", icon: "water", color: "#3D8FD1", position: 4),
        Category(key: "internet", name: "Internet e telefono", icon: "wifi", color: "#7A6FD6", position: 5),
        Category(key: "subscriptions", name: "Abbonamenti", icon: "tv", color: "#C75B9B", position: 6),
        Category(key: "rent", name: "Affitto", icon: "house", color: "#8C6B4F", position: 7),
        Category(key: "condo", name: "Condominio", icon: "building", color: "#5E8C8A", position: 8),
        Category(key: "household", name: "Prodotti per la casa", icon: "cleaning", color: "#9BB84A", position: 9),
        Category(key: "maintenance", name: "Manutenzione", icon: "build", color: "#B5523B", position: 10),
        Category(key: other, name: "Altro", icon: "more", color: "#8A8F98", position: 999),
    ]

    /// Colori proposti per le nuove categorie.
    public static let palette = [
        "#4E9E6E", "#2F7A50", "#9BB84A", "#E6B23C", "#E07B39", "#B5523B",
        "#C75B9B", "#7A6FD6", "#3D8FD1", "#5E8C8A", "#8C6B4F", "#8A8F98",
    ]

    public static func newKey() -> String {
        "c_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(12)
    }

    /// Usata quando un movimento punta a una categoria che non esiste più.
    public static func unknown(_ key: String) -> Category {
        defaults.first { $0.key == key } ?? defaults[defaults.count - 1]
    }
}

public extension Array where Element == Category {
    /// Cerca una categoria per chiave o per nome (senza distinzione di maiuscole).
    func resolve(_ text: String) -> Category? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        return first { $0.key.caseInsensitiveCompare(t) == .orderedSame }
            ?? first { $0.name.caseInsensitiveCompare(t) == .orderedSame }
    }
}
