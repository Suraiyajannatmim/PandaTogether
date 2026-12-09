import AppIntents
import Foundation

/// "Hey Siri, is Ashraful's Panda online in PandaTogether?"
struct PandaStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "Check the Pandas"
    static var description = IntentDescription("Tells you whether both Pandas are online and if anything is waiting.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = try await SnapshotLoader.fetch()
        s.save()
        let partner = s.partnerIsOnline(at: Date()) ? "\(s.partnerName)’s Panda is online" : "\(s.partnerName)’s Panda is offline"
        let mine = s.myIsOnline(at: Date()) ? "yours is online" : "yours is offline"
        let waiting = s.unread == 0 ? "Nothing new is waiting for you." : (s.unread == 1 ? "One message is waiting on your Panda." : "\(s.unread) messages are waiting on your Panda.")
        return .result(dialog: IntentDialog(stringLiteral: "\(partner), \(mine). \(waiting)"))
    }
}

/// "Hey Siri, how many days together in PandaTogether?"
struct DaysTogetherIntent: AppIntent {
    static var title: LocalizedStringResource = "Days together"
    static var description = IntentDescription("Says how many days you have been together and how long until your anniversary.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = (try? await SnapshotLoader.fetch()) ?? WidgetSnapshot.load()
        guard let s, let days = s.daysTogether else {
            return .result(dialog: "Add the day you got together in Our space first.")
        }
        var text = "Today is day \(days.formatted()) together."
        if let a = s.anniversary {
            text += a.days == 0 ? " Happy anniversary!" : " \(a.days) days until your \(DateMath.ordinal(a.years)) anniversary."
        }
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

struct PandaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SendExpressionIntent(),
                    phrases: ["Send \(\.$expression) with \(.applicationName)",
                              "Tell my Panda \(\.$expression) in \(.applicationName)",
                              "Send a Panda message with \(.applicationName)"],
                    shortTitle: "Send to Panda", systemImageName: "heart.fill")
        AppShortcut(intent: PandaStatusIntent(),
                    phrases: ["Check the Pandas in \(.applicationName)", "Is my partner’s Panda online in \(.applicationName)"],
                    shortTitle: "Panda status", systemImageName: "antenna.radiowaves.left.and.right")
        AppShortcut(intent: DaysTogetherIntent(),
                    phrases: ["How many days together in \(.applicationName)", "Our anniversary in \(.applicationName)"],
                    shortTitle: "Days together", systemImageName: "calendar.badge.clock")
    }
}
