import Foundation
import UserNotifications

/// Lokale Erinnerungen an das Ende der Abstimmung und den Einkaufstermin.
/// Echte Push-Nachrichten gibt es nicht (Nextcloud-Push nur für offizielle Apps).
@MainActor
enum ReminderScheduler {
    enum Key {
        static let voting = "reminder.voting"
        static let votingLead = "reminder.voting.leadMinutes"
        static let shopping = "reminder.shopping"
        static let shoppingLead = "reminder.shopping.leadMinutes"
    }

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            Key.voting: true,
            Key.votingLead: 120,
            Key.shopping: true,
            Key.shoppingLead: 60,
        ])
    }

    static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .denied: return false
        default:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        }
    }

    /// Abstimmung für `week` endet am `deadline`.
    static func scheduleVoting(familyId: Int, familyName: String, week: ISOWeek, deadline: Date?) async {
        let id = "voting-\(familyId)-\(week)"
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: Key.voting), let deadline else {
            remove([id])
            return
        }
        let lead = TimeInterval(defaults.integer(forKey: Key.votingLead) * 60)
        await schedule(id: id, at: deadline.addingTimeInterval(-lead),
                       title: "Abstimmung endet bald",
                       body: "\(familyName): Bis \(DayFormat.deadline(deadline)) kannst du für KW \(week.week) Gerichte vorschlagen und abstimmen.")
    }

    /// Erinnert vor der Frist der Liste, sonst vor dem festen Einkaufstag.
    static func scheduleShopping(familyId: Int, familyName: String, deadline: Date?, shoppingDay: Date? = nil) async {
        let id = "shopping-\(familyId)"
        let defaults = UserDefaults.standard
        let lead = TimeInterval(defaults.integer(forKey: Key.shoppingLead) * 60)
        guard defaults.bool(forKey: Key.shopping) else {
            remove([id])
            return
        }
        if let deadline, deadline > Date() {
            await schedule(id: id, at: deadline.addingTimeInterval(-lead),
                           title: "Einkaufsliste schließt bald",
                           body: "\(familyName): Trag bis \(DayFormat.deadline(deadline)) ein, was noch fehlt.")
        } else if let shoppingDay {
            await schedule(id: id, at: shoppingDay.addingTimeInterval(-lead),
                           title: "Bald wird eingekauft",
                           body: "\(familyName): Einkauf \(DayFormat.deadline(shoppingDay)). Steht alles auf der Liste?")
        } else {
            remove([id])
        }
    }

    static func removeAll() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }

    private static func remove(_ ids: [String]) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }

    private static func schedule(id: String, at date: Date, title: String, body: String) async {
        remove([id])
        guard date > Date(), await requestPermission() else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
