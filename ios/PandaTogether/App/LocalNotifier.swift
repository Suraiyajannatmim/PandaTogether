import Foundation
import UserNotifications
import BackgroundTasks

/// Local notifications only (no Apple push service, no paid membership):
/// - date reminders scheduled on the phone (anniversary, birthdays) — reliable;
/// - new messages and "seen" receipts found while refreshing in the background — best effort,
///   because iOS decides when background refresh runs;
/// - a reminder before the free 7-day signature expires.
enum LocalNotifier {
    static let refreshTaskId = "app.pandatogether.refresh"
    private static let notifiedKey = "pt.notified.ids"
    private static let primedKey = "pt.notified.primed"

    static var enabledForMessages: Bool {
        get { UserDefaults.standard.object(forKey: "pt.notify.messages") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "pt.notify.messages") }
    }
    static var enabledForDates: Bool {
        get { UserDefaults.standard.object(forKey: "pt.notify.dates") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "pt.notify.dates") }
    }

    /// Asks once; does nothing if the user already answered.
    static func requestAuthorizationIfNeeded() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }
    }

    // MARK: Messages & receipts

    /// Posts a notification for each new incoming message and each newly seen message
    /// that has not been announced before. The first run only records what exists.
    static func processMessages(_ messages: [Message], myDevice: String, partnerName: String) {
        let defaults = UserDefaults.standard
        var seen = Set(defaults.stringArray(forKey: notifiedKey) ?? [])
        let primed = defaults.bool(forKey: primedKey)
        let incoming = messages.filter { $0.recipientDevice == myDevice }
        let seenByPartner = messages.filter { $0.senderDevice == myDevice && $0.readAt != nil }
        var posts: [(String, String, String)] = []
        for m in incoming where !seen.contains("in:" + m.id) {
            seen.insert("in:" + m.id)
            if primed && m.readAt == nil { posts.append(("in:" + m.id, "\(partnerName) \(Expressions.emoji(m.payload))", Expressions.label(m.payload))) }
        }
        for m in seenByPartner where !seen.contains("seen:" + m.id) {
            seen.insert("seen:" + m.id)
            if primed { posts.append(("seen:" + m.id, "\(partnerName) saw your message", "✓✓ \(Expressions.label(m.payload))")) }
        }
        defaults.set(Array(seen.suffix(600)), forKey: notifiedKey)
        defaults.set(true, forKey: primedKey)
        let unread = incoming.filter { $0.isQueued && $0.readAt == nil }.count
        UNUserNotificationCenter.current().setBadgeCount(unread) { _ in }
        guard enabledForMessages else { return }
        for (id, title, body) in posts.prefix(5) {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.threadIdentifier = "messages"
            content.userInfo = ["tab": "messages"]
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
        }
    }

    // MARK: Date reminders (scheduled locally, fire even when the app is closed)

    /// Rebuilds the date reminders only when something they depend on changed (not on every reload).
    static func scheduleDateReminders(couple: Couple?, pinkName: String, blueName: String, force: Bool = false) {
        let today = DateMath.today(in: couple?.tz ?? "Asia/Dhaka")
        let signature = [couple?.relationshipStart, couple?.anniversary, couple?.pinkBirthday, couple?.blueBirthday, couple?.tz,
                         pinkName, blueName, today, enabledForDates ? "on" : "off"].map { $0 ?? "-" }.joined(separator: "|")
        let key = "pt.dateReminders.signature"
        if !force && UserDefaults.standard.string(forKey: key) == signature { return }
        UserDefaults.standard.set(signature, forKey: key)
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let old = pending.map(\.identifier).filter { $0.hasPrefix("date:") }
            center.removePendingNotificationRequests(withIdentifiers: old)
            guard enabledForDates, let couple else { return }
            let today = DateMath.today(in: couple.tz)
            var items: [(id: String, date: String, title: String, body: String)] = []
            if let base = couple.anniversaryBase, let next = DateMath.nextYearly(base, today: today), next.years > 0 {
                let ord = DateMath.ordinal(next.years)
                items.append(("date:anniv:\(next.date):7", shift(next.date, -7), "One week until your anniversary 💗", "Your \(ord) anniversary is on \(DateMath.pretty(next.date))."))
                items.append(("date:anniv:\(next.date):1", shift(next.date, -1), "Your anniversary is tomorrow 💗", "\(next.years) years together tomorrow."))
                items.append(("date:anniv:\(next.date):0", next.date, "Happy \(ord) anniversary 💞", "\(next.years) years together today."))
            }
            for (date, name) in [(couple.pinkBirthday, pinkName), (couple.blueBirthday, blueName)] {
                guard let date, let next = DateMath.nextYearly(date, today: today) else { continue }
                items.append(("date:bday:\(name):\(next.date):1", shift(next.date, -1), "Tomorrow is \(name)’s birthday 🎂", "A little surprise on their Panda at midnight?"))
                items.append(("date:bday:\(name):\(next.date):0", next.date, "It’s \(name)’s birthday 🎉", "Send something sweet to their Panda."))
            }
            for item in items where item.date >= today {
                guard let parts = DateMath.parse(item.date) else { continue }
                var when = DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: 9, minute: 0)
                when.timeZone = TimeZone(identifier: couple.tz)
                let content = UNMutableNotificationContent()
                content.title = item.title
                content.body = item.body
                content.sound = .default
                content.userInfo = ["tab": "space"]
                center.add(UNNotificationRequest(identifier: item.id, content: content,
                                                 trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
            }
        }
    }

    private static func shift(_ date: String, _ days: Int) -> String {
        guard let d = DateMath.date(date) else { return date }
        return DateMath.string(d.addingTimeInterval(Double(days) * 86_400))
    }

    // MARK: Free-signing expiry reminder

    static func scheduleSigningReminder() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["signing:expiry"])
        guard let expiry = SigningInfo.expirationDate else { return }
        let fireAt = expiry.addingTimeInterval(-24 * 3600)
        guard fireAt > Date() else { return }
        let content = UNMutableNotificationContent()
        content.title = "PandaTogether needs a quick refresh"
        content.body = "The free app signature ends tomorrow. Connect your iPhone to the Mac and press Run in Xcode (about one minute)."
        content.sound = .default
        content.userInfo = ["tab": "settings"]
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireAt)
        center.add(UNNotificationRequest(identifier: "signing:expiry", content: content,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
    }

    // MARK: Background App Refresh

    static func registerBackgroundRefresh() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: refreshTaskId, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { return }
            scheduleBackgroundRefresh()
            let work = Task { @MainActor in
                await AppStore.shared.backgroundRefresh()
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    static func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskId)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}

/// Reads the provisioning profile embedded by Xcode to know when the free signature expires.
enum SigningInfo {
    static let expirationDate: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let text = String(data: data, encoding: .isoLatin1),
              let start = text.range(of: "<?xml"), let end = text.range(of: "</plist>") else { return nil }
        let plistText = String(text[start.lowerBound..<end.upperBound])
        guard let plistData = plistText.data(using: .isoLatin1),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any] else { return nil }
        return plist["ExpirationDate"] as? Date
    }()

    static var daysLeft: Int? {
        guard let d = expirationDate else { return nil }
        return max(0, Int(ceil(d.timeIntervalSinceNow / 86_400)))
    }
}
