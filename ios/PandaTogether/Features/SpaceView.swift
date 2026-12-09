import SwiftUI
import PhotosUI
import UIKit

@MainActor
final class SpaceModel: ObservableObject {
    @Published var specials: [SpecialDate] = []
    @Published var countdowns: [Countdown] = []
    @Published var memories: [Memory] = []
    @Published var notes: [Note] = []
    @Published var photoURLs: [String: URL] = [:]
    @Published var loadedOnce = false
    private var lastLoad = Date.distantPast
    private var urlsSignedAt = Date.distantPast

    /// Loads the four lists in parallel. When switching tabs it skips the reload if the data is
    /// under a minute old; pull-to-refresh and saves always reload.
    func load(force: Bool = true) async {
        if !force && Date().timeIntervalSince(lastLoad) < 60 { return }
        lastLoad = Date()
        async let sp: [SpecialDate]? = try? Supabase.select("special_dates", [("select", "*"), ("order", "date.asc")])
        async let cd: [Countdown]? = try? Supabase.select("countdowns", [("select", "*"), ("order", "target.asc")])
        async let me: [Memory]? = try? Supabase.select("memories", [("select", "*"), ("order", "happened_on.desc.nullslast")])
        async let no: [Note]? = try? Supabase.select("notes", [("select", "*"), ("order", "updated_at.desc")])
        let (a, b, c, d) = await (sp, cd, me, no)
        if let a, a != specials { specials = a }
        if let b, b != countdowns { countdowns = b }
        if let c, c != memories { memories = c }
        if let d, d != notes { notes = d }
        loadedOnce = true
        // Photo links are signed for an hour; renew them all after 50 minutes so pictures never go blank.
        let renewAll = Date().timeIntervalSince(urlsSignedAt) > 50 * 60
        let paths = memories.compactMap(\.photoPath).filter { renewAll || photoURLs[$0] == nil }
        guard !paths.isEmpty else { return }
        if let urls = try? await Supabase.signedURLs(paths) {
            if renewAll { photoURLs = urls; urlsSignedAt = Date() } else { photoURLs.merge(urls) { _, new in new } }
        }
    }
}

struct SpaceView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var model = SpaceModel()
    @State private var sheet: SpaceSheet?
    @State private var toDelete: (table: String, id: String, photo: String?)?

    enum SpaceSheet: Identifiable {
        case dates, special, countdown, memory, note(Note?)
        var id: String {
            switch self {
            case .dates: return "dates"; case .special: return "special"; case .countdown: return "countdown"
            case .memory: return "memory"; case .note(let n): return "note-\(n?.id ?? "new")"
            }
        }
    }

    struct Upcoming: Identifiable { let id: String; let emoji: String; let title: String; let date: String; let days: Int; let specialId: String? }

    private var upcoming: [Upcoming] {
        let today = DateMath.today(in: store.tz)
        var items: [Upcoming] = []
        if let base = store.couple?.anniversaryBase, let a = DateMath.nextYearly(base, today: today) {
            items.append(Upcoming(id: "anniv", emoji: "💞", title: a.years > 0 ? "\(DateMath.ordinal(a.years)) anniversary" : "Anniversary", date: a.date, days: a.days, specialId: nil))
        }
        for (id, d) in [(PandaDevice.pink.id, store.couple?.pinkBirthday), (PandaDevice.blue.id, store.couple?.blueBirthday)] {
            if let d, let n = DateMath.nextYearly(d, today: today) {
                items.append(Upcoming(id: id, emoji: "🎂", title: "\(store.ownerName(id))’s birthday", date: n.date, days: n.days, specialId: nil))
            }
        }
        for s in model.specials {
            if s.yearly ?? true, let n = DateMath.nextYearly(s.date, today: today) {
                items.append(Upcoming(id: s.id, emoji: s.emoji ?? "✨", title: s.title, date: n.date, days: n.days, specialId: s.id))
            } else if s.date >= today {
                items.append(Upcoming(id: s.id, emoji: s.emoji ?? "✨", title: s.title, date: s.date, days: DateMath.daysBetween(today, s.date), specialId: s.id))
            }
        }
        return items.sorted { $0.days < $1.days }
    }

    var body: some View {
        let today = DateMath.today(in: store.tz)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                hero(today: today)

                section("Coming up", add: { sheet = .special }) {
                    if upcoming.isEmpty {
                        EmptyCard(title: "No dates yet", detail: "Add birthdays, your anniversary or any day that matters.")
                    } else {
                        VStack(spacing: 0) {
                            ForEach(upcoming) { u in
                                HStack(spacing: 12) {
                                    Text(u.emoji).font(.title2).frame(width: 32)
                                    VStack(alignment: .leading) {
                                        Text(u.title).font(.subheadline.weight(.heavy))
                                        Text(DateMath.pretty(u.date, style: .medium)).font(.caption).foregroundStyle(Theme.ink2)
                                    }
                                    Spacer()
                                    Text(u.days == 0 ? "Today" : u.days == 1 ? "Tomorrow" : "\(u.days) days")
                                        .font(.subheadline.weight(.black)).foregroundStyle(u.days == 0 ? store.accent : Theme.ink2)
                                }
                                .padding(.vertical, 10)
                                .contextMenu {
                                    if let sid = u.specialId {
                                        Button(role: .destructive) { toDelete = ("special_dates", sid, nil) } label: { Label("Delete", systemImage: "trash") }
                                    }
                                }
                                if u.id != upcoming.last?.id { Divider() }
                            }
                        }
                        .card(padding: 14)
                    }
                }

                section("Countdowns", add: { sheet = .countdown }) {
                    if model.countdowns.isEmpty {
                        EmptyCard(title: "Waiting for something?", detail: "Count down to the next time you meet, a trip or a call.")
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                            ForEach(model.countdowns) { c in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.emoji ?? "⏳").font(.title2)
                                    Text(countdownText(c.target)).font(.title3.weight(.black))
                                    Text(c.title).font(.subheadline.weight(.bold)).foregroundStyle(Theme.ink2)
                                }
                                .card(padding: 14)
                                .contextMenu { Button(role: .destructive) { toDelete = ("countdowns", c.id, nil) } label: { Label("Delete", systemImage: "trash") } }
                            }
                        }
                    }
                }

                let favPhotos = model.memories.filter { $0.photoPath != nil && ($0.favorite ?? false) }
                if !favPhotos.isEmpty {
                    SectionTitle(text: "Favorite pictures")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(favPhotos) { m in
                                if let path = m.photoPath, let url = model.photoURLs[path] {
                                    AsyncImage(url: url) { img in img.resizable().scaledToFill() } placeholder: { Theme.mist }
                                        .frame(width: 140, height: 180).clipShape(RoundedRectangle(cornerRadius: 16))
                                }
                            }
                        }
                    }
                }

                section("Memories", add: { sheet = .memory }) {
                    if model.memories.isEmpty {
                        EmptyCard(title: "Your first memory", detail: "Save a moment with a photo, a date and a few words.")
                    } else {
                        ForEach(model.memories) { m in memoryCard(m) }
                    }
                }

                section("Notes", add: { sheet = .note(nil) }) {
                    if model.notes.isEmpty {
                        EmptyCard(title: "Leave a note", detail: "Shared notes are for both of you. “Only me” notes stay yours.")
                    } else {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            ForEach(model.notes) { n in
                                Button { sheet = .note(n) } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(n.body).font(.subheadline.weight(.bold)).lineLimit(5).multilineTextAlignment(.leading)
                                        Spacer(minLength: 0)
                                        Label(n.visibility == "me" ? "Only me" : (n.createdBy == store.uid ? "You" : store.ownerName(store.partnerDevice)),
                                              systemImage: n.visibility == "me" ? "lock.fill" : "person.2.fill")
                                            .font(.caption2.weight(.heavy)).opacity(0.6)
                                    }
                                    .foregroundStyle(Color(hex: 0x2A2233))
                                    .padding(14).frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
                                    .background(noteColor(n.color), in: UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 20, bottomTrailingRadius: 20, topTrailingRadius: 20))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(18)
        }
        .background(Theme.milk.ignoresSafeArea())
        .navigationTitle("Our space")
        .task { await model.load(force: false) }
        .refreshable { await model.load(); await store.refresh() }
        .sheet(item: $sheet) { s in
            switch s {
            case .dates: DatesSheet()
            case .special: SimpleDateSheet(countdown: false) { await model.load() }
            case .countdown: SimpleDateSheet(countdown: true) { await model.load() }
            case .memory: MemorySheet { await model.load() }
            case .note(let n): NoteSheet(note: n) { await model.load() }
            }
        }
        .confirmationDialog("Delete this?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                guard let d = toDelete else { return }
                Task {
                    do {
                        try await Supabase.delete(d.table, where: [("id", "eq.\(d.id)")])
                        if let p = d.photo { await Supabase.removePhoto(p) }
                        await model.load()
                        store.show("Deleted.")
                    } catch { store.show("Could not delete. Only the person who wrote a private note can delete it.", warning: true) }
                }
            }
        } message: { Text("It will be gone for both of you.") }
    }

    // MARK: Pieces

    @ViewBuilder private func hero(today: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let start = store.couple?.relationshipStart {
                Text("Together since \(DateMath.pretty(start))").font(.subheadline.weight(.bold)).foregroundStyle(Theme.ink2)
                Text("\(DateMath.dayNumber(start: start, today: today).formatted()) days").font(.system(size: 40, weight: .black, design: .rounded))
                if let base = store.couple?.anniversaryBase, let a = DateMath.nextYearly(base, today: today) {
                    Text(a.days == 0 ? "Happy \(DateMath.ordinal(a.years)) anniversary, you two."
                         : "\(a.days) \(a.days == 1 ? "day" : "days") until your \(a.years > 0 ? DateMath.ordinal(a.years) + " " : "")anniversary on \(DateMath.pretty(a.date, style: .medium)).")
                        .font(.subheadline).foregroundStyle(Theme.ink2)
                }
            } else {
                Text("Our space").font(.system(size: 30, weight: .black, design: .rounded))
                Text("Start with the day you got together. Everything here is private to the two of you.").foregroundStyle(Theme.ink2)
            }
            Button { sheet = .dates } label: {
                Label(store.couple?.relationshipStart == nil ? "Add our dates" : "Edit our dates", systemImage: "calendar")
                    .font(.subheadline.weight(.heavy)).padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Theme.surface, in: Capsule())
            }
            .padding(.top, 6)
        }
        .padding(22).frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [Theme.wash(store.color), Theme.wash(store.partnerColor)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 30, style: .continuous))
    }

    @ViewBuilder private func section<Content: View>(_ title: String, add: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionTitle(text: title)
                Button(action: add) { Image(systemName: "plus.circle.fill").font(.title3) }.accessibilityLabel("Add to \(title)")
            }
            content()
        }
    }

    private func memoryCard(_ m: Memory) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let path = m.photoPath, let url = model.photoURLs[path] {
                AsyncImage(url: url) { img in img.resizable().scaledToFill() } placeholder: { Theme.mist }
                    .frame(maxWidth: .infinity).frame(height: 220).clipped()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(m.happenedOn.map { DateMath.pretty($0) } ?? "Some day").font(.caption.weight(.bold)).foregroundStyle(Theme.ink2)
                Text(m.title).font(.headline.weight(.black))
                if let body = m.body, !body.isEmpty { Text(body).font(.subheadline).foregroundStyle(Theme.ink2) }
                HStack {
                    Spacer()
                    Button {
                        Task {
                            try? await Supabase.update("memories", where: [("id", "eq.\(m.id)")], ["favorite": !(m.favorite ?? false)])
                            await model.load()
                        }
                    } label: { Image(systemName: (m.favorite ?? false) ? "star.fill" : "star").foregroundStyle(.yellow) }
                    Button(role: .destructive) { toDelete = ("memories", m.id, m.photoPath) } label: { Image(systemName: "trash") }
                }
            }
            .padding(14)
        }
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.mist))
    }

    private func countdownText(_ target: String) -> String {
        guard let t = PDate.parse(target) else { return "—" }
        let s = t.timeIntervalSince(store.now)
        if s <= 0 { return "It’s time" }
        let d = Int(s / 86_400), h = Int(s.truncatingRemainder(dividingBy: 86_400) / 3600)
        return d > 0 ? "\(d)d \(h)h" : "\(h)h \(Int(s.truncatingRemainder(dividingBy: 3600) / 60))m"
    }

    private func noteColor(_ c: String) -> Color {
        switch c {
        case "blue": return Color(hex: 0xD6E7FC)
        case "cream": return Color(hex: 0xFFF1CF)
        case "mint": return Color(hex: 0xD3F2E2)
        case "lilac": return Color(hex: 0xE7DDFB)
        default: return Color(hex: 0xFFD9E7)
        }
    }
}

// MARK: - Sheets

struct DatesSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var start: Date?
    @State private var anniversary: Date?
    @State private var pink: Date?
    @State private var blue: Date?
    @State private var timezone = "Asia/Dhaka"
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                OptionalDateRow(title: "The day you got together", date: $start)
                OptionalDateRow(title: "Anniversary (if different)", date: $anniversary)
                OptionalDateRow(title: "\(store.ownerName(PandaDevice.pink.id))’s birthday", date: $pink)
                OptionalDateRow(title: "\(store.ownerName(PandaDevice.blue.id))’s birthday", date: $blue)
                Picker("Time zone for reminders", selection: $timezone) {
                    ForEach(TimeZones.all, id: \.0) { Text($0.0).tag($0.0) }
                }
            }
            .navigationTitle("Our dates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        busy = true
                        Task {
                            let v: (Date?) -> Any = { d in
                                if let d { return DateMath.string(d) }
                                return NSNull()
                            }
                            if await store.saveCouple(["relationship_start": v(start), "anniversary": v(anniversary),
                                                       "pink_birthday": v(pink), "blue_birthday": v(blue), "timezone": timezone]) {
                                store.show("Dates saved. Your Pandas pick them up within a minute.")
                                dismiss()
                            }
                            busy = false
                        }
                    }
                    .disabled(busy)
                }
            }
            .onAppear {
                let c = store.couple
                start = DateMath.date(c?.relationshipStart); anniversary = DateMath.date(c?.anniversary)
                pink = DateMath.date(c?.pinkBirthday); blue = DateMath.date(c?.blueBirthday)
                timezone = c?.tz ?? "Asia/Dhaka"
            }
        }
    }
}

/// A date that can be left empty. Dates are UTC calendar days, like the database.
struct OptionalDateRow: View {
    let title: String
    @Binding var date: Date?
    var body: some View {
        Toggle(title, isOn: Binding(get: { date != nil }, set: { date = $0 ? (date ?? DateMath.date(DateMath.today(in: "UTC"))) : nil }))
        if date != nil {
            DatePicker(title, selection: Binding(get: { date ?? Date() }, set: { date = $0 }), displayedComponents: .date)
                .environment(\.timeZone, TimeZone(identifier: "UTC")!)
                .labelsHidden()
        }
    }
}

struct SimpleDateSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let countdown: Bool
    let onSaved: () async -> Void
    @State private var title = ""
    @State private var date = Date()
    @State private var emoji = ""
    @State private var yearly = true

    init(countdown: Bool, onSaved: @escaping () async -> Void) { self.countdown = countdown; self.onSaved = onSaved }

    var body: some View {
        NavigationStack {
            Form {
                TextField(countdown ? "Next time we meet" : "First date", text: $title)
                DatePicker(countdown ? "When" : "Date", selection: $date, displayedComponents: countdown ? [.date, .hourAndMinute] : [.date])
                TextField("Emoji (optional)", text: $emoji)
                if !countdown { Toggle("Every year", isOn: $yearly) }
            }
            .navigationTitle(countdown ? "New countdown" : "New special date")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            let t = title.trimmingCharacters(in: .whitespaces)
                            guard !t.isEmpty else { store.show("Add a name first.", warning: true); return }
                            let e: Any = emoji.isEmpty ? NSNull() : String(emoji.prefix(4))
                            do {
                                if countdown {
                                    try await Supabase.insert("countdowns", ["title": t, "target": PDate.iso(date), "emoji": e])
                                } else {
                                    let cal = Calendar.current.dateComponents([.year, .month, .day], from: date)
                                    let day = String(format: "%04d-%02d-%02d", cal.year ?? 2000, cal.month ?? 1, cal.day ?? 1)
                                    try await Supabase.insert("special_dates", ["title": t, "date": day, "yearly": yearly, "emoji": e])
                                }
                                await onSaved()
                                dismiss()
                            } catch { store.show("Could not save. Check the fields and try again.", warning: true) }
                        }
                    }
                }
            }
        }
    }
}

struct MemorySheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let onSaved: () async -> Void
    @State private var title = ""
    @State private var text = ""
    @State private var hasDate = true
    @State private var day = Date()
    @State private var item: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var busy = false

    init(onSaved: @escaping () async -> Void) { self.onSaved = onSaved }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $title)
                Toggle("Date", isOn: $hasDate)
                if hasDate { DatePicker("When", selection: $day, displayedComponents: .date) }
                TextField("A few words", text: $text, axis: .vertical).lineLimit(3...8)
                Section {
                    PhotosPicker(selection: $item, matching: .images) {
                        Label(image == nil ? "Add a photo" : "Change photo", systemImage: "photo")
                    }
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 220).clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                } footer: { Text("Resized on your iPhone before upload. Private to you two.") }
            }
            .navigationTitle("New memory")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: item) { _, newItem in
                Task {
                    if let data = try? await newItem?.loadTransferable(type: Data.self), let img = UIImage(data: data) { image = img }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "Saving…" : "Save") { Task { await save() } }.disabled(busy)
                }
            }
        }
    }

    private func save() async {
        let t = title.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, let uid = store.uid else { store.show("Give the memory a title.", warning: true); return }
        busy = true
        defer { busy = false }
        var row: [String: Any] = ["title": t, "body": text.isEmpty ? NSNull() : text, "favorite": image != nil]
        if hasDate {
            let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
            row["happened_on"] = String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1)
        }
        do {
            if let image, let jpeg = Self.compress(image) {
                let path = "\(uid)/\(UUID().uuidString.lowercased()).jpg"
                try await Supabase.upload(path: path, data: jpeg)
                row["photo_path"] = path
            }
            try await Supabase.insert("memories", row)
            await onSaved()
            dismiss()
        } catch { store.show("Could not save the memory.", warning: true) }
    }

    /// Longest side 1600 px, JPEG 0.8 (~300 KB) to stay well inside the free storage tier.
    static func compress(_ image: UIImage) -> Data? {
        let maxSide: CGFloat = 1600
        let size = image.size
        let k = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: size.width * k, height: size.height * k)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
        return resized.jpegData(compressionQuality: 0.8)
    }
}

struct NoteSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let note: Note?
    let onSaved: () async -> Void
    @State private var text = ""
    @State private var visibility = "shared"
    @State private var color = "pink"
    private let colors = ["pink", "blue", "cream", "mint", "lilac"]

    init(note: Note?, onSaved: @escaping () async -> Void) { self.note = note; self.onSaved = onSaved }

    var body: some View {
        let mine = note == nil || note?.createdBy == store.uid
        NavigationStack {
            Form {
                TextField("Note", text: $text, axis: .vertical).lineLimit(4...12)
                if mine {
                    Picker("Who can see it", selection: $visibility) {
                        Text("Both of us").tag("shared")
                        Text("Only me").tag("me")
                    }
                    .pickerStyle(.segmented)
                }
                Picker("Colour", selection: $color) { ForEach(colors, id: \.self) { Text($0.capitalized).tag($0) } }
                if let note, mine {
                    Button("Delete note", role: .destructive) {
                        Task {
                            try? await Supabase.delete("notes", where: [("id", "eq.\(note.id)")])
                            await onSaved(); dismiss()
                        }
                    }
                }
            }
            .navigationTitle(note == nil ? "New note" : "Note")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                text = note?.body ?? ""
                visibility = note?.visibility ?? "shared"
                color = note?.color ?? (store.color == "blue" ? "blue" : "pink")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !body.isEmpty else { return }
                            var row: [String: Any] = ["body": body, "color": color]
                            if mine { row["visibility"] = visibility }
                            do {
                                if let note { try await Supabase.update("notes", where: [("id", "eq.\(note.id)")], row) }
                                else { try await Supabase.insert("notes", row) }
                                await onSaved(); dismiss()
                            } catch { store.show("Could not save the note.", warning: true) }
                        }
                    }
                }
            }
        }
    }
}

enum TimeZones {
    static let all: [(String, String)] = [
        ("Asia/Dhaka", "<+06>-6"), ("Asia/Kolkata", "IST-5:30"), ("Asia/Kathmandu", "<+0545>-5:45"), ("Asia/Dubai", "<+04>-4"),
        ("Asia/Riyadh", "<+03>-3"), ("Asia/Singapore", "<+08>-8"), ("Asia/Kuala_Lumpur", "<+08>-8"), ("Asia/Tokyo", "JST-9"),
        ("Australia/Sydney", "AEST-10AEDT,M10.1.0,M4.1.0/3"), ("Europe/London", "GMT0BST,M3.5.0/1,M10.5.0"),
        ("Europe/Berlin", "CET-1CEST,M3.5.0,M10.5.0/3"), ("America/New_York", "EST5EDT,M3.2.0,M11.1.0"),
        ("America/Toronto", "EST5EDT,M3.2.0,M11.1.0"), ("America/Chicago", "CST6CDT,M3.2.0,M11.1.0"),
        ("America/Los_Angeles", "PST8PDT,M3.2.0,M11.1.0"), ("UTC", "UTC0"),
    ]
}
