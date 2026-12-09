import SwiftUI

struct RootView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var lock: AppLock

    var body: some View {
        ZStack {
            switch store.phase {
            case .loading: SplashView()
            case .notConfigured: NotConfiguredView()
            case .signedOut: LoginView()
            case .unlinked: UnlinkedView()
            case .ready: MainTabs()
            }
            if lock.locked && lock.enabled && store.phase == .ready {
                LockView().transition(.opacity).zIndex(2)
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
    @FocusState private var focused: Bool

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
                        .padding(14).background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.mist))
                        .focused($focused)
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .padding(14).background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.mist))
                        .onSubmit { Task { await submit() } }
                    if let error {
                        Text(error).font(.subheadline.weight(.semibold)).foregroundStyle(.red)
                    }
                    Button {
                        Task { await submit() }
                    } label: {
                        Text(busy ? "Signing in…" : "Sign in")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 15)
                            .background(Theme.peony, in: Capsule()).foregroundStyle(.white)
                    }
                    .disabled(busy || email.isEmpty || password.isEmpty)
                    Text("Private app for Mim and Ashraful. Your session is kept in the iPhone Keychain.")
                        .font(.footnote).foregroundStyle(Theme.ink2).multilineTextAlignment(.center)
                }
            }
            .padding(24)
        }
        .background(Theme.milk.ignoresSafeArea())
    }

    private func submit() async {
        busy = true; error = nil
        do { try await store.signIn(email: email, password: password) }
        catch { self.error = error.localizedDescription }
        busy = false
    }
}

struct NotConfiguredView: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "wrench.and.screwdriver.fill").font(.largeTitle)
            Text("Almost there").font(.title2.weight(.black))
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
            Button("Sign out") { Task { await store.signOut() } }.buttonStyle(.bordered)
        }
        .padding(30)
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
