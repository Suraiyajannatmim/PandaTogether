import Foundation

/// Small summary shared with the widget through the App Group.
struct WidgetSnapshot: Codable, Equatable {
    var myName: String
    var partnerName: String
    var myColor: String
    var partnerColor: String
    var myOnline: Bool
    var partnerOnline: Bool
    var partnerLastSeen: String?
    var myLastSeen: String? = nil
    var unread: Int
    var oldestUnread: String?          // payload the Panda is showing
    var partnerScreen: String          // what the partner's Panda shows ("idle" or a code)
    var relationshipStart: String?
    var anniversaryBase: String?
    var timezone: String
    var updatedAt: Date

    private static let key = "pt.widgetSnapshot.v1"

    static func load() -> WidgetSnapshot? {
        guard let data = AppConfig.sharedDefaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { AppConfig.sharedDefaults.set(data, forKey: Self.key) }
    }

    static func clear() { AppConfig.sharedDefaults.removeObject(forKey: key) }

    /// Online is worked out at display time from the last heartbeat, so a widget never keeps
    /// saying "online" for a Panda that has since gone quiet. Older snapshots fall back to the flag.
    func partnerIsOnline(at date: Date) -> Bool {
        partnerLastSeen == nil ? partnerOnline : PandaDevice.isFresh(partnerLastSeen, now: date)
    }
    func myIsOnline(at date: Date) -> Bool {
        myLastSeen == nil ? myOnline : PandaDevice.isFresh(myLastSeen, now: date)
    }

    /// When a currently-online Panda would turn offline if no new heartbeat arrives.
    var nextOfflineFlip: Date? {
        [partnerLastSeen, myLastSeen].compactMap { PDate.parse($0)?.addingTimeInterval(PandaDevice.onlineWindow + 1) }
            .filter { $0 > Date() }.min()
    }

    static let placeholder = WidgetSnapshot(myName: "Mim", partnerName: "Ashraful", myColor: "pink", partnerColor: "blue",
                                            myOnline: true, partnerOnline: true, partnerLastSeen: nil, myLastSeen: nil, unread: 1,
                                            oldestUnread: "LOVE", partnerScreen: "idle", relationshipStart: "2018-04-19",
                                            anniversaryBase: "2018-04-19", timezone: "Asia/Dhaka", updatedAt: Date())

    // Derived values used by widgets and Siri.
    var today: String { DateMath.today(in: timezone) }
    var daysTogether: Int? { relationshipStart.map { DateMath.dayNumber(start: $0, today: today) } }
    var anniversary: DateMath.Occurrence? { anniversaryBase.flatMap { DateMath.nextYearly($0, today: today) } }
}

/// Builds a fresh snapshot straight from Supabase (used by the widget and Siri
/// when the app is not running). Uses the shared Keychain session.
enum SnapshotLoader {
    private struct UnreadRow: Decodable { let payload: String; let createdAt: String }

    static func fetch() async throws -> WidgetSnapshot {
        guard let session = await AuthManager.shared.current() else { throw PandaError.signedOut }
        let profiles: [Profile] = try await Supabase.select("profiles", [("select", "id,display_name,device_id")])
        guard let me = profiles.first(where: { $0.id == session.userId }), let mine = me.deviceId else { throw PandaError.signedOut }
        let theirs = PandaDevice.partner(of: mine)
        let statuses: [DeviceStatus] = try await Supabase.select("device_status", [("select", "device_id,last_seen")])
        let incoming: [UnreadRow] = try await Supabase.select("messages", [
            ("select", "payload,created_at"), ("recipient_device", "eq.\(mine)"), ("delivery_mode", "eq.queued"),
            ("read_at", "is.null"), ("order", "created_at.asc"), ("limit", "20"),
        ])
        let outgoing: [UnreadRow] = try await Supabase.select("messages", [
            ("select", "payload,created_at"), ("sender_device", "eq.\(mine)"), ("delivery_mode", "eq.queued"),
            ("read_at", "is.null"), ("order", "created_at.asc"), ("limit", "1"),
        ])
        let couples: [Couple] = (try? await Supabase.select("couple_profile", [("select", "*"), ("id", "eq.1")])) ?? []
        let couple = couples.first
        let partner = profiles.first(where: { $0.deviceId == theirs })
        let mySeen = statuses.first(where: { $0.deviceId == mine })?.lastSeen
        let theirSeen = statuses.first(where: { $0.deviceId == theirs })?.lastSeen
        return WidgetSnapshot(
            myName: me.displayName ?? PandaDevice.find(mine).owner,
            partnerName: partner?.displayName ?? PandaDevice.find(theirs).owner,
            myColor: PandaDevice.find(mine).color, partnerColor: PandaDevice.find(theirs).color,
            myOnline: PandaDevice.isFresh(mySeen), partnerOnline: PandaDevice.isFresh(theirSeen), partnerLastSeen: theirSeen, myLastSeen: mySeen,
            unread: incoming.count, oldestUnread: incoming.first?.payload,
            partnerScreen: outgoing.first.map { Expressions.isText($0.payload) ? "TEXT" : $0.payload } ?? "idle",
            relationshipStart: couple?.relationshipStart, anniversaryBase: couple?.anniversaryBase,
            timezone: couple?.tz ?? "Asia/Dhaka", updatedAt: Date())
    }
}
