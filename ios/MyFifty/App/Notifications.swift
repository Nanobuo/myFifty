import Foundation
import UserNotifications
import BackgroundTasks
import MyFiftyCore

/// Notifiche locali: attività dei coinquilini (controllo in background) e promemoria.
/// Le push "istantanee" richiederebbero APNs e un account Apple Developer: questo approccio no.
enum Notifications {
    static let refreshTaskId = "com.nanobuo.myfifty.refresh"

    static var activityEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "notify_activity") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "notify_activity") }
    }
    static var remindersEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "notify_reminders") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "notify_reminders") }
    }
    /// Ultima attività già vista (ISO-8601): si notificano solo le successive.
    static var lastActivitySeen: String? {
        get { UserDefaults.standard.string(forKey: "last_activity_seen") }
        set { UserDefaults.standard.set(newValue, forKey: "last_activity_seen") }
    }

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func isAuthorized() async -> Bool {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        return s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
    }

    static func markSeenNow() { lastActivitySeen = ISO8601DateFormatter().string(from: Date()) }

    // MARK: promemoria (pianificati ogni volta che i dati vengono aggiornati)

    static func scheduleReminders(for d: HouseholdData, today: Day) {
        let center = UNUserNotificationCenter.current()
        let ids = ["settle-\(d.household.id)", "recurring-\(d.household.id)"]
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard remindersEnabled else { return }
        let month = today.yearMonth

        // saldo: 2 giorni prima della fine del mese alle 19, se i conti non sono in pari
        let transfers = MonthlySettlement.transfers(d.expenses, month: month, members: d.memberIds)
        if !transfers.isEmpty {
            let total = transfers.reduce(Int64(0)) { $0 + $1.amountCents }
            schedule(id: ids[0], title: "Saldo di \(month.monthName)",
                     body: "\(d.household.name): il mese sta finendo, ci sono \(transfers.count) pagamenti da fare (\(Money.format(total, currency: d.currency))). Apri myFifty per pareggiare i conti.",
                     at: DateComponents(year: month.year, month: month.month, day: month.lengthOfMonth - 2, hour: 19))
        }
        // ricorrenti: il primo del mese successivo alle 10
        let recurring = d.expenses.filter { $0.recurring && $0.yearMonth == month }
        if !recurring.isEmpty {
            let next = month.plus(1)
            schedule(id: ids[1], title: "Spese ricorrenti",
                     body: "\(d.household.name): \(recurring.count) spese ricorrenti da aggiungere a \(next.monthName).",
                     at: DateComponents(year: next.year, month: next.month, day: 1, hour: 10))
        }
    }

    private static func schedule(id: String, title: String, body: String, at comps: DateComponents) {
        guard let date = Calendar.current.date(from: comps), date > Date() else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    // MARK: attività (in background, quando iOS lo concede)

    static func scheduleBackgroundRefresh() {
        guard activityEnabled else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: refreshTaskId)
            return
        }
        let req = BGAppRefreshTaskRequest(identifier: refreshTaskId)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }

    /// Eseguito da iOS in background: controlla le novità e mostra una notifica riassuntiva.
    static func backgroundRefresh() async {
        scheduleBackgroundRefresh()   // la prossima
        guard activityEnabled, await isAuthorized(), let cfg = SupabaseConfig.fromBundle() else { return }
        let service = SupabaseService(cfg)
        guard await service.ensureSession(), let me = service.currentUserId else { return }
        guard let since = lastActivitySeen else { markSeenNow(); return }
        guard let list = try? await service.activity(since: since, excluding: me), let last = list.last else { return }
        let households = (try? await service.households()) ?? []
        let multi = households.count > 1
        let lines = list.map { a -> String in
            let h = households.first { $0.id == a.householdId }
            let msg = a.message(currency: h?.currency ?? "EUR")
            return multi && h != nil ? "\(h!.name): \(msg)" : msg
        }
        let content = UNMutableNotificationContent()
        content.title = lines.count == 1 ? "Novità in casa" : "\(lines.count) novità in casa"
        content.body = lines.suffix(4).joined(separator: "\n") + (lines.count > 4 ? "\n… e altre \(lines.count - 4)" : "")
        content.sound = .default
        content.threadIdentifier = "activity"
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "activity", content: content, trigger: nil))
        lastActivitySeen = last.createdAt
    }
}
