import AppIntents
import SwiftUI
import WidgetKit

@main
struct PandaWidgetsBundle: WidgetBundle {
    var body: some Widget {
        PandasWidget()
        TogetherWidget()
    }
}

// MARK: - Timeline

struct PandaEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let signedIn: Bool
}

struct PandaProvider: TimelineProvider {
    func placeholder(in context: Context) -> PandaEntry {
        PandaEntry(date: Date(), snapshot: .placeholder, signedIn: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (PandaEntry) -> Void) {
        completion(PandaEntry(date: Date(), snapshot: WidgetSnapshot.load() ?? .placeholder, signedIn: true))
    }

    /// Fetches fresh data with the shared Keychain session (falls back to the app's last snapshot).
    /// Refreshes about every 15 minutes; the app also reloads widgets whenever something changes.
    func getTimeline(in context: Context, completion: @escaping (Timeline<PandaEntry>) -> Void) {
        Task {
            var snap = WidgetSnapshot.load()
            var signedIn = true
            do {
                let fresh = try await SnapshotLoader.fetch()
                fresh.save()
                snap = fresh
            } catch let error as PandaError {
                if case .signedOut = error { signedIn = false }
            } catch {}
            let shown = snap ?? .placeholder
            let ok = signedIn && snap != nil
            var entries = [PandaEntry(date: Date(), snapshot: shown, signedIn: ok)]
            // A second entry flips a Panda to "offline" on time if its heartbeat stops.
            if ok, let flip = shown.nextOfflineFlip { entries.append(PandaEntry(date: flip, snapshot: shown, signedIn: ok)) }
            completion(Timeline(entries: entries, policy: .after(Date().addingTimeInterval(15 * 60))))
        }
    }
}

// MARK: - Pandas widget (status, unread, quick send)

struct PandasWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PandasWidget", provider: PandaProvider()) { entry in
            PandasWidgetView(entry: entry)
                .containerBackground(for: .widget) { Theme.milk }
                .widgetURL(URL(string: "pandatogether://messages"))
        }
        .configurationDisplayName("Our Pandas")
        .description("Both Pandas, who’s online, and quick hearts.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct PandasWidgetView: View {
    let entry: PandaEntry
    @Environment(\.widgetFamily) private var family

    init(entry: PandaEntry) { self.entry = entry }

    var body: some View {
        let s = entry.snapshot
        let partnerOn = s.partnerIsOnline(at: entry.date)
        let myOn = s.myIsOnline(at: entry.date)
        if !entry.signedIn {
            VStack(spacing: 6) {
                LcdFace(code: "sleep", color: "pink", animated: false).frame(width: 56).clipShape(RoundedRectangle(cornerRadius: 12))
                Text("Open PandaTogether to sign in").font(.caption.weight(.bold)).multilineTextAlignment(.center)
            }
        } else if family == .systemSmall {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    mini(code: partnerOn ? s.partnerScreen : "sleep", color: s.partnerColor, size: 54)
                    Spacer(minLength: 0)
                    if s.unread > 0 {
                        Text("\(s.unread)").font(.caption.weight(.black)).foregroundStyle(.white)
                            .frame(minWidth: 22, minHeight: 22).background(Theme.accent(s.myColor), in: Circle())
                    }
                }
                Text("\(s.partnerName)’s Panda").font(.caption.weight(.heavy)).lineLimit(1)
                presence(partnerOn)
                Text(s.unread > 0 ? "\(Expressions.emoji(s.oldestUnread ?? "")) new for you" : "Nothing waiting")
                    .font(.caption2.weight(.semibold)).foregroundStyle(Theme.ink2).lineLimit(1)
            }
        } else {
            HStack(spacing: 14) {
                VStack(spacing: 4) {
                    HStack(spacing: 6) {
                        mini(code: myOn ? (s.oldestUnread.map { Expressions.isText($0) ? "TEXT" : $0 } ?? "idle") : "sleep", color: s.myColor, size: 52)
                        mini(code: partnerOn ? s.partnerScreen : "sleep", color: s.partnerColor, size: 52)
                    }
                    Text(s.unread > 0 ? "\(s.unread) new for you" : "All caught up").font(.caption.weight(.heavy))
                    presence(partnerOn, name: s.partnerName)
                }
                VStack(spacing: 6) {
                    ForEach([PandaExpression.love, .miss, .hug], id: \.self) { e in
                        Button(intent: SendExpressionIntent(expression: e)) {
                            HStack {
                                Text(Expressions.find(e.rawValue)?.emoji ?? "💌")
                                Text(Expressions.find(e.rawValue)?.label ?? "").font(.caption.weight(.heavy)).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(Theme.accent(s.myColor))
                    }
                }
            }
        }
    }

    private func mini(code: String, color: String, size: CGFloat) -> some View {
        LcdFace(code: code, color: color, animated: false)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous))
    }

    private func presence(_ online: Bool, name: String? = nil) -> some View {
        HStack(spacing: 4) {
            Circle().fill(online ? Theme.ok : Theme.ink2.opacity(0.5)).frame(width: 7, height: 7)
            Text(name.map { "\($0)’s Panda \(online ? "online" : "offline")" } ?? (online ? "Online" : "Offline"))
                .font(.caption2.weight(.bold)).foregroundStyle(online ? Theme.ok : Theme.ink2).lineLimit(1)
        }
    }
}

// MARK: - Together widget (days together + anniversary), Home and Lock Screen

struct TogetherWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TogetherWidget", provider: PandaProvider()) { entry in
            TogetherWidgetView(entry: entry)
                .containerBackground(for: .widget) { Theme.milk }
                .widgetURL(URL(string: "pandatogether://space"))
        }
        .configurationDisplayName("Together")
        .description("Days together and your anniversary countdown.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct TogetherWidgetView: View {
    let entry: PandaEntry
    @Environment(\.widgetFamily) private var family

    init(entry: PandaEntry) { self.entry = entry }

    var body: some View {
        let s = entry.snapshot
        let days = s.daysTogether
        let anniv = s.anniversary
        switch family {
        case .accessoryInline:
            Text(days.map { "♥ Day \($0.formatted()) together" } ?? "♥ PandaTogether")
        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: "heart.fill").font(.caption)
                Text(anniv.map { "\($0.days)" } ?? "–").font(.title3.weight(.black))
                Text("days").font(.system(size: 9, weight: .bold))
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(days.map { "Day \($0.formatted())" } ?? "Add your dates").font(.headline.weight(.black))
                Text("together").font(.caption)
                if let anniv { Text(anniv.days == 0 ? "Happy anniversary!" : "\(anniv.days) days to anniversary").font(.caption2) }
            }
        default:
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "heart.fill").foregroundStyle(Theme.accent(s.myColor))
                Spacer(minLength: 0)
                if let days {
                    Text(days.formatted()).font(.system(size: 30, weight: .black, design: .rounded)).foregroundStyle(Theme.accent(s.myColor))
                        .minimumScaleFactor(0.6).lineLimit(1)
                    Text("days together").font(.caption.weight(.bold)).foregroundStyle(Theme.ink2)
                } else {
                    Text("Add the day you got together in the app.").font(.caption.weight(.bold))
                }
                if let anniv {
                    Text(anniv.days == 0 ? "Happy \(DateMath.ordinal(anniv.years)) anniversary 💞" : "\(anniv.days) days to your \(DateMath.ordinal(anniv.years))")
                        .font(.caption2.weight(.heavy)).foregroundStyle(Theme.ink)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
