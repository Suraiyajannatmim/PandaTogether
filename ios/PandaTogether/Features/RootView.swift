import SwiftUI

struct RootView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        ZStack {
            switch store.phase {
            case .loading: SplashView()
            case .notConfigured: NotConfiguredView()
            case .signedOut: LoginView()
            case .unlinked: UnlinkedView()
            case .failed: LoadFailedView()
            case .ready: MainTabs()
            }
            if let toast = store.toast {
                VStack {
                    Spacer()
                    Text(toast.text)
                        .font(.subheadline.weight(.bold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18).padding(.vertical, 12)
                        .background(toast.warning ? Theme.warn : Theme.ink, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .foregroundStyle(toast.warning ? Color.white : Theme.milk)
                        .padding(.bottom, 96).padding(.horizontal, 20)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(3)
                .allowsHitTesting(false)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: store.toast)
        .tint(store.accent)
        .preferredColorScheme(store.colorScheme)
    }
}

struct MainTabs: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        TabView(selection: $store.tab) {
            NavigationStack { HomeView() }
                .tabItem { Label("Home", systemImage: "house.fill") }.tag(AppTab.home)
            NavigationStack { MessagesView() }
                .tabItem { Label("Messages", systemImage: "bubble.left.and.bubble.right.fill") }
                .badge(store.incomingUnread.count)
                .tag(AppTab.messages)
            NavigationStack { ExpressionsView() }
                .tabItem { Label("Expressions", systemImage: "face.smiling.inverse") }.tag(AppTab.expressions)
            NavigationStack { SpaceView() }
                .tabItem { Label("Our space", systemImage: "heart.fill") }.tag(AppTab.space)
            NavigationStack { SettingsView() }
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }.tag(AppTab.settings)
        }
    }
}

struct SplashView: View {
    @State private var appear = false
    var body: some View {
        ZStack {
            Theme.milk.ignoresSafeArea()
            VStack(spacing: 18) {
                HStack(spacing: 16) {
                    PandaHead(code: "idle", color: "pink", size: 92)
                    PandaHead(code: "idle", color: "blue", size: 92)
                }
                .scaleEffect(appear ? 1 : 0.9)
                .opacity(appear ? 1 : 0)
                Text("PandaTogether").font(.title2.weight(.black))
            }
        }
        .onAppear { withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) { appear = true } }
    }
}

struct LoginView: View {
    @EnvironmentObject var store: AppStore
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var field: Field?

    enum Field { case email, password }

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                HStack(spacing: 4) {
                    PandaHead(code: "LOVE", color: "pink", size: 112).rotationEffect(.degrees(-6))
                    PandaHead(code: "HAPPY", color: "blue", size: 112).rotationEffect(.degrees(6)).offset(y: 8)
                }
                .padding(.top, 50)
                Text("Two Pandas,\none little line between you.")
                    .font(.system(size: 30, weight: .black, design: .rounded))
                    .multilineTextAlignment(.center)
                VStack(spacing: 14) {
                    TextField("Email", text: $email)
                        .textContentType(.username).keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($field, equals: .email)
                        .onSubmit { field = .password }
                        .padding(14).background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(field == .email ? store.accent : Theme.mist))
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .submitLabel(.go)
                        .focused($field, equals: .password)
                        .onSubmit { Task { await submit() } }
                        .padding(14).background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(field == .password ? store.accent : Theme.mist))
                    if let error {
                        Text(error).font(.subheadline.weight(.semibold)).foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    }
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack(spacing: 8) {
                            if busy { ProgressView().tint(.white) }
                            Text(busy ? "Signing in…" : "Sign in")
                        }
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 15)
                        .background(canSubmit ? Theme.peony : Theme.ink2.opacity(0.35), in: Capsule()).foregroundStyle(.white)
                    }
                    .disabled(!canSubmit)
                    Text("Private app for Mim and Ashraful. You stay signed in on this iPhone until you sign out.")
                        .font(.footnote).foregroundStyle(Theme.ink2).multilineTextAlignment(.center)
                }
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.milk.ignoresSafeArea())
    }

    private var canSubmit: Bool {
        !busy && email.contains("@") && !password.isEmpty
    }

    private func submit() async {
        guard canSubmit else { return }
        busy = true; error = nil
        field = nil
        do { try await store.signIn(email: email, password: password) }
        catch { self.error = error.localizedDescription }
        busy = false
    }
}

/// Signed in, but the first load failed and there is nothing cached to show yet.
struct LoadFailedView: View {
    @EnvironmentObject var store: AppStore
    @State private var busy = false

    var body: some View {
        VStack(spacing: 16) {
            PandaHead(code: "sleep", color: store.color, size: 100, animated: true)
            Text("Can’t reach PandaTogether").font(.title3.weight(.black))
            Text("Check that this iPhone is online. You’re still signed in, and your Pandas keep working on their own.")
                .multilineTextAlignment(.center).foregroundStyle(Theme.ink2)
            Button {
                busy = true
                Task { await store.retryLoading(); busy = false }
            } label: {
                Text(busy ? "Trying…" : "Try again")
                    .font(.headline).padding(.horizontal, 28).padding(.vertical, 13)
                    .background(store.accent, in: Capsule()).foregroundStyle(.white)
            }
            .disabled(busy)
            Button("Sign out") { Task { await store.signOut() } }.font(.subheadline).foregroundStyle(Theme.ink2)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.milk.ignoresSafeArea())
    }
}

struct NotConfiguredView: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "wrench.and.screwdriver.fill").font(.largeTitle)
            Text("Almost there").font(.title2.weight(.black))
                .frame(maxWidth: .infinity)
            Text("Copy Config/Secrets.example.xcconfig to Config/Secrets.xcconfig, fill in your Supabase URL, publishable key and Vercel URL, then build again.")
                .multilineTextAlignment(.center).foregroundStyle(Theme.ink2)
        }
        .padding(30)
    }
}

struct UnlinkedView: View {
    @EnvironmentObject var store: AppStore
    var body: some View {
        VStack(spacing: 14) {
            Text("This account isn’t linked to a Panda").font(.title3.weight(.black))
            Text("Only Mim’s and Ashraful’s accounts can use PandaTogether.").foregroundStyle(Theme.ink2)
                .multilineTextAlignment(.center)
            Button("Check again") { Task { await store.retryLoading() } }.buttonStyle(.borderedProminent)
            Button("Sign out") { Task { await store.signOut() } }.buttonStyle(.bordered)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.milk.ignoresSafeArea())
    }
}

// MARK: - Small shared pieces

struct PresenceLabel: View {
    let online: Bool
    let lastSeen: String?
    var now = Date()
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(online ? Theme.ok : Theme.ink2.opacity(0.5)).frame(width: 8, height: 8)
            Text(online ? "Online" : (lastSeen == nil ? "Not connected yet" : "Offline, seen \(DateMath.relative(lastSeen, now: now))"))
        }
        .font(.caption.weight(.bold))
        .foregroundStyle(online ? Theme.ok : Theme.ink2)
    }
}

struct SectionTitle: View {
    let text: String
    var body: some View { Text(text).font(.headline.weight(.heavy)).frame(maxWidth: .infinity, alignment: .leading) }
}

struct EmptyCard: View {
    let title: String
    let detail: String
    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.subheadline.weight(.heavy))
            Text(detail).font(.footnote).foregroundStyle(Theme.ink2).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.mist, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
    }
}
