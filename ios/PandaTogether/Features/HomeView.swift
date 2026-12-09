import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: AppStore
    @State private var sentCode: String?
    private let quick = ["LOVE", "MISS", "HUG", "KISS", "THINKING", "MORNING", "NIGHT", "TAKECARE"]

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: store.now)
        return h < 5 ? "Still up" : h < 12 ? "Good morning" : h < 17 ? "Good afternoon" : h < 22 ? "Good evening" : "Good night"
    }

    private func screen(_ m: Message?) -> String {
        guard let m else { return "idle" }
        return Expressions.isText(m.payload) ? "TEXT" : m.payload
    }

    var body: some View {
        let mine = store.myDevice, theirs = store.partnerDevice
        let partner = store.ownerName(theirs)
        let unread = store.incomingUnread
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(greeting), \(store.me?.displayName ?? "")").font(.subheadline.weight(.bold)).foregroundStyle(Theme.ink2)
                    Text(unread.isEmpty ? "Your Pandas" : "\(partner) is waiting for you")
                        .font(.system(size: 30, weight: .black, design: .rounded))
                    if store.offline {
                        Label("Offline. Showing what was saved\(store.lastSynced.map { " " + $0.formatted(.relative(presentation: .named)) } ?? "").",
                              systemImage: "wifi.slash")
                            .font(.footnote.weight(.semibold)).foregroundStyle(Theme.warn).padding(.top, 4)
                    }
                }

                // Both Pandas, showing what their real screens show.
                HStack(alignment: .top) {
                    pandaColumn(id: mine, code: screen(unread.first), color: store.color, title: "Your Panda")
                    pandaColumn(id: theirs, code: screen(store.outgoingUnread.first), color: store.partnerColor, title: "\(partner)’s Panda")
                }
                .padding(.vertical, 22).padding(.horizontal, 8)
                .background(
                    LinearGradient(colors: [Theme.wash(store.color), Theme.surface, Theme.wash(store.partnerColor)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 30, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(Theme.mist))

                if let first = unread.first {
                    Button { store.tab = .messages } label: {
                        HStack(spacing: 14) {
                            Text(Expressions.emoji(first.payload)).font(.largeTitle)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(unread.count == 1 ? "New from \(partner)" : "\(unread.count) new from \(partner)").font(.headline)
                                Text("“\(Expressions.label(first.payload))” is on your Panda. Tap the Panda to say seen.")
                                    .font(.subheadline).foregroundStyle(Theme.ink2)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").foregroundStyle(Theme.ink2)
                        }
                        .padding(16)
                        .background(Theme.wash(store.color), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(text: "Send to \(partner)")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(quick, id: \.self) { code in
                                let r = Expressions.find(code)!
                                let locked = r.proto > store.proto(theirs)
                                Button {
                                    guard sentCode == nil else { return }   // one send per tap
                                    sentCode = code
                                    Task {
                                        if await store.send(code) { store.show("\(r.label) is on its way to \(partner)’s Panda.") }
                                        try? await Task.sleep(nanoseconds: 600_000_000)
                                        sentCode = nil
                                    }
                                } label: {
                                    HStack(spacing: 6) { Text(r.emoji).font(.title3); Text(r.label).font(.subheadline.weight(.heavy)) }
                                        .padding(.horizontal, 14).padding(.vertical, 9)
                                        .background(sentCode == code ? Theme.wash(store.color) : Theme.surface, in: Capsule())
                                        .overlay(Capsule().stroke(sentCode == code ? store.accent : Theme.mist, lineWidth: 1.5))
                                        .scaleEffect(sentCode == code ? 0.94 : 1)
                                }
                                .buttonStyle(.plain)
                                .disabled(locked)
                                .opacity(locked ? 0.45 : 1)
                                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: sentCode)
                            }
                        }
                        .padding(.horizontal, 2)
                    }
                    Button("All 20 expressions") { store.tab = .expressions }.font(.subheadline.weight(.heavy))
                }

                TogetherCard()
                if let days = SigningInfo.daysLeft, days <= 2 {
                    Label("The free app signature ends in \(days == 0 ? "less than a day" : "\(days) days"). Run the app from Xcode again to renew it.",
                          systemImage: "exclamationmark.arrow.circlepath")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.warn)
                        .card()
                }
            }
            .padding(.horizontal, 18).padding(.bottom, 24)
        }
        .background(Theme.milk.ignoresSafeArea())
        .refreshable { await store.refresh() }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func pandaColumn(id: String, code: String, color: String, title: String) -> some View {
        let on = store.online(id)
        let s = store.settings[id] ?? PandaSettings()
        let idle = IdleInfo(mode: s.idle, clock24: s.clock24, tz: s.tz,
                            start: store.couple?.relationshipStart, anniversary: store.couple?.anniversaryBase)
        return VStack(spacing: 6) {
            PandaHead(code: on ? code : "sleep", color: color, size: 124, online: on, idle: idle)
            Text(title).font(.subheadline.weight(.heavy)).padding(.top, 8)
            PresenceLabel(online: on, lastSeen: store.status[id]?.lastSeen, now: store.now)
            if on { Text(DisplayModeOption.title(s.idle)).font(.caption2.weight(.semibold)).foregroundStyle(Theme.ink2) }
        }
        .frame(maxWidth: .infinity)
    }
}

struct TogetherCard: View {
    @EnvironmentObject var store: AppStore
    var body: some View {
        let today = DateMath.today(in: store.tz)
        if let start = store.couple?.relationshipStart {
            let anniv = store.couple?.anniversaryBase.flatMap { DateMath.nextYearly($0, today: today) }
            HStack(spacing: 1) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(DateMath.dayNumber(start: start, today: today).formatted())
                        .font(.system(size: 30, weight: .black, design: .rounded)).foregroundStyle(store.accent)
                    Text("days together").font(.subheadline.weight(.bold)).foregroundStyle(Theme.ink2)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(16).background(Theme.surface)
                if let anniv {
                    VStack(alignment: .leading, spacing: 2) {
                        if anniv.days == 0 {
                            Text("Happy \(DateMath.ordinal(anniv.years)) anniversary").font(.headline.weight(.black))
                            Text("Today is your day.").font(.subheadline.weight(.bold)).foregroundStyle(Theme.ink2)
                        } else {
                            Text(anniv.days == 1 ? "Tomorrow" : "\(anniv.days) days").font(.title2.weight(.black))
                            Text("until your \(anniv.years > 0 ? DateMath.ordinal(anniv.years) + " " : "")anniversary")
                                .font(.subheadline.weight(.bold)).foregroundStyle(Theme.ink2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(16).background(Theme.surface)
                }
            }
            .background(Theme.mist)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.mist))
        } else {
            Button { store.tab = .space } label: {
                Text("Add the day you got together to start your counter.").font(.subheadline.weight(.heavy)).foregroundStyle(store.accent).card()
            }
            .buttonStyle(.plain)
        }
    }
}
