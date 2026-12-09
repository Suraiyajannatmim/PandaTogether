import SwiftUI
import UIKit
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @State private var panda = ""
    @State private var notifyMessages = LocalNotifier.enabledForMessages
    @State private var notifyDates = LocalNotifier.enabledForDates
    @State private var notificationsAllowed: Bool?
    @State private var confirmSignOut = false

    var body: some View {
        let id = panda.isEmpty ? store.myDevice : panda
        Form {
            Section {
                Picker("Panda", selection: $panda) {
                    Text("Your Panda").tag(store.myDevice)
                    Text("\(store.ownerName(store.partnerDevice))’s Panda").tag(store.partnerDevice)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }
            DeviceStatusSection(id: id)
            Section("Panda settings") {
                if store.schemaV6 {
                    NavigationLink { DisplayModeView(deviceId: id) } label: {
                        LabeledContent { Text(DisplayModeOption.title(store.settings[id]?.idle)) } label: { Label("Display", systemImage: "clock") }
                    }
                    NavigationLink { DeviceSettingsView(deviceId: id) } label: { Label("Look, clock, night mode, touch", systemImage: "slider.horizontal.3") }
                } else {
                    Text("Panda settings appear after the v6 database update is applied.").foregroundStyle(Theme.ink2)
                }
            }

            Section("Appearance") {
                Picker("Theme", selection: Binding(get: { store.me?.theme ?? "system" }, set: { v in Task { await store.setTheme(v) } })) {
                    Text("Automatic").tag("system"); Text("Light").tag("light"); Text("Dark").tag("dark")
                }
                .pickerStyle(.segmented)
            }

            Section {
                if notificationsAllowed == false {
                    Button("Allow notifications in Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
                Toggle("New messages and seen receipts", isOn: $notifyMessages)
                    .onChange(of: notifyMessages) { _, v in LocalNotifier.enabledForMessages = v }
                Toggle("Anniversary and birthday reminders", isOn: $notifyDates)
                    .onChange(of: notifyDates) { _, v in
                        LocalNotifier.enabledForDates = v
                        LocalNotifier.scheduleDateReminders(couple: store.couple, pinkName: store.ownerName(PandaDevice.pink.id), blueName: store.ownerName(PandaDevice.blue.id), force: true)
                    }
            } header: { Text("Notifications") } footer: {
                Text("Without a paid Apple membership there is no instant push. Messages notify instantly while the app is open, and otherwise when iOS runs a background refresh (often within an hour). Date reminders are scheduled on the phone and always arrive. For instant alerts when the app is closed, also install the web app (below) and turn on its notifications.")
            }

            SchedulesSection()

            Section {
                if let days = SigningInfo.daysLeft {
                    LabeledContent("App signature", value: days == 0 ? "Expires today" : "\(days) day\(days == 1 ? "" : "s") left")
                } else {
                    LabeledContent("App signature", value: "Development build")
                }
                if let url = AppConfig.webAppURL {
                    Link(destination: url) { Label("Open the web app (instant notifications)", systemImage: "safari") }
                }
            } header: { Text("This app") } footer: {
                Text("Free Apple accounts sign apps for 7 days. To renew, connect the iPhone to the Mac, open the project in Xcode and press Run. Your data and sign-in stay as they are. You’ll get a reminder the day before.")
            }

            DiagnosticsSection()

            Section {
                if let email = store.email { LabeledContent("Signed in as", value: email) }
                Button("Sign out", role: .destructive) { confirmSignOut = true }
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Sign out of PandaTogether?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) { Task { await store.signOut() } }
        }
        .task {
            if panda.isEmpty { panda = store.myDevice }
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            notificationsAllowed = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            if settings.authorizationStatus == .notDetermined { LocalNotifier.requestAuthorizationIfNeeded() }
        }
    }
}

struct DeviceStatusSection: View {
    @EnvironmentObject var store: AppStore
    let id: String

    var body: some View {
        let st = store.status[id]
        let on = store.online(id)
        let waiting = store.messages.filter { $0.recipientDevice == id && $0.isQueued && $0.readAt == nil }
        Section {
            HStack(spacing: 14) {
                PandaHead(code: on ? "idle" : "sleep", color: PandaDevice.find(id).color, size: 60, animated: false, online: on)
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.deviceName(id)).font(.title3.weight(.black))
                    PresenceLabel(online: on, lastSeen: st?.lastSeen, now: store.now)
                }
            }
            if let c = st?.identityConflictAt, let d = PDate.parse(c), Date().timeIntervalSince(d) < 7 * 86_400 {
                Label("Two different boards used this Panda’s identity recently. Make sure each Panda has its own firmware folder and secrets.h.",
                      systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.warn).font(.footnote.weight(.semibold))
            }
            LabeledContent("Last heartbeat", value: PDate.parse(st?.lastSeen)?.formatted(date: .abbreviated, time: .shortened) ?? "—")
            LabeledContent("Firmware", value: st?.firmware.map { "v\($0)" } ?? (st?.lastSeen == nil ? "—" : "V5 (update available)"))
            LabeledContent("Wi-Fi signal", value: st?.rssi.map { $0 > -60 ? "Strong (\($0) dBm)" : $0 > -72 ? "Good (\($0) dBm)" : "Weak (\($0) dBm)" } ?? "—")
            LabeledContent("Live connection", value: st?.mqttConnected.map { $0 ? "Connected" : "Reconnecting" } ?? "—")
            LabeledContent("Waiting for this Panda", value: waiting.isEmpty ? "Nothing" : "\(waiting.count) unread, \(waiting.filter { $0.deliveredAt == nil }.count) not yet shown")
            LabeledContent("Not yet synced on the Panda", value: st?.outbox.map { "\($0) to send, \(st?.pendingAcks ?? 0) seen taps" } ?? "—")
            LabeledContent("Free memory", value: st?.freeHeap.map { "\($0 / 1024) KB" } ?? "—")
            LabeledContent("Offline delivery", value: (store.devices[id]?.queueEnabled ?? false) ? "On" : "Off (live only)")
            LabeledContent("This app’s live updates", value: store.offline ? "Offline" : (store.live ? "Real time" : "Every 20 seconds"))
            if let synced = store.lastSynced {
                LabeledContent("Last synced") { Text(synced, style: .relative) + Text(" ago") }
            }
        } header: { Text("Status") }
    }
}

struct DeviceSettingsView: View {
    @EnvironmentObject var store: AppStore
    let deviceId: String
    @State private var s = PandaSettings()
    @State private var loaded = false
    @State private var busy = false

    init(deviceId: String) { self.deviceId = deviceId }

    /// Starts editing from the saved settings, never from defaults (that would overwrite them on Save).
    private func loadIfReady() {
        guard !loaded, let saved = store.settings[deviceId] else { return }
        s = saved
        loaded = true
    }

    /// True when nothing on this screen differs from what is saved (the display mode is edited elsewhere).
    private var unchanged: Bool {
        let saved = store.settings[deviceId] ?? PandaSettings()
        var edited = s
        edited.idle = saved.idle
        return edited == saved
    }

    private let faces = [("smile", "Gentle smile"), ("happy", "Happy"), ("shy", "Shy blush"), ("love", "Heart eyes"), ("calm", "Calm")]
    private var cheeks: [(String, UInt32)] {
        PandaDevice.find(deviceId).color == "blue"
            ? [("#7EC8FF", 0x7EC8FF), ("#8FB8FF", 0x8FB8FF), ("#6FD3F7", 0x6FD3F7), ("#A9B8FF", 0xA9B8FF)]
            : [("#FF8FB8", 0xFF8FB8), ("#FFA6C9", 0xFFA6C9), ("#FF7AA8", 0xFF7AA8), ("#F78FD0", 0xF78FD0)]
    }

    var body: some View {
        Form {
            Section("Look") {
                TextField(PandaDevice.find(deviceId).defaultName, text: $s.name)
                HStack(spacing: 14) {
                    Text("Cheeks")
                    Spacer()
                    ForEach(cheeks, id: \.0) { hex, value in
                        let selected = (s.cheek.isEmpty ? cheeks[0].0 : s.cheek).uppercased() == hex
                        Circle().fill(Color(hex: value)).frame(width: 30, height: 30)
                            .overlay(Circle().stroke(selected ? store.accent : Color.clear, lineWidth: 3).padding(-4))
                            .onTapGesture { s.cheek = hex }
                            .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                Picker("Resting face", selection: $s.face) { ForEach(faces, id: \.0) { Text($0.1).tag($0.0) } }
                NavigationLink { DisplayModeView(deviceId: deviceId) } label: {
                    LabeledContent("Display", value: DisplayModeOption.title(store.settings[deviceId]?.idle))
                }
                Picker("Animation", selection: $s.anim) { Text("Lively").tag("lively"); Text("Calm").tag("calm"); Text("Still").tag("still") }
                Toggle("24-hour clock", isOn: $s.clock24)
                Picker("Time zone", selection: $s.tz) { ForEach(TimeZones.all, id: \.0) { Text($0.0).tag($0.0) } }
                Toggle("Status light only when something is wrong", isOn: Binding(get: { s.statusDot == "problems" }, set: { s.statusDot = $0 ? "problems" : "always" }))
            }
            Section {
                Toggle("Sleep at night", isOn: $s.night.enabled)
                if s.night.enabled {
                    TimeRow(title: "From", hhmm: $s.night.start)
                    TimeRow(title: "Until", hhmm: $s.night.end)
                }
            } header: { Text("Night mode") } footer: { Text("Shows a dim sleeping face between these times; new messages still wake it. Brightness can’t be adjusted: the Panda’s screen has no backlight control wired, so night mode uses darker colours instead.") }
            Section {
                ForEach([("tap1", "Single tap"), ("tap2", "Double tap"), ("tap3", "Triple tap"), ("hold", "Hold 2–3 seconds")], id: \.0) { key, label in
                    Picker(label, selection: Binding(get: { s.gestures[key] ?? "NONE" }, set: { s.gestures[key] = $0 })) {
                        Text("Do nothing").tag("NONE")
                        ForEach(Expressions.all) { Text($0.label).tag($0.code) }
                    }
                }
            } header: { Text("Touch shortcuts") } footer: { Text("Holding 10 seconds always opens Wi-Fi setup. While a message is on screen, a tap marks it seen instead.") }
        }
        .navigationTitle(store.deviceName(deviceId))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(busy ? "Saving…" : "Save") {
                    busy = true
                    // The display mode is chosen on its own screen and saved there; keep the latest one.
                    var out = s
                    out.idle = store.settings[deviceId]?.idle ?? s.idle
                    Task { _ = await store.saveSettings(deviceId, out); busy = false }
                }
                .disabled(busy || !loaded || unchanged)
            }
        }
        .disabled(!loaded)
        .overlay { if !loaded { ProgressView("Loading this Panda’s settings…") } }
        .onAppear(perform: loadIfReady)
        .onChange(of: store.settings[deviceId]) { _, _ in loadIfReady() }
    }
}

/// Edits an "HH:mm" string with a native time picker.
struct TimeRow: View {
    let title: String
    @Binding var hhmm: String
    private static let f: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; f.locale = Locale(identifier: "en_US_POSIX"); return f }()
    var body: some View {
        DatePicker(title, selection: Binding(get: { Self.f.date(from: hhmm) ?? Date() }, set: { hhmm = Self.f.string(from: $0) }),
                   displayedComponents: .hourAndMinute)
    }
}

struct SchedulesSection: View {
    @EnvironmentObject var store: AppStore
    @State private var rows: [Schedule] = []
    @State private var adding = false
    private let days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    var body: some View {
        Section {
            ForEach(rows) { r in
                let own = r.senderDevice == store.myDevice
                HStack {
                    Text(Expressions.emoji(r.payload))
                    VStack(alignment: .leading) {
                        Text(Expressions.label(r.payload)).font(.subheadline.weight(.bold))
                        Text(describe(r) + (own ? "" : ", from \(store.ownerName(r.senderDevice))")).font(.caption).foregroundStyle(Theme.ink2)
                    }
                    Spacer()
                    if own {
                        Toggle("", isOn: Binding(get: { r.enabled }, set: { v in
                            Task { try? await Supabase.update("scheduled_messages", where: [("id", "eq.\(r.id)")], ["enabled": v]); await load() }
                        })).labelsHidden()
                    }
                }
                .swipeActions {
                    if own {
                        Button(role: .destructive) {
                            Task { try? await Supabase.delete("scheduled_messages", where: [("id", "eq.\(r.id)")]); await load() }
                        } label: { Label("Delete", systemImage: "trash") }
                    }
                }
            }
            Button { adding = true } label: { Label("Schedule a message", systemImage: "plus") }
        } header: { Text("Scheduled messages") } footer: {
            Text("Sent by the server, so they arrive even when both phones are off. Needs the free 5-minute Supabase scheduler (docs/DEPLOYMENT.md).")
        }
        .task { await load() }
        .sheet(isPresented: $adding) { ScheduleSheet { await load() } }
    }

    private func load() async {
        rows = (try? await Supabase.select("scheduled_messages", [("select", "*"), ("order", "created_at.asc")])) ?? rows
    }

    private func describe(_ r: Schedule) -> String {
        let time = String((r.timeOfDay ?? "").prefix(5))
        switch r.kind {
        case "once": return "Once, " + (PDate.parse(r.runAt)?.formatted(date: .abbreviated, time: .shortened) ?? "")
        case "daily": return "Every day at \(time)"
        default: return (r.weekdays ?? []).map { days[$0 % 7] }.joined(separator: ", ") + " at \(time)"
        }
    }
}

struct ScheduleSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let onSaved: () async -> Void
    @State private var payload = "MORNING"
    @State private var custom = ""
    @State private var kind = "daily"
    @State private var time = Calendar.current.date(bySettingHour: 7, minute: 30, second: 0, of: Date()) ?? Date()
    @State private var weekdays: Set<Int> = [1, 2, 3, 4, 5]
    private let days = ["S", "M", "T", "W", "T", "F", "S"]

    init(onSaved: @escaping () async -> Void) { self.onSaved = onSaved }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Message", selection: $payload) {
                    ForEach(Expressions.all) { Text("\($0.emoji) \($0.label)").tag($0.code) }
                    Text("Write my own…").tag("TEXT")
                }
                if payload == "TEXT" { TextField("Your words (English letters, up to 80)", text: $custom) }
                Picker("Repeat", selection: $kind) { Text("Every day").tag("daily"); Text("Some days").tag("weekly"); Text("Once").tag("once") }
                    .pickerStyle(.segmented)
                if kind == "weekly" {
                    HStack {
                        ForEach(0..<7, id: \.self) { i in
                            Text(days[i]).font(.subheadline.weight(.heavy)).frame(width: 34, height: 34)
                                .background(weekdays.contains(i) ? store.accent : Theme.mist, in: Circle())
                                .foregroundStyle(weekdays.contains(i) ? Color.white : Theme.ink)
                                .onTapGesture { if weekdays.contains(i) { weekdays.remove(i) } else { weekdays.insert(i) } }
                        }
                    }
                }
                DatePicker("Time", selection: $time, displayedComponents: kind == "once" ? [.date, .hourAndMinute] : [.hourAndMinute])
                Text("Times use \(store.tz). If the scheduler runs more than 30 minutes late, that one is skipped instead of arriving late.")
                    .font(.footnote).foregroundStyle(Theme.ink2)
            }
            .navigationTitle("Schedule a message")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Schedule") { Task { await save() } } }
            }
        }
    }

    private func save() async {
        let message = payload == "TEXT" ? "TEXT:" + Expressions.normalize(custom) : payload
        guard Expressions.validPayload(message) else { store.show("Write a short message in English letters (up to 80).", warning: true); return }
        var row: [String: Any] = ["sender_device": store.myDevice, "payload": message, "kind": kind, "timezone": store.tz]
        if kind == "once" {
            row["run_at"] = PDate.iso(time)
        } else {
            let c = Calendar.current.dateComponents([.hour, .minute], from: time)
            row["time_of_day"] = String(format: "%02d:%02d", c.hour ?? 7, c.minute ?? 30)
            if kind == "weekly" {
                guard !weekdays.isEmpty else { store.show("Pick at least one day.", warning: true); return }
                row["weekdays"] = weekdays.sorted()
            }
        }
        do {
            try await Supabase.insert("scheduled_messages", row)
            store.show("Scheduled.")
            await onSaved()
            dismiss()
        } catch { store.show("Could not schedule it. Has the v6 database update been applied?", warning: true) }
    }
}

struct DiagnosticsSection: View {
    @State private var result: [String: Any]?
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        Section {
            Button(busy ? "Checking…" : "Run connection check") {
                busy = true
                Task {
                    do { result = try await PandaAPI.diagnostics(); error = nil } catch { self.error = error.localizedDescription }
                    busy = false
                }
            }
            .disabled(busy)
            if let error { Text(error).foregroundStyle(Theme.warn) }
            if let server = result?["server"] as? [String: Any] {
                row("Database admin key", server["supabaseServiceKey"])
                row("Live messaging (MQTT)", server["mqtt"])
                row("Pink Panda key", server["pinkToken"])
                row("Blue Panda key", server["blueToken"])
                row("Web notifications", server["push"])
                row("Scheduler secret", server["cron"])
                row("Database version", (result?["schema"] as? String) == "v6" ? "ok" : "Apply v6 update")
            }
        } header: { Text("Connection check") } footer: { Text("Checks the server setup without showing any keys or passwords.") }
    }

    @ViewBuilder private func row(_ label: String, _ value: Any?) -> some View {
        let ok = (value as? Bool) == true || (value as? String) == "ok"
        let text = (value as? Bool).map { $0 ? "Ready" : "Missing" } ?? ((value as? String) == "ok" ? "Ready" : (value as? String ?? "—"))
        LabeledContent(label) { Text(text).foregroundStyle(ok ? Theme.ok : Theme.warn).fontWeight(.bold) }
    }
}


// MARK: - Display mode

/// The screens a Panda rests on when no message is waiting. Mirrors IDLE_MODES in lib/device-settings.js.
struct DisplayModeOption: Identifiable {
    let id: String
    let title: String
    let detail: String
    let symbol: String

    static let all: [DisplayModeOption] = [
        DisplayModeOption(id: "clock", title: "Clock", detail: "Time, AM/PM, day and date", symbol: "clock"),
        DisplayModeOption(id: "face", title: "Animated panda face", detail: "Blinks and glances around", symbol: "face.smiling"),
        DisplayModeOption(id: "days", title: "Relationship day counter", detail: "Which day together it is today", symbol: "heart.text.square"),
        DisplayModeOption(id: "anniversary", title: "Anniversary countdown", detail: "Days until your next anniversary", symbol: "calendar.badge.clock"),
        DisplayModeOption(id: "sleep", title: "Sleeping mode", detail: "A sleeping panda, nothing else", symbol: "moon.zzz"),
        DisplayModeOption(id: "rotate", title: "Rotate through all", detail: "Clock, day counter, face and countdown in turn", symbol: "arrow.triangle.2.circlepath"),
    ]

    static func title(_ id: String?) -> String {
        let id = id ?? PandaSettings().idle
        return all.first { $0.id == id }?.title ?? "Clock"
    }
}

/// Picks a Panda's resting screen. A tap saves straight away, so the Panda changes within seconds.
struct DisplayModeView: View {
    @EnvironmentObject var store: AppStore
    let deviceId: String
    @State private var saving: String?

    init(deviceId: String) { self.deviceId = deviceId }

    private var current: String { store.settings[deviceId]?.idle ?? PandaSettings().idle }
    private var hasStartDate: Bool { (store.couple?.relationshipStart ?? "").isEmpty == false }

    var body: some View {
        Form {
            Section {
                HStack {
                    Spacer()
                    LcdIdle(info: IdleInfo(mode: current, clock24: store.settings[deviceId]?.clock24 ?? false,
                                           tz: store.settings[deviceId]?.tz ?? "Asia/Dhaka",
                                           start: store.couple?.relationshipStart, anniversary: store.couple?.anniversaryBase),
                            color: PandaDevice.find(deviceId).color)
                        .frame(width: 170)
                    Spacer()
                }
                .listRowBackground(Color.clear)
                .accessibilityHidden(true)
            }
            Section {
                ForEach(DisplayModeOption.all) { option in
                    Button { choose(option.id) } label: { row(option) }
                        .disabled(saving != nil || store.settings[deviceId] == nil)
                        .accessibilityAddTraits(current == option.id ? .isSelected : [])
                }
            } header: {
                Text(store.deviceName(deviceId))
            } footer: {
                Text("A new message always replaces this screen until it is tapped as seen. The Panda keeps your choice after a restart. Night mode, if on, shows a sleeping face at night whatever is chosen here.")
            }
            if !hasStartDate && (current == "days" || current == "anniversary") {
                Section {
                    Text("Add your relationship start date in Our space. Until then the Panda shows the clock.")
                        .foregroundStyle(Theme.ink2)
                }
            }
            if store.settings[deviceId] == nil {
                Section { Text("Loading this Panda’s settings…").foregroundStyle(Theme.ink2) }
            }
        }
        .navigationTitle("Display")
    }

    private func row(_ option: DisplayModeOption) -> some View {
        HStack(spacing: 14) {
            Image(systemName: option.symbol)
                .font(.title3)
                .foregroundStyle(store.accent)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(option.title).foregroundStyle(Theme.ink)
                Text(option.detail).font(.footnote).foregroundStyle(Theme.ink2)
            }
            Spacer()
            if saving == option.id {
                ProgressView()
            } else if current == option.id {
                Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(store.accent)
            }
        }
        .contentShape(Rectangle())
    }

    private func choose(_ id: String) {
        guard id != current, saving == nil, var s = store.settings[deviceId] else { return }
        s.idle = id
        saving = id
        Task {
            _ = await store.saveSettings(deviceId, s)
            saving = nil
        }
    }
}
