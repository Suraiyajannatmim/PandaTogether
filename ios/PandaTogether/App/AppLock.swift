import Foundation
import LocalAuthentication
import SwiftUI

/// Face ID (or the device passcode) protects the app whenever it comes back to the foreground.
@MainActor
final class AppLock: ObservableObject {
    @Published var locked = false
    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "pt.lock.enabled") }
    }
    private var evaluating = false
    private var backgroundedAt: Date?

    init() {
        enabled = UserDefaults.standard.object(forKey: "pt.lock.enabled") as? Bool ?? true
        locked = enabled
    }

    var biometryName: String {
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch ctx.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return "Passcode"
        }
    }

    func didEnterBackground() { backgroundedAt = Date() }

    /// Locks again after more than 10 seconds away (quick app switches don't re-prompt).
    func willEnterForeground() {
        guard enabled, let t = backgroundedAt, Date().timeIntervalSince(t) > 10 else { return }
        locked = true
    }

    func unlock() {
        guard locked, !evaluating else { return }
        let ctx = LAContext()
        ctx.localizedFallbackTitle = "Use Passcode"
        var error: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            locked = false   // no passcode set on the device: nothing to unlock with
            return
        }
        evaluating = true
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock PandaTogether") { success, _ in
            Task { @MainActor in
                self.evaluating = false
                if success { withAnimation(.easeOut(duration: 0.25)) { self.locked = false } }
            }
        }
    }
}

struct LockView: View {
    @EnvironmentObject var lock: AppLock
    @EnvironmentObject var store: AppStore

    var body: some View {
        ZStack {
            Theme.milk.ignoresSafeArea()
            VStack(spacing: 22) {
                PandaHead(code: "sleep", color: store.color, size: 120, animated: true)
                Text("PandaTogether is locked").font(.title3.weight(.heavy))
                Button {
                    lock.unlock()
                } label: {
                    Label("Unlock with \(lock.biometryName)", systemImage: lock.biometryName == "Face ID" ? "faceid" : "lock.open.fill")
                        .font(.headline)
                        .padding(.horizontal, 22).padding(.vertical, 14)
                        .background(store.accent, in: Capsule())
                        .foregroundStyle(.white)
                }
            }
        }
        .onAppear { lock.unlock() }
    }
}
