import Foundation
import SwiftUI
import UIKit
import UserNotifications
import WidgetKit

enum AppTab: Hashable { case home, messages, expressions, space, settings }

struct Toast: Identifiable, Equatable {
    let id = UUID()
    let text: String
    var warning = false
}

/// Single source of state for the app. The Supabase database stays the source of
/// truth; this store mirrors it and talks to the existing V8 APIs.
@MainActor
final class AppStore: ObservableObject {
    static let shared = AppStore()

    /// `failed`: signed in, but nothing could be loaded yet (no cache and no connection).
    enum Phase { case loading, notConfigured, signedOut, unlinked, failed, ready }

    @Published var phase: Phase = .loading
    @Published var uid: String?
    @Published var email: String?
    @Published var profiles: [Profile] = []
    @Published var messages: [Message] = []          // newest first, like the server returns them
    @Published var favorites: Set<String> = []
    @Published var status: [String: DeviceStatus] = [:]
    @Published var devices: [String: DeviceRow] = [:]
    @Published var settings: [String: PandaSettings] = [:]
    @Published var couple: Couple?
    @Published var outbox: [OutboxItem] = []
    @Published var toast: Toast?
    @Published var now = Date()
    @Published var tab: AppTab = .home
    @Published var live = false
    @Published var schemaV6 = true
    @Published var lastSynced: Date?
    @Published var offline = false

    private let realtime = RealtimeClient()
    private let network = NetworkWatcher()
    private var ticker: Timer?
    private var pollTimer: Timer?
    private var refreshTask: Task<Void, Never>?
    private var localChangeTask: Task<Void, Never>?
    private var refreshing = false
    private var refreshAgain = false
    private var lastRefreshAt = Date.distantPast
    private var lastSnapshot: WidgetSnapshot?
    private let outboxKey = "pt.outbox.v1"

    private init() {
        realtime.onChange = { [weak self] change in self?.apply(change) }
        realtime.onStatus = { [weak self] joined in
            guard let self else { return }
            if self.live != joined { self.live = joined }
            // Changes made while the socket was down are not replayed: catch up once after every join.
            if joined { self.scheduleRefresh() }
        }
        network.onRestore = { [weak self] in self?.networkRestored() }
    }

    // MARK: Derived values

    var me: Profile? { profiles.first { $0.id == uid } }
    var myDevice: String { me?.deviceId ?? PandaDevice.pink.id }
    var partnerDevice: String { PandaDevice.partner(of: myDevice) }
    var color: String { PandaDevice.find(myDevice).color }
    var partnerColor: String { PandaDevice.find(partnerDevice).color }
    var accent: Color { Theme.accent(color) }
    var tz: String { couple?.tz ?? "Asia/Dhaka" }

    var colorScheme: ColorScheme? {
        switch me?.theme { case "light": return .light; case "dark": return .dark; default: return nil }
    }

    func online(_ id: String) -> Bool { PandaDevice.isFresh(status[id]?.lastSeen, now: now) }
    func ownerName(_ id: String) -> String {
        let n = profiles.first { $0.deviceId == id }?.displayName ?? ""
        return n.isEmpty ? PandaDevice.find(id).owner : n
    }
    func deviceName(_ id: String) -> String {
        let n = settings[id]?.name ?? ""
        return n.isEmpty ? PandaDevice.find(id).defaultName : n
    }
    /// Both Pandas run firmware 6.1 (protocol 6). Until a Panda has reported in, assume 6:
    /// the server still refuses an expression a Panda can't show, so nothing can go wrong.
    func proto(_ id: String) -> Int { status[id]?.proto ?? 6 }

    /// Incoming messages still waiting on my Panda (oldest first, like the device shows them).
    var incomingUnread: [Message] {
        messages.filter { $0.recipientDevice == myDevice && $0.isQueued && $0.readAt == nil }.sorted { $0.created < $1.created }
    }
    var outgoingUnread: [Message] {
        messages.filter { $0.senderDevice == myDevice && $0.isQueued && $0.readAt == nil }.sorted { $0.created < $1.created }
    }

    // MARK: Lifecycle

    /// Signed-in users go straight to the dashboard from the on-disk cache; fresh data loads behind it.
    func bootstrap() async {
        guard AppConfig.isConfigured else { phase = .notConfigured; return }
        outbox = loadOutbox()
        guard let s = await AuthManager.shared.current() else { phase = .signedOut; return }
        uid = s.userId
        email = s.email
        if let cache = AppCache.load(for: s.userId) {
            restore(cache)
            if me?.deviceId != nil { phase = .ready }
        }
        if phase == .ready { startLive() }
        let ok = await refresh()
        if phase == .loading || phase == .failed {
            phase = ok ? (me?.deviceId == nil ? .unlinked : .ready) : .failed
            if phase == .ready { startLive() }
        }
        retryPendingSends()
        LocalNotifier.requestAuthorizationIfNeeded()
    }

    func retryLoading() async {
        phase = .loading
        await bootstrap()
    }

    func signIn(email: String, password: String) async throws {
        let session = try await Supabase.signIn(email: email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), password: password)
        await AuthManager.shared.store(session)
        uid = session.userId
        self.email = session.email
        phase = .loading
        let ok = await refresh()
        phase = ok ? (me?.deviceId == nil ? .unlinked : .ready) : .failed
        startLive()
        LocalNotifier.requestAuthorizationIfNeeded()
    }

    func signOut() async {
        stopLive()
        await Supabase.signOut()
        await AuthManager.shared.store(nil)
        clearLocalState()
        phase = .signedOut
    }

    private func clearLocalState() {
        uid = nil; email = nil; profiles = []; messages = []; favorites = []; status = [:]; devices = [:]
        settings = [:]; couple = nil; outbox = []; lastSynced = nil; lastSnapshot = nil
        saveOutbox()
        AppCache.clear()
        WidgetSnapshot.clear()
        WidgetCenter.shared.reloadAllTimelines()
        UNUserNotificationCenter.current().setBadgeCount(0) { _ in }
    }

    /// The session was rejected by Supabase (for example the password was changed elsewhere).
    private func sessionEnded() {
        guard phase != .signedOut else { return }
        stopLive()
        clearLocalState()
        phase = .signedOut
        show("Your session ended. Please sign in again.", warning: true)
    }

    /// Called when the app comes to the foreground (and once after bootstrap).
    func becameActive() {
        guard phase == .ready else { return }
        startLive()
        if Date().timeIntervalSince(lastRefreshAt) > 5 { Task { await refresh() } }
    }

    private func startLive() {
        now = Date()
        realtime.start()
        if ticker == nil {
            // Keeps "online" / "seen 2 min ago" honest without any network traffic.
            ticker = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.now = Date() }
            }
        }
        if pollTimer == nil {
            // Every 20 s while real time is down; while it is up, a light safety reload every 2 minutes.
            pollTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.phase == .ready else { return }
                    let age = Date().timeIntervalSince(self.lastRefreshAt)
                    if !self.live || age > 120 { await self.refresh() }
                }
            }
        }
    }

    func stopLive() {
        realtime.stop()
        ticker?.invalidate(); ticker = nil
        pollTimer?.invalidate(); pollTimer = nil
        live = false
        saveCache()
    }

    private func networkRestored() {
        offline = false
        switch phase {
        case .failed: Task { await retryLoading() }
        case .ready:
            realtime.reconnectNow()
            Task {
                await refresh()
                retryFailedSends()
            }
        default: break
        }
    }

    private func scheduleRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            if !Task.isCancelled { await self.refresh() }
        }
    }

    // MARK: Loading

    /// Reloads everything. Calls that arrive while a load is running are not dropped:
    /// the running load goes round once more, so the newest change is always picked up.
    @discardableResult
    func refresh() async -> Bool {
        guard uid != nil else { return false }
        if refreshing { refreshAgain = true; return true }
        refreshing = true
        defer { refreshing = false }
        var ok = false
        repeat {
            refreshAgain = false
            ok = await load()
        } while refreshAgain && ok
        return ok
    }

    private func load() async -> Bool {
        do {
            async let ps: [Profile] = Supabase.select("profiles")
            async let st: [DeviceStatus] = Supabase.select("device_status")
            async let dv: [DeviceRow] = Supabase.select("devices", [("select", "id,name,color,queue_enabled")])
            let (p, s, d) = try await (ps, st, dv)
            if profiles != p { profiles = p }
            let newStatus = Dictionary(s.map { ($0.deviceId, $0) }, uniquingKeysWith: { a, _ in a })
            if status != newStatus { status = newStatus }
            let newDevices = Dictionary(d.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            if devices != newDevices { devices = newDevices }
            var q: [(String, String)] = [("select", "id,sender_device,recipient_device,payload,created_at,delivered_at,read_at,delivery_mode"),
                                         ("order", "created_at.desc"), ("limit", "200")]
            if let cleared = me?.historyClearedAt { q.append(("created_at", "gt.\(cleared)")) }
            let m: [Message] = try await Supabase.select("messages", q)
            if messages != m { messages = m }
            reconcileOutbox()
        } catch let error as PandaError {
            if case .signedOut = error { sessionEnded() }
            if case .network = error { offline = true }
            return false
        } catch {
            return false
        }
        offline = false
        now = Date()

        // V6+ tables. Each is loaded on its own so one failure never hides the others.
        async let rowsTask: [DeviceSettingsRow]? = try? Supabase.select("device_settings")
        async let favsTask: [FavoriteRow]? = try? Supabase.select("message_favorites", [("select", "message_id")])
        async let coupleTask: [Couple]? = try? Supabase.select("couple_profile", [("select", "*"), ("id", "eq.1")])
        let (rows, favs, c) = await (rowsTask, favsTask, coupleTask)
        if let rows {
            let newSettings = Dictionary(rows.map { ($0.deviceId, $0.settings) }, uniquingKeysWith: { a, _ in a })
            if settings != newSettings { settings = newSettings }
        }
        if let favs {
            let f = Set(favs.map(\.messageId))
            if favorites != f { favorites = f }
        }
        if let c, couple != c.first { couple = c.first }
        schemaV6 = rows != nil

        lastRefreshAt = Date()
        lastSynced = lastRefreshAt
        if phase == .ready, me?.deviceId == nil { phase = .unlinked }
        saveCache()
        afterChange()
        return true
    }

    // MARK: Real-time changes (applied directly, no full reload)

    private func apply(_ c: RowChange) {
        switch c.table {
        case "messages":
            if c.type == "DELETE" {
                if let id = c.oldRecord?["id"] as? String { messages.removeAll { $0.id == id } }
            } else {
                guard let r = c.record, let m: Message = decodeRow(r) else { scheduleRefresh(); return }
                if let cleared = PDate.parse(me?.historyClearedAt), m.created <= cleared { return }
                if let i = messages.firstIndex(where: { $0.id == m.id }) {
                    if messages[i] != m { messages[i] = m }
                } else {
                    messages.insert(m, at: 0)
                    messages.sort { $0.created > $1.created }
                }
                reconcileOutbox()
            }
        case "device_status":
            guard let r = c.record, let s: DeviceStatus = decodeRow(r) else { return }
            if status[s.deviceId] != s { status[s.deviceId] = s }
            now = Date()
        case "device_settings":
            guard let r = c.record, let row: DeviceSettingsRow = decodeRow(r) else { scheduleRefresh(); return }
            if settings[row.deviceId] != row.settings { settings[row.deviceId] = row.settings }
        default:
            return
        }
        localChanged()
    }

    private func decodeRow<T: Decodable>(_ record: [String: Any]) -> T? {
        guard let data = try? JSONSerialization.data(withJSONObject: record) else { return nil }
        return try? Supabase.decoder.decode(T.self, from: data)
    }

    /// Debounced follow-up after real-time changes: widget, notifications, cache.
    private func localChanged() {
        localChangeTask?.cancel()
        localChangeTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            self.saveCache()
            self.afterChange()
        }
    }

    private func afterChange() {
        let snap = WidgetSnapshot(
            myName: me?.displayName ?? PandaDevice.find(myDevice).owner, partnerName: ownerName(partnerDevice),
            myColor: color, partnerColor: partnerColor, myOnline: online(myDevice), partnerOnline: online(partnerDevice),
            partnerLastSeen: status[partnerDevice]?.lastSeen, myLastSeen: status[myDevice]?.lastSeen,
            unread: incomingUnread.count, oldestUnread: incomingUnread.first?.payload,
            partnerScreen: outgoingUnread.first.map { Expressions.isText($0.payload) ? "TEXT" : $0.payload } ?? "idle",
            relationshipStart: couple?.relationshipStart, anniversaryBase: couple?.anniversaryBase, timezone: tz, updatedAt: Date())
        var comparable = snap
        comparable.updatedAt = lastSnapshot?.updatedAt ?? snap.updatedAt
        if comparable != lastSnapshot {
            snap.save()
            lastSnapshot = snap
            WidgetCenter.shared.reloadAllTimelines()
        }
        guard me?.deviceId != nil else { return }
        LocalNotifier.processMessages(messages, myDevice: myDevice, partnerName: ownerName(partnerDevice))
        LocalNotifier.scheduleDateReminders(couple: couple, pinkName: ownerName(PandaDevice.pink.id), blueName: ownerName(PandaDevice.blue.id))
    }

    // MARK: Cache

    private func restore(_ c: AppCache) {
        profiles = c.profiles
        messages = c.messages
        favorites = Set(c.favorites)
        status = Dictionary(c.status.map { ($0.deviceId, $0) }, uniquingKeysWith: { a, _ in a })
        devices = Dictionary(c.devices.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        settings = c.settings
        couple = c.couple
        lastSynced = c.savedAt
        lastSnapshot = WidgetSnapshot.load()
    }

    private func saveCache() {
        guard let uid, !profiles.isEmpty else { return }
        AppCache(uid: uid, profiles: profiles, messages: Array(messages.prefix(200)), favorites: Array(favorites),
                 status: Array(status.values), devices: Array(devices.values), settings: settings, couple: couple,
                 savedAt: lastSynced ?? Date()).save()
    }

    // MARK: Sending (idempotent outbox, same rules as the web app)

    func show(_ text: String, warning: Bool = false) {
        toast = Toast(text: text, warning: warning)
        let id = toast?.id
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if self.toast?.id == id { self.toast = nil }
        }
    }

    /// Queues a message and sends it. Each message has its own id, so a retry can never
    /// create a second copy on the server; an accidental double tap within a second is ignored.
    @discardableResult
    func send(_ payload: String) async -> Bool {
        guard Expressions.validPayload(payload) else { show("That message can’t be sent.", warning: true); return false }
        if let last = outbox.last, last.payload == payload, Date().timeIntervalSince(last.createdAt) < 1.0 { return true }
        let item = OutboxItem(id: UUID().uuidString.lowercased(), payload: payload, createdAt: Date(), state: "sending", error: nil)
        outbox.append(item)
        saveOutbox()
        return await deliver(item)
    }

    func retry(_ id: String) { if let item = outbox.first(where: { $0.id == id }) { Task { await deliver(item) } } }
    func discard(_ id: String) { outbox.removeAll { $0.id == id }; saveOutbox() }

    /// Sends interrupted when the app was closed mid-send (safe: the server ignores repeats of the same id).
    private func retryPendingSends() {
        for item in outbox where item.state == "sending" { Task { await deliver(item) } }
    }

    /// After the connection returns, resend what failed for lack of a connection.
    private func retryFailedSends() {
        for item in outbox where item.state == "failed" && item.retryable == true { Task { await deliver(item) } }
    }

    @discardableResult
    private func deliver(_ item: OutboxItem) async -> Bool {
        updateOutbox(item.id) { $0.state = "sending"; $0.error = nil; $0.retryable = nil }
        do {
            try await PandaAPI.send(payload: item.payload, id: item.id)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            // Kept as "sent" until the stored message arrives (real time or the next load), so it never blinks out.
            updateOutbox(item.id) { $0.state = "sent"; $0.sentAt = Date() }
            reconcileOutbox()
            scheduleRefresh()
            return true
        } catch let error as PandaError {
            switch error {
            case .signedOut:
                updateOutbox(item.id) { $0.state = "failed"; $0.error = "Sign in again to send." }
                sessionEnded()
            case .network:
                updateOutbox(item.id) { $0.state = "failed"; $0.error = "No connection. It will be sent when you’re back online."; $0.retryable = true }
            default:
                if [400, 403, 409, 422].contains(error.status) {
                    outbox.removeAll { $0.id == item.id }
                    saveOutbox()
                    show(error.localizedDescription, warning: true)
                } else {
                    updateOutbox(item.id) { $0.state = "failed"; $0.error = error.localizedDescription; $0.retryable = error.status >= 500 }
                }
            }
        } catch {
            updateOutbox(item.id) { $0.state = "failed"; $0.error = "Not sent." }
        }
        return false
    }

    /// Drops outbox items the server already has, and "sent" items older than a minute.
    private func reconcileOutbox() {
        let ids = Set(messages.map(\.id))
        let before = outbox.count
        outbox.removeAll { ids.contains($0.id) || ($0.state == "sent" && Date().timeIntervalSince($0.sentAt ?? $0.createdAt) > 60) }
        if outbox.count != before { saveOutbox() }
    }

    private func updateOutbox(_ id: String, _ change: (inout OutboxItem) -> Void) {
        guard let i = outbox.firstIndex(where: { $0.id == id }) else { return }
        change(&outbox[i])
        saveOutbox()
    }

    private func loadOutbox() -> [OutboxItem] {
        guard let data = UserDefaults.standard.data(forKey: outboxKey) else { return [] }
        return (try? JSONDecoder().decode([OutboxItem].self, from: data)) ?? []
    }

    private func saveOutbox() {
        if let data = try? JSONEncoder().encode(Array(outbox.suffix(20))) { UserDefaults.standard.set(data, forKey: outboxKey) }
    }

    // MARK: Other actions

    func toggleFavorite(_ id: String) async {
        let on = !favorites.contains(id)
        if on { favorites.insert(id) } else { favorites.remove(id) }
        do {
            if on { try await Supabase.insert("message_favorites", ["message_id": id, "user_id": uid ?? ""]) }
            else { try await Supabase.delete("message_favorites", where: [("message_id", "eq.\(id)"), ("user_id", "eq.\(uid ?? "")")]) }
            saveCache()
        } catch {
            if on { favorites.remove(id) } else { favorites.insert(id) }
            show("Could not update favorites.", warning: true)
        }
    }

    /// Marks messages seen from the phone (the Panda clears them on its next check-in).
    func markRead(_ ids: [String]) async {
        guard !ids.isEmpty else { return }
        let stamp = PDate.iso(Date())
        let previous = messages
        for i in messages.indices where ids.contains(messages[i].id) && messages[i].readAt == nil { messages[i].readAt = stamp }
        do {
            try await PandaAPI.markRead(ids)
            localChanged()
        } catch {
            messages = previous
            show(error.localizedDescription, warning: true)
        }
    }

    func clearHistory() async {
        let stamp = PDate.iso(Date())
        do {
            try await Supabase.update("profiles", where: [("id", "eq.\(uid ?? "")")], ["history_cleared_at": stamp])
            if let i = profiles.firstIndex(where: { $0.id == uid }) { profiles[i].historyClearedAt = stamp }
            messages = []
            saveCache()
            show("Chat cleared on your account.")
            await refresh()
        } catch { show("Could not clear history.", warning: true) }
    }

    func saveSettings(_ deviceId: String, _ s: PandaSettings) async -> Bool {
        do {
            let result = try await PandaAPI.saveSettings(deviceId: deviceId, settings: s)
            settings[deviceId] = result.saved ?? s
            saveCache()
            show(result.woke ? "Saved. The Panda is updating now." : "Saved. The Panda updates the next time it checks in (within a minute).")
            return true
        } catch {
            show(error.localizedDescription, warning: true)
            return false
        }
    }

    func saveCouple(_ patch: [String: Any]) async -> Bool {
        do {
            try await Supabase.update("couple_profile", where: [("id", "eq.1")], patch)
            await refresh()
            return true
        } catch {
            show("Could not save. Check the dates and try again.", warning: true)
            return false
        }
    }

    func setTheme(_ theme: String) async {
        guard let i = profiles.firstIndex(where: { $0.id == uid }) else { return }
        let old = profiles[i].theme
        profiles[i].theme = theme
        do {
            try await Supabase.update("profiles", where: [("id", "eq.\(uid ?? "")")], ["theme": theme])
            saveCache()
        } catch {
            if let j = profiles.firstIndex(where: { $0.id == uid }) { profiles[j].theme = old }
            show("Could not save your preference.", warning: true)
        }
    }

    // MARK: Background refresh (best effort; iOS decides when)

    func backgroundRefresh() async {
        guard AppConfig.isConfigured, let s = await AuthManager.shared.current() else { return }
        if uid == nil {
            uid = s.userId
            if profiles.isEmpty, let cache = AppCache.load(for: s.userId) { restore(cache) }
        }
        await refresh()
    }
}
