import Foundation
import Network

/// The last state the app loaded from Supabase, kept on disk so a signed-in user lands on the
/// dashboard immediately at launch (even offline) while fresh data loads in the background.
/// Holds only what the app already shows: no tokens or passwords (those stay in the Keychain).
struct AppCache: Codable {
    static let version = 1

    var version = AppCache.version
    var uid: String
    var profiles: [Profile]
    var messages: [Message]
    var favorites: [String]
    var status: [DeviceStatus]
    var devices: [DeviceRow]
    var settings: [String: PandaSettings]
    var couple: Couple?
    var savedAt: Date

    private static var url: URL? {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConfig.appGroup)
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        guard let base else { return nil }
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("pt-state-cache.json")
    }

    /// Returns the cache only if it belongs to this user and was written by this format version.
    static func load(for uid: String) -> AppCache? {
        guard let url, let data = try? Data(contentsOf: url),
              let cache = try? JSONDecoder().decode(AppCache.self, from: data),
              cache.version == version, cache.uid == uid else { return nil }
        return cache
    }

    func save() {
        guard let url = Self.url, let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func clear() {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

/// Removes settings left behind by earlier builds (the Face ID / passcode app lock was removed).
enum LegacyCleanup {
    static func run() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: "pt.cleanup.v81") else { return }
        d.removeObject(forKey: "pt.lock.enabled")
        d.set(true, forKey: "pt.cleanup.v81")
    }
}

/// Reports when the iPhone regains a network connection, so the app can reconnect real-time
/// updates, reload and retry unsent messages without waiting for a timer.
final class NetworkWatcher {
    var onRestore: (() -> Void)?
    private(set) var isOnline = true
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "pt.network")

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            DispatchQueue.main.async {
                guard let self else { return }
                let restored = online && !self.isOnline
                self.isOnline = online
                if restored { self.onRestore?() }
            }
        }
        monitor.start(queue: queue)
    }
}
