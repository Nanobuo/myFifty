import Foundation

/// Import/export JSON (backup completo) e CSV con `;` — formati identici all'app Android.
public enum ImportExport {
    public static let format = "myfifty"

    public struct ExportMember: Codable, Sendable { public var id: String; public var name: String }
    public struct ExportHousehold: Codable, Sendable { public var id: String; public var name: String; public var currency: String }
    public struct ExportCategory: Codable, Sendable {
        public var key: String; public var name: String; public var icon: String; public var color: String
        public init(key: String, name: String, icon: String = "tag", color: String = "#8A8F98") {
            self.key = key; self.name = name; self.icon = icon; self.color = color
        }
        public init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            key = try c.decode(String.self, forKey: .key)
            name = try c.decode(String.self, forKey: .name)
            icon = try c.decodeIfPresent(String.self, forKey: .icon) ?? "tag"
            color = try c.decodeIfPresent(String.self, forKey: .color) ?? "#8A8F98"
        }
    }
    public struct ExportExpense: Codable, Sendable {
        public var id: String
        public var kind: String
        public var description: String
        public var category: String
        public var amountCents: Int64
        public var date: String
        public var paidBy: String
        public var splitAmong: [String]
        public var recurring: Bool
        public var notes: String

        public init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "expense"
            description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
            category = try c.decodeIfPresent(String.self, forKey: .category) ?? Category.other
            amountCents = try c.decode(Int64.self, forKey: .amountCents)
            date = try c.decode(String.self, forKey: .date)
            paidBy = try c.decode(String.self, forKey: .paidBy)
            splitAmong = try c.decode([String].self, forKey: .splitAmong)
            recurring = try c.decodeIfPresent(Bool.self, forKey: .recurring) ?? false
            notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        }
        init(_ e: Expense) {
            id = e.id; kind = e.kind.rawValue; description = e.description; category = e.category
            amountCents = e.amountCents; date = e.date.description; paidBy = e.paidBy
            splitAmong = e.splitAmong; recurring = e.recurring; notes = e.notes ?? ""
        }
    }
    public struct ExportFile: Codable, Sendable {
        public var format: String
        public var version: Int
        public var exportedAt: String
        public var household: ExportHousehold
        public var members: [ExportMember]
        public var categories: [ExportCategory]
        public var expenses: [ExportExpense]

        public init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            format = try c.decode(String.self, forKey: .format)
            version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
            exportedAt = try c.decodeIfPresent(String.self, forKey: .exportedAt) ?? ""
            household = try c.decode(ExportHousehold.self, forKey: .household)
            members = try c.decodeIfPresent([ExportMember].self, forKey: .members) ?? []
            categories = try c.decodeIfPresent([ExportCategory].self, forKey: .categories) ?? []
            expenses = try c.decodeIfPresent([ExportExpense].self, forKey: .expenses) ?? []
        }
        init(household: Household, members: [Member], categories: [Category], expenses: [Expense]) {
            format = ImportExport.format; version = 1
            exportedAt = ISO8601DateFormatter().string(from: Date())
            self.household = ExportHousehold(id: household.id, name: household.name, currency: household.currency)
            self.members = members.map { ExportMember(id: $0.id, name: $0.name) }
            self.categories = categories.map { ExportCategory(key: $0.key, name: $0.name, icon: $0.icon, color: $0.color) }
            self.expenses = expenses.map(ExportExpense.init)
        }
    }

    public struct ImportResult: Sendable {
        /// categorie da creare prima di scrivere i movimenti
        public var newCategories: [Category]
        public var toWrite: [ExpenseWrite]
        public var newCount: Int
        public var updatedCount: Int
        public var skipped: [String]
    }

    public enum ImportError: LocalizedError {
        case unknownFormat, emptyFile, badHeader
        public var errorDescription: String? {
            switch self {
            case .unknownFormat: "File non riconosciuto"
            case .emptyFile: "File vuoto"
            case .badHeader: "Intestazione CSV non valida: servono almeno le colonne data;importo;pagato_da"
            }
        }
    }

    // MARK: export

    public static func exportJSON(household: Household, members: [Member], categories: [Category], expenses: [Expense]) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try enc.encode(ExportFile(household: household, members: members, categories: categories, expenses: expenses))
    }

    public static let csvHeader = ["id", "data", "tipo", "descrizione", "categoria", "importo", "pagato_da", "diviso_tra", "ricorrente", "note"]

    public static func exportCSV(members: [Member], categories: [Category], expenses: [Expense]) -> String {
        let names = Dictionary(members.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let catNames = Dictionary(categories.map { ($0.key, $0.name) }, uniquingKeysWith: { a, _ in a })
        var out = "\u{FEFF}" + csvHeader.joined(separator: ";") + "\r\n"
        for e in expenses.sorted(by: { $0.date < $1.date }) {
            let row = [
                e.id, e.date.description, e.kind.label, e.description,
                catNames[e.category] ?? Category.unknown(e.category).name,
                Money.plain(e.amountCents), names[e.paidBy] ?? e.paidBy,
                e.splitAmong.map { names[$0] ?? $0 }.joined(separator: "|"),
                e.recurring ? "si" : "no", e.notes ?? "",
            ]
            out += row.map(csvEscape).joined(separator: ";") + "\r\n"
        }
        return out
    }

    static func csvEscape(_ s: String) -> String {
        s.contains(where: { ";\"\n\r,".contains($0) }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }

    // MARK: import

    public static func parse(_ text: String, household: Household, members: [Member],
                             categories: [Category], existing: [Expense]) throws -> ImportResult {
        let t = text.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF} \n\r\t"))
        let cats = CategoryResolver(householdId: household.id, existing: categories)
        return t.hasPrefix("{")
            ? try parseJSON(t, household, members, cats, existing)
            : try parseCSV(t, household, members, cats, existing)
    }

    /// Trova le categorie per chiave/nome e crea quelle che mancano (una sola volta).
    final class CategoryResolver {
        let householdId: String
        var all: [Category]
        var created: [Category] = []
        init(householdId: String, existing: [Category]) { self.householdId = householdId; all = existing }

        func key(for name: String, icon: String = "tag", color: String? = nil, preferredKey: String? = nil) -> String {
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { return Category.other }
            if let k = preferredKey, let c = all.first(where: { $0.key == k && $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                return c.key
            }
            if let c = all.resolve(trimmed) { return c.key }
            let c = Category(householdId: householdId, key: Category.newKey(), name: String(trimmed.prefix(40)), icon: icon,
                             color: color ?? Category.palette[all.count % Category.palette.count], position: 100 + all.count)
            all.append(c); created.append(c)
            return c.key
        }
    }

    private static func memberResolver(_ members: [Member]) -> (String) -> String? {
        let ids = Set(members.map(\.id))
        let byName = Dictionary(members.map { ($0.name.trimmingCharacters(in: .whitespaces).lowercased(), $0.id) },
                                uniquingKeysWith: { a, _ in a })
        return { key in
            let k = key.trimmingCharacters(in: .whitespaces)
            return ids.contains(k) ? k : byName[k.lowercased()]
        }
    }

    private static func parseJSON(_ text: String, _ h: Household, _ members: [Member], _ cats: CategoryResolver,
                                  _ existing: [Expense]) throws -> ImportResult {
        let file: ExportFile
        do { file = try JSONDecoder().decode(ExportFile.self, from: Data(text.utf8)) } catch { throw ImportError.unknownFormat }
        guard file.format == format else { throw ImportError.unknownFormat }
        let resolve = memberResolver(members)
        let exportedNames = Dictionary(file.members.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        func map(_ id: String) -> String? { resolve(id) ?? exportedNames[id].flatMap(resolve) }
        let exportedCats = Dictionary(file.categories.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        func categoryKey(_ key: String) -> String {
            if let ec = exportedCats[key] { return cats.key(for: ec.name, icon: ec.icon, color: ec.color, preferredKey: ec.key) }
            if let d = Category.defaults.first(where: { $0.key == key }) {
                return cats.key(for: d.name, icon: d.icon, color: d.color, preferredKey: d.key)
            }
            return Category.other
        }

        let sameHousehold = file.household.id == h.id
        let existingIds = Set(existing.map(\.id))
        var skipped: [String] = []
        var out: [ExpenseWrite] = []
        var updated = 0
        for (i, e) in file.expenses.enumerated() {
            let label = e.description.isEmpty ? "movimento \(i + 1)" : e.description
            let split = e.splitAmong.map(map)
            guard let payer = map(e.paidBy), !split.isEmpty, !split.contains(where: { $0 == nil }) else {
                skipped.append("\(label): membro non trovato in questa casa"); continue
            }
            guard e.amountCents > 0, let day = Day(e.date) else { skipped.append("\(label): dati non validi"); continue }
            let id = sameHousehold ? e.id : UUID().uuidString.lowercased()
            if existingIds.contains(id) { updated += 1 }
            out.append(ExpenseWrite(id: id, householdId: h.id, kind: ExpenseKind.from(e.kind),
                                    description: String(e.description.prefix(120)), category: categoryKey(e.category),
                                    amountCents: e.amountCents, date: day, paidBy: payer,
                                    splitAmong: orderedUnique(split.compactMap { $0 }),
                                    recurring: e.recurring, notes: String(e.notes.prefix(500))))
        }
        return ImportResult(newCategories: cats.created, toWrite: out, newCount: out.count - updated,
                            updatedCount: updated, skipped: skipped)
    }

    private static func parseCSV(_ text: String, _ h: Household, _ members: [Member], _ cats: CategoryResolver,
                                 _ existing: [Expense]) throws -> ImportResult {
        let rows = parseCSVRows(text)
        guard let headerRow = rows.first else { throw ImportError.emptyFile }
        let header = headerRow.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        func col(_ n: String) -> Int { header.firstIndex(of: n) ?? -1 }
        let iDate = col("data"), iAmount = col("importo"), iPaid = col("pagato_da")
        guard iDate >= 0, iAmount >= 0, iPaid >= 0 else { throw ImportError.badHeader }
        let iId = col("id"), iKind = col("tipo"), iDesc = col("descrizione"), iCat = col("categoria")
        let iSplit = col("diviso_tra"), iRec = col("ricorrente"), iNotes = col("note")
        let resolve = memberResolver(members)
        let byId = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var skipped: [String] = []
        var out: [ExpenseWrite] = []
        var updated = 0

        rowLoop: for (idx, r) in rows.dropFirst().enumerated() {
            if r.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }
            let line = idx + 2
            func get(_ i: Int) -> String { i >= 0 && i < r.count ? r[i].trimmingCharacters(in: .whitespaces) : "" }
            guard let day = parseDate(get(iDate)) else { skipped.append("riga \(line): data non valida"); continue }
            guard let amount = Money.parse(get(iAmount)), amount != 0 else { skipped.append("riga \(line): importo non valido"); continue }
            guard let payer = resolve(get(iPaid)) else { skipped.append("riga \(line): '\(get(iPaid))' non è un membro"); continue }
            var split: [String] = []
            let splitRaw = get(iSplit)
            if splitRaw.isEmpty {
                split = members.map(\.id)
            } else {
                for part in splitRaw.split(whereSeparator: { $0 == "|" || $0 == "," }) where !part.trimmingCharacters(in: .whitespaces).isEmpty {
                    guard let id = resolve(String(part)) else {
                        skipped.append("riga \(line): '\(part.trimmingCharacters(in: .whitespaces))' non è un membro"); continue rowLoop
                    }
                    split.append(id)
                }
            }
            let kindText = get(iKind).lowercased()
            var kind = ExpenseKind.allCases.first { $0.rawValue == kindText || $0.label.lowercased() == kindText }
                ?? (kindText.hasPrefix("rimbors") ? .refund : kindText.hasPrefix("saldo") ? .settlement : .expense)
            var cents = amount
            if cents < 0 { cents = -cents; if kind == .expense { kind = .refund } }
            split = orderedUnique(split)
            if kind == .settlement && split.count != 1 {
                skipped.append("riga \(line): un saldo deve avere un solo destinatario"); continue
            }
            let rawId = get(iId)
            let existingId = !rawId.isEmpty && byId[rawId]?.householdId == h.id ? rawId : nil
            if existingId != nil { updated += 1 }
            let rec = ["si", "sì", "yes", "true", "1", "x"].contains(get(iRec).lowercased())
            out.append(ExpenseWrite(id: existingId ?? UUID().uuidString.lowercased(), householdId: h.id, kind: kind,
                                    description: String(get(iDesc).prefix(120)), category: cats.key(for: get(iCat)),
                                    amountCents: cents, date: day, paidBy: payer, splitAmong: split,
                                    recurring: rec, notes: String(get(iNotes).prefix(500))))
        }
        return ImportResult(newCategories: cats.created, toWrite: out, newCount: out.count - updated,
                            updatedCount: updated, skipped: skipped)
    }

    static func parseDate(_ s: String) -> Day? {
        let t = String(s.prefix(10)).trimmingCharacters(in: .whitespaces)
        if let d = Day(t) { return d }
        // d/M/yyyy, d-M-yyyy, d.M.yyyy
        let p = t.split(whereSeparator: { "/-.".contains($0) }).compactMap { Int($0) }
        guard p.count == 3, p[2] > 999 else { return nil }
        return Day(String(format: "%04d-%02d-%02d", p[2], p[1], p[0]))
    }

    private static func orderedUnique(_ l: [String]) -> [String] {
        var seen = Set<String>()
        return l.filter { seen.insert($0).inserted }
    }

    /// Parser CSV minimale con virgolette; separatore `;` o `,` (autodetect).
    public static func parseCSVRows(_ text: String) -> [[String]] {
        let first = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        let sep: Character = first.filter { $0 == ";" }.count >= first.filter { $0 == "," }.count ? ";" : ","
        var rows: [[String]] = []
        var row: [String] = []
        var cell = ""
        var quoted = false
        var chars = Array(text.unicodeScalars.map(Character.init))
        if chars.first == "\u{FEFF}" { chars.removeFirst() }
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" { cell.append("\""); i += 1 } else { quoted = false }
                } else { cell.append(c) }
            } else {
                switch c {
                case "\"": quoted = true
                case sep: row.append(cell); cell = ""
                case "\r": break
                case "\n": row.append(cell); cell = ""; rows.append(row); row = []
                default: cell.append(c)
                }
            }
            i += 1
        }
        if !cell.isEmpty || !row.isEmpty { row.append(cell); rows.append(row) }
        return rows
    }
}

/// Release di GitHub con l'app allegata.
public struct AppRelease: Sendable, Equatable {
    public let version: String
    public let notes: String
    public let pageURL: String
    public let assetURL: String?

    /// Ultima release stabile; per iOS l'allegato `.ipa` è facoltativo (si apre la pagina).
    public static func parse(_ data: Data, assetSuffix: String = ".ipa") -> AppRelease? {
        struct Asset: Decodable { let name: String; let browser_download_url: String }
        struct GH: Decodable {
            let tag_name: String; let body: String?; let draft: Bool?; let prerelease: Bool?
            let html_url: String?; let assets: [Asset]?
        }
        guard let r = try? JSONDecoder().decode(GH.self, from: data), r.draft != true, r.prerelease != true else { return nil }
        let v = r.tag_name.hasPrefix("v") ? String(r.tag_name.dropFirst()) : r.tag_name
        let asset = r.assets?.first { $0.name.lowercased().hasSuffix(assetSuffix) && !$0.name.lowercased().contains("debug") }
        return AppRelease(version: v, notes: (r.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                          pageURL: r.html_url ?? "", assetURL: asset?.browser_download_url)
    }
}
