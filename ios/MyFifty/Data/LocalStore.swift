import Foundation
import MyFiftyCore

/// Copia locale dei dati di una casa, per aprire e usare l'app senza rete.
struct Snapshot: Codable {
    var household: Household
    var members: [Member] = []
    var categories: [MyFiftyCore.Category] = MyFiftyCore.Category.defaults
    var expenses: [Expense] = []
}

struct LocalCache: Codable {
    var userId: String
    var myName = ""
    var households: [Household] = []
    var snapshots: [String: Snapshot] = [:]
    /// modifiche fatte offline, in ordine, da inviare al server
    var pending: [PendingOp] = []
}

/// Salva la cache in un file JSON nella cartella privata dell'app (scrittura atomica).
enum LocalStore {
    private static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("myfifty-cache.json")
    }

    /// `userId` nil (sessione non ancora disponibile): usa la cache presente.
    static func load(userId: String?) -> LocalCache {
        if let data = try? Data(contentsOf: url),
           let c = try? JSONDecoder().decode(LocalCache.self, from: data),
           userId == nil || c.userId == userId {
            return c
        }
        return LocalCache(userId: userId ?? "")
    }

    static func save(_ c: LocalCache) {
        guard let data = try? JSONEncoder().encode(c) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func clear() { try? FileManager.default.removeItem(at: url) }
}
