import Foundation
import SwiftUI
import UIKit
import WidgetKit

enum AppTab: Hashable { case home, messages, expressions, space, settings }

struct Toast: Identifiable, Equatable {
    let id = UUID()
    let text: String
    var warning = false
}

/// Single source of state for the app. The Supabase database stays the source of
/// truth; this store mirrors it and talks to the existing v6 APIs.
@MainActor
final class AppStore: ObservableObject {
    static let shared = AppStore()

    enum Phase { case loading, notConfigured, signedOut, unlinked, ready }

    @Published var phase: Phase = .loading
    @Published var uid: String?
    @Published var email: String?
    @Published var profiles: [Profile] = []
    @Published var messages: [Message] = []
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

    private let realtime = RealtimeClient()
    private var ticker: Timer?
    private var pollTimer: Timer?
    private var refreshTask: Task<Void, Never>?
    private var pendingRefresh = false
    private var lastSnapshot: WidgetSnapshot?
    private let outboxKey = "pt.outbox.v1"

    private init() {
        realtime.onChange = { [weak self] in self?.scheduleRefresh() }
        realtime.onStatus = { [weak self] joined in self?.live = joined }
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
    func ownerName(_ id: String) -> String { profiles.first { $0.deviceId == id }?.displayName ?? PandaDevice.find(id).owner }
    func deviceName(_ id: String) -> String {
        let n = settings[id]?.name ?? ""
        return n.isEmpty ? PandaDevice.find(id).defaultName : n
    }
    func proto(_ id: String) -> Int { status[id]?.proto ?? 5 }

    /// Incoming messages still waiting on my Panda (oldest first, like the device shows them).
    var incomingUnread: [Message] {
        messages.filter { $0.recipientDevice == myDevice && $0.isQueued && $0.readAt == nil }.sorted { $0.createdAt < $1.createdAt }
    }
    var outgoingUnread: [Message] {
        messages.filter { $0.senderDevice == myDevice && $0.isQueued && $0.readAt == nil }.sorted { $0.createdAt < $1.createdAt }
    }

    // MARK: Lifecycle

    func bootstrap() async {
        guard AppConfig.isConfigured else { phase = .notConfigured; return }
        outbox = loadOutbox()
        if let s = await AuthManager.shared.current() {
            uid = s.userId
            email = s.email
            await refresh()
            if phase == .loading { phase = me == nil ? .unlinked : .ready }
            retryPendingSends()
        } else {
            phase = .signedOut
        }
    }

    func signIn(email: String, password: String) async throws {
        let session = try await Supabase.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
        await AuthManager.shared.store(session)
        uid = session.userId
        self.email = session.email
        phase = .loading
        await refresh()
        phase = me == nil ? .unlinked : .ready
        becameActive()
        LocalNotifier.requestAuthorizationIfNeeded()
    }

    func signOut() async {
        stopLive()
        await Supabase.signOut()
        await AuthManager.shared.store(nil)
        uid = nil; profiles = []; messages = []; favorites = []; status = [:]; couple = nil
        WidgetCenter.shared.reloadAllTimelines()
        phase = .signedOut
    }

    func becameActive() {
        guard phase == .ready else { return }
        now = Date()
        realtime.start()
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.now = Date() }
        }
        // Polling only while the websocket is not joined.
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.live else { return }
                await self.refresh()
            }
        }
        Task { await refresh() }
    }

    func stopLive() {
        realtime.stop()
        ticker?.invalidate(); ticker = nil
        pollTimer?.invalidate(); pollTimer = nil
        live = false
    }

    private func scheduleRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 250_000_000)
            if !Task.isCancelled { await self.refresh() }
        }
    }

    // MARK: Loading

    func refresh() async {
        guard uid != nil else { return }
        if pendingRefresh { return }
        pendingRefresh = true
        defer { pendingRefresh = false }
        do {
            async let ps: [Profile] = Supabase.select("profiles")
            async let st: [DeviceStatus] = Supabase.select("device_status")
            async let dv: [DeviceRow] = Supabase.select("devices", [("select", "id,name,color,queue_enabled")])
            let (p, s, d) = try await (ps, st, dv)
            profiles = p
            status = Dictionary(uniqueKeysWithValues: s.map { ($0.deviceId, $0) })
            devices = Dictionary(uniqueKeysWithValues: d.map { ($0.id, $0) })
            var q: [(String, String)] = [("select", "id,sender_device,recipient_device,payload,created_at,delivered_at,read_at,delivery_mode"),
                                         ("order", "created_at.desc"), ("limit", "200")]
            if let cleared = me?.historyClearedAt { q.append(("created_at", "gt.\(cleared)")) }
            messages = try await Supabase.select("messages", q)
            outbox.removeAll { item in messages.contains { $0.id == item.id } }
            saveOutbox()
        } catch let error as PandaError {
            if case .signedOut = error { phase = .signedOut; return }
            return
        } catch { return }

        // v6 tables (absent before the v6 migration: the app keeps working without them).
        do {
            let rows: [DeviceSettingsRow] = try await Supabase.select("device_settings")
            settings = Dictionary(uniqueKeysWithValues: rows.map { ($0.deviceId, $0.settings) })
            let favs: [FavoriteRow] = try await Supabase.select("message_favorites", [("select", "message_id")])
            favorites = Set(favs.map(\.messageId))
            let c: [Couple] = try await Supabase.select("couple_profile", [("select", "*"), ("id", "eq.1")])
            couple = c.first
            schemaV6 = true
        } catch {
            schemaV6 = false
        }
        afterRefresh()
    }

    private func afterRefresh() {
        let snap = WidgetSnapshot(
            myName: me?.displayName ?? PandaDevice.find(myDevice).owner, partnerName: ownerName(partnerDevice),
            myColor: color, partnerColor: partnerColor, myOnline: online(myDevice), partnerOnline: online(partnerDevice),
            partnerLastSeen: status[partnerDevice]?.lastSeen, unread: incomingUnread.count, oldestUnread: incomingUnread.first?.payload,
            partnerScreen: outgoingUnread.first.map { Expressions.isText($0.payload) ? "TEXT" : $0.payload } ?? "idle",
            relationshipStart: couple?.relationshipStart, anniversaryBase: couple?.anniversaryBase, timezone: tz, updatedAt: Date())
        var comparable = snap
        comparable.updatedAt = lastSnapshot?.updatedAt ?? snap.updatedAt
        if comparable != lastSnapshot {
            snap.save()
            lastSnapshot = snap
            WidgetCenter.shared.reloadAllTimelines()
        }
        LocalNotifier.processMessages(messages, myDevice: myDevice, partnerName: ownerName(partnerDevice))
        LocalNotifier.scheduleDateReminders(couple: couple, pinkName: ownerName(PandaDevice.pink.id), blueName: ownerName(PandaDevice.blue.id))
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

    @discardableResult
    func send(_ payload: String) async -> Bool {
        guard Expressions.validPayload(payload) else { show("That message can’t be sent.", warning: true); return false }
        let item = OutboxItem(id: UUID().uuidString.lowercased(), payload: payload, createdAt: Date(), state: "sending", error: nil)
        outbox.append(item)
        saveOutbox()
        return await deliver(item)
    }

    func retry(_ id: String) { if let item = outbox.first(where: { $0.id == id }) { Task { await deliver(item) } } }
    func discard(_ id: String) { outbox.removeAll { $0.id == id }; saveOutbox() }

    private func retryPendingSends() {
        for item in outbox where item.state == "sending" { Task { await deliver(item) } }
    }

    @discardableResult
    private func deliver(_ item: OutboxItem) async -> Bool {
        updateOutbox(item.id) { $0.state = "sending"; $0.error = nil }
        do {
            try await PandaAPI.send(payload: item.payload, id: item.id)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            await refresh()
            outbox.removeAll { $0.id == item.id }
            saveOutbox()
            return true
        } catch let error as PandaError {
            if [400, 403, 409, 422].contains(error.status) {
                outbox.removeAll { $0.id == item.id }
                saveOutbox()
                show(error.localizedDescription, warning: true)
            } else {
                updateOutbox(item.id) { $0.state = "failed"; $0.error = error.localizedDescription }
            }
        } catch {
            updateOutbox(item.id) { $0.state = "failed"; $0.error = "Not sent." }
        }
        return false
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
        } catch {
            show("Could not update favorites.", warning: true)
            await refresh()
        }
    }

    func markRead(_ ids: [String]) async {
        guard !ids.isEmpty else { return }
        do { try await PandaAPI.markRead(ids); await refresh() } catch { show(error.localizedDescription, warning: true) }
    }

    func clearHistory() async {
        do {
            try await Supabase.update("profiles", where: [("id", "eq.\(uid ?? "")")], ["history_cleared_at": PDate.iso(Date())])
            messages = []
            show("Chat cleared on your account.")
            await refresh()
        } catch { show("Could not clear history.", warning: true) }
    }

    func saveSettings(_ deviceId: String, _ s: PandaSettings) async -> Bool {
        do {
            let woke = try await PandaAPI.saveSettings(deviceId: deviceId, settings: s)
            settings[deviceId] = s
            show(woke ? "Saved. The Panda is updating now." : "Saved. The Panda updates the next time it checks in.")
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
        do {
            try await Supabase.update("profiles", where: [("id", "eq.\(uid ?? "")")], ["theme": theme])
            if let i = profiles.firstIndex(where: { $0.id == uid }) { profiles[i].theme = theme }
        } catch { show("Could not save your preference.", warning: true) }
    }

    // MARK: Background refresh (best effort; iOS decides when)

    func backgroundRefresh() async {
        guard AppConfig.isConfigured, let s = await AuthManager.shared.current() else { return }
        uid = s.userId
        await refresh()
    }
}
