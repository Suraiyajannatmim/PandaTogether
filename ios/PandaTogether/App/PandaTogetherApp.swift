import SwiftUI
import UserNotifications

@main
struct PandaTogetherApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = AppStore.shared
    @StateObject private var lock = AppLock()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(lock)
                .task { await store.bootstrap(); store.becameActive() }
                .onOpenURL { url in
                    // pandatogether://messages, ://space, ://expressions, ://settings (from widgets)
                    switch url.host {
                    case "messages": store.tab = .messages
                    case "space": store.tab = .space
                    case "expressions": store.tab = .expressions
                    case "settings": store.tab = .settings
                    default: store.tab = .home
                    }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                lock.willEnterForeground()
                store.becameActive()
                LocalNotifier.scheduleSigningReminder()
            case .background:
                lock.didEnterBackground()
                store.stopLive()
                LocalNotifier.scheduleBackgroundRefresh()
            default:
                break
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        LocalNotifier.registerBackgroundRefresh()
        return true
    }

    // Show banners even while the app is open, except for messages already visible in the chat.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let isMessage = (notification.request.content.userInfo["tab"] as? String) == "messages"
        completionHandler(isMessage ? [.list] : [.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let tab = response.notification.request.content.userInfo["tab"] as? String
        Task { @MainActor in
            switch tab {
            case "messages": AppStore.shared.tab = .messages
            case "space": AppStore.shared.tab = .space
            case "settings": AppStore.shared.tab = .settings
            default: break
            }
            completionHandler()
        }
    }
}
