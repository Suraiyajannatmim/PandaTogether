import SwiftUI

struct ExpressionsView: View {
    @EnvironmentObject var store: AppStore
    @State private var picked: Reaction?
    private let columns = [GridItem(.adaptive(minimum: 98), spacing: 12)]

    var body: some View {
        let theirs = store.partnerDevice
        let partner = store.ownerName(theirs)
        let gestures = (store.settings[store.myDevice] ?? PandaSettings()).gestures
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Each one plays its own animation on \(partner)’s Panda until they tap it.")
                    .font(.subheadline).foregroundStyle(Theme.ink2)
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(Expressions.all) { r in
                        let locked = r.proto > store.proto(theirs)
                        Button { picked = r } label: {
                            VStack(spacing: 7) {
                                LcdFace(code: r.code, color: store.partnerColor, animated: false)
                                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                                    .shadow(color: .black.opacity(0.25), radius: 6, y: 4)
                                Text(r.label).font(.caption.weight(.heavy)).multilineTextAlignment(.center).lineLimit(2)
                            }
                        }
                        .buttonStyle(.plain)
                        .opacity(locked ? 0.45 : 1)
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(text: "Touch shortcuts on your Panda")
                    ForEach([("tap1", "Single tap"), ("tap2", "Double tap"), ("tap3", "Triple tap"), ("hold", "Hold 2–3 seconds")], id: \.0) { key, label in
                        HStack {
                            Text(label).foregroundStyle(Theme.ink2)
                            Spacer()
                            Text(gestures[key] == "NONE" ? "Nothing" : (Expressions.find(gestures[key] ?? "")?.label ?? "—")).fontWeight(.heavy)
                        }
                        .font(.subheadline)
                    }
                    HStack { Text("Hold 10 seconds").foregroundStyle(Theme.ink2); Spacer(); Text("Wi-Fi setup").fontWeight(.heavy) }.font(.subheadline)
                    Button("Change shortcuts") { store.tab = .settings }.font(.subheadline.weight(.heavy))
                }
                .card()
            }
            .padding(18)
        }
        .background(Theme.milk.ignoresSafeArea())
        .navigationTitle("Expressions")
        .sheet(item: $picked) { r in
            ExpressionSheet(reaction: r, partner: partner, locked: r.proto > store.proto(theirs))
                .presentationDetents([.medium, .large])
        }
    }
}

struct ExpressionSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let reaction: Reaction
    let partner: String
    let locked: Bool
    @State private var busy = false

    init(reaction: Reaction, partner: String, locked: Bool) {
        self.reaction = reaction; self.partner = partner; self.locked = locked
    }

    var body: some View {
        VStack(spacing: 18) {
            Text(reaction.label).font(.title2.weight(.black)).padding(.top, 24)
            LcdFace(code: reaction.code, color: store.partnerColor, animated: true)
                .frame(width: 220).clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            Text(locked ? "\(partner)’s Panda needs the v6 firmware before it can show this one." : "This is exactly what \(partner)’s screen will show.")
                .font(.subheadline).foregroundStyle(Theme.ink2).multilineTextAlignment(.center).padding(.horizontal)
            Button {
                busy = true
                Task {
                    if await store.send(reaction.code) { store.show("\(reaction.label) sent to \(partner)’s Panda."); dismiss() }
                    busy = false
                }
            } label: {
                Label(busy ? "Sending…" : "Send to \(partner)’s Panda", systemImage: "paperplane.fill")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background(store.accent, in: Capsule()).foregroundStyle(.white)
            }
            .disabled(busy || locked)
            .padding(.horizontal, 24)
            Spacer()
        }
    }
}
