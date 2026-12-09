import SwiftUI
import UIKit

struct MessagesView: View {
    @EnvironmentObject var store: AppStore
    @State private var favoritesOnly = false
    @State private var text = ""
    @State private var showTray = false
    @State private var confirmClear = false
    @FocusState private var typing: Bool

    private var rows: [Message] {
        let all = store.messages.sorted { $0.created < $1.created }
        return favoritesOnly ? all.filter { store.favorites.contains($0.id) } : all
    }
    private var pending: [OutboxItem] { store.outbox.filter { o in !store.messages.contains { $0.id == o.id } } }
    private var clean: String { Expressions.normalize(text) }
    private var asciiOK: Bool { clean.unicodeScalars.allSatisfy { $0.value >= 32 && $0.value <= 126 } }
    private var canSend: Bool { !clean.isEmpty && clean.count <= Expressions.textMax && asciiOK }

    var body: some View {
        let theirs = store.partnerDevice
        let partner = store.ownerName(theirs)
        let unreadIds = store.incomingUnread.map(\.id)
        let waiting = store.messages.filter { $0.senderDevice == store.myDevice && $0.isQueued && $0.deliveredAt == nil }.count
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 8) {
                    if store.offline {
                        Label("You’re offline. Showing saved messages; new ones send when you reconnect.", systemImage: "wifi.slash")
                            .font(.footnote.weight(.semibold)).foregroundStyle(Theme.warn)
                            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.warn.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                    }
                    if !store.online(theirs) && waiting > 0 {
                        Label("\(waiting == 1 ? "One message is" : "\(waiting) messages are") saved and will appear when \(partner)’s Panda reconnects.",
                              systemImage: "clock")
                            .font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink2)
                            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.mist.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
                    }
                    if rows.isEmpty && pending.isEmpty {
                        EmptyCard(title: favoritesOnly ? "No favorites yet" : "Say hello",
                                  detail: favoritesOnly ? "Long-press any message and choose Favorite." : "Send a little something below, or tap your Panda.")
                            .padding(.top, 40)
                    }
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, m in
                        if index == 0 || !Calendar.current.isDate(m.created, inSameDayAs: rows[index - 1].created) {
                            Text(dayLabel(m.created)).font(.caption.weight(.heavy)).foregroundStyle(Theme.ink2).padding(.top, 10)
                        }
                        MessageBubble(message: m, mine: m.senderDevice == store.myDevice, favorite: store.favorites.contains(m.id), partnerName: partner)
                            .id(m.id)
                    }
                    ForEach(favoritesOnly ? [] : pending) { item in
                        PendingBubble(item: item)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 14).padding(.top, 8)
            }
            .background(Theme.milk.ignoresSafeArea())
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
            // The newest id, not the count: the list is capped at 200, so the count stops changing.
            .onChange(of: rows.last?.id) { _, _ in withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
            .onChange(of: store.outbox.count) { _, _ in withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
            .onChange(of: typing) { _, focused in
                if focused { withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } }
            }
            .refreshable { await store.refresh() }
            .safeAreaInset(edge: .bottom) { composer(partner: partner) }
        }
        .navigationTitle(partner)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(partner).font(.headline.weight(.heavy))
                    PresenceLabel(online: store.online(theirs), lastSeen: store.status[theirs]?.lastSeen, now: store.now)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Toggle(isOn: $favoritesOnly) { Label("Favorites only", systemImage: "star") }
                    if !unreadIds.isEmpty {
                        Button { Task { await store.markRead(unreadIds) } } label: { Label("Mark \(unreadIds.count) as seen", systemImage: "checkmark.circle") }
                    }
                    Button(role: .destructive) { confirmClear = true } label: { Label("Clear chat history", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .confirmationDialog("Clear chat history?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear chat", role: .destructive) { Task { await store.clearHistory() } }
        } message: {
            Text("Messages disappear from your account only. \(partner)’s history and the Pandas are not affected.")
        }
        .sheet(isPresented: $showTray) {
            ExpressionTray(partnerProto: store.proto(theirs)) { code in
                showTray = false
                Task { await store.send(code) }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func composer(partner: String) -> some View {
        HStack(spacing: 8) {
            Button { showTray = true } label: {
                Image(systemName: "face.smiling").font(.title2).foregroundStyle(store.accent).frame(width: 40, height: 40)
            }
            .accessibilityLabel("Choose an expression")
            ZStack(alignment: .trailing) {
                TextField("Message \(partner)’s Panda", text: $text)
                    .focused($typing)
                    .submitLabel(.send)
                    .onSubmit { submit() }
                    .padding(.vertical, 10).padding(.leading, 4).padding(.trailing, 70)
                if !text.isEmpty {
                    Text(asciiOK ? "\(clean.count)/\(Expressions.textMax)" : "English letters only")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(asciiOK && clean.count <= Expressions.textMax ? Theme.ink2 : .red)
                }
            }
            Button(action: submit) {
                Image(systemName: "paperplane.fill").font(.headline).foregroundStyle(.white)
                    .frame(width: 42, height: 42).background(canSend ? store.accent : Theme.ink2.opacity(0.3), in: Circle())
            }
            .disabled(!canSend)
            .accessibilityLabel("Send")
        }
        .padding(6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .padding(.horizontal, 10).padding(.bottom, 6)
    }

    private func submit() {
        guard canSend else { return }
        let payload = "TEXT:" + clean
        text = ""
        Task { await store.send(payload) }
    }

    private func dayLabel(_ d: Date) -> String {
        if Calendar.current.isDateInToday(d) { return "Today" }
        if Calendar.current.isDateInYesterday(d) { return "Yesterday" }
        return d.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

struct MessageBubble: View {
    @EnvironmentObject var store: AppStore
    let message: Message
    let mine: Bool
    let favorite: Bool
    let partnerName: String

    var body: some View {
        let isText = Expressions.isText(message.payload)
        HStack {
            if mine { Spacer(minLength: 50) }
            HStack(spacing: 10) {
                if !isText {
                    LcdFace(code: message.payload, color: PandaDevice.find(message.senderDevice).color, animated: false)
                        .frame(width: 52).clipShape(RoundedRectangle(cornerRadius: 10))
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .top) {
                        Text(Expressions.label(message.payload)).font(.body.weight(.semibold))
                        if favorite { Image(systemName: "star.fill").font(.caption).foregroundStyle(.yellow) }
                    }
                    HStack(spacing: 6) {
                        Text(message.created, style: .time)
                        receipt
                    }
                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.ink2)
                }
            }
            .padding(.vertical, 10).padding(.horizontal, isText ? 14 : 8)
            .background(mine ? Theme.wash(store.color) : Theme.surface,
                        in: UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: mine ? 20 : 6,
                                                   bottomTrailingRadius: mine ? 6 : 20, topTrailingRadius: 20, style: .continuous))
            .overlay(mine ? nil : UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 6, bottomTrailingRadius: 20,
                                                         topTrailingRadius: 20, style: .continuous).stroke(Theme.mist))
            .contextMenu {
                Button { Task { await store.toggleFavorite(message.id) } } label: {
                    Label(favorite ? "Remove favorite" : "Favorite", systemImage: favorite ? "star.slash" : "star")
                }
                if isText {
                    Button { UIPasteboard.general.string = Expressions.label(message.payload) } label: { Label("Copy", systemImage: "doc.on.doc") }
                }
            }
            if !mine { Spacer(minLength: 50) }
        }
    }

    @ViewBuilder private var receipt: some View {
        if mine {
            if !message.isQueued {
                Label("Saved", systemImage: "checkmark")
            } else if message.readAt != nil {
                Label("Seen", systemImage: "checkmark.circle.fill").foregroundStyle(store.accent)
            } else if message.deliveredAt != nil {
                Label("Delivered", systemImage: "checkmark.circle")
            } else {
                Label("Sent", systemImage: "checkmark")
            }
        } else if message.isQueued && message.readAt == nil {
            Text("On your Panda")
        }
    }
}

struct PendingBubble: View {
    @EnvironmentObject var store: AppStore
    let item: OutboxItem
    var body: some View {
        HStack {
            Spacer(minLength: 50)
            VStack(alignment: .trailing, spacing: 4) {
                Text(Expressions.label(item.payload)).font(.body.weight(.semibold))
                if item.state == "sending" {
                    Label("Sending…", systemImage: "clock").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink2)
                } else if item.state == "sent" {
                    Label("Sent", systemImage: "checkmark").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink2)
                } else {
                    Text("Not sent\(item.error.map { ": \($0)" } ?? "")").font(.caption.weight(.semibold)).foregroundStyle(.red)
                        .multilineTextAlignment(.trailing)
                    HStack {
                        Button("Retry") { store.retry(item.id) }
                        Button("Discard", role: .destructive) { store.discard(item.id) }
                    }
                    .font(.caption.weight(.heavy))
                }
            }
            .padding(12)
            .background(item.state == "failed" ? Color.red.opacity(0.08) : Theme.wash(store.color), in: RoundedRectangle(cornerRadius: 18))
            .opacity(item.state == "sending" ? 0.75 : 1)
        }
    }
}

struct ExpressionTray: View {
    let partnerProto: Int
    let onPick: (String) -> Void
    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    init(partnerProto: Int, onPick: @escaping (String) -> Void) { self.partnerProto = partnerProto; self.onPick = onPick }
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(Expressions.all) { r in
                        Button { onPick(r.code) } label: {
                            HStack { Text(r.emoji).font(.title2); Text(r.label).font(.subheadline.weight(.heavy)); Spacer() }
                                .padding(12)
                                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
                                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.mist))
                        }
                        .buttonStyle(.plain)
                        .disabled(r.proto > partnerProto)
                        .opacity(r.proto > partnerProto ? 0.4 : 1)
                    }
                }
                .padding()
                if partnerProto < 6 {  // only if a Panda ever reports an older firmware again
                    Text("Greyed-out expressions appear after your partner’s Panda gets the v6 firmware.")
                        .font(.footnote).foregroundStyle(Theme.ink2).padding(.horizontal)
                }
            }
            .navigationTitle("Send an expression")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
