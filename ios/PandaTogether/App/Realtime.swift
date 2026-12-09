import Foundation

/// Supabase Realtime (Phoenix protocol over a websocket) without third-party packages.
/// Used only while the app is open; any change to messages, Panda status or settings
/// triggers a refresh. RLS still applies, so only the couple's rows are delivered.
final class RealtimeClient {
    var onChange: (() -> Void)?
    var onStatus: ((Bool) -> Void)?

    private var task: URLSessionWebSocketTask?
    private var heartbeat: Timer?
    private var tokenTimer: Timer?
    private var ref = 0
    private var active = false
    private var retry: TimeInterval = 2
    private let topic = "realtime:panda-ios"

    func start() {
        guard !active else { return }
        active = true
        connect()
    }

    func stop() {
        active = false
        heartbeat?.invalidate(); heartbeat = nil
        tokenTimer?.invalidate(); tokenTimer = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        report(false)
    }

    private func nextRef() -> String { ref += 1; return String(ref) }

    private func report(_ joined: Bool) {
        DispatchQueue.main.async { self.onStatus?(joined) }
    }

    private func connect() {
        guard active, let base = AppConfig.supabaseURL,
              var comps = URLComponents(url: base.appendingPathComponent("realtime/v1/websocket"), resolvingAgainstBaseURL: false) else { return }
        comps.scheme = base.scheme == "http" ? "ws" : "wss"
        comps.queryItems = [URLQueryItem(name: "apikey", value: AppConfig.supabaseKey), URLQueryItem(name: "vsn", value: "1.0.0")]
        guard let url = comps.url else { return }
        Task {
            guard let token = try? await AuthManager.shared.validToken() else {
                DispatchQueue.main.async { self.scheduleReconnect() }
                return
            }
            DispatchQueue.main.async {
                guard self.active else { return }
                let ws = URLSession.shared.webSocketTask(with: url)
                self.task = ws
                ws.resume()
                self.receive(on: ws)
                self.join(token: token)
                self.heartbeat?.invalidate()
                self.heartbeat = Timer.scheduledTimer(withTimeInterval: 25, repeats: true) { [weak self] _ in
                    self?.send(["topic": "phoenix", "event": "heartbeat", "payload": [String: Any](), "ref": self?.nextRef() ?? "0"])
                }
                self.tokenTimer?.invalidate()
                self.tokenTimer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in self?.refreshToken() }
            }
        }
    }

    private func join(token: String) {
        let changes: [[String: Any]] = ["messages", "device_status", "device_settings"].map {
            ["event": "*", "schema": "public", "table": $0]
        }
        let r = nextRef()
        send(["topic": topic, "event": "phx_join", "ref": r, "join_ref": r,
              "payload": ["config": ["broadcast": ["self": false], "presence": ["key": ""], "postgres_changes": changes],
                          "access_token": token]])
    }

    private func refreshToken() {
        Task {
            guard let token = try? await AuthManager.shared.validToken() else { return }
            DispatchQueue.main.async { self.send(["topic": self.topic, "event": "access_token", "payload": ["access_token": token], "ref": self.nextRef()]) }
        }
    }

    private func send(_ message: [String: Any]) {
        guard let task, let data = try? JSONSerialization.data(withJSONObject: message),
              let text = String(data: data, encoding: .utf8) else { return }
        task.send(.string(text)) { _ in }
    }

    private func receive(on ws: URLSessionWebSocketTask) {
        ws.receive { [weak self] result in
            guard let self, ws === self.task else { return }
            switch result {
            case .failure:
                DispatchQueue.main.async { self.report(false); self.scheduleReconnect() }
            case .success(let message):
                var data: Data?
                switch message {
                case .string(let s): data = s.data(using: .utf8)
                case .data(let d): data = d
                @unknown default: data = nil
                }
                if let data, let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                    self.handle(json)
                }
                self.receive(on: ws)
            }
        }
    }

    private func handle(_ json: [String: Any]) {
        let event = json["event"] as? String ?? ""
        let topic = json["topic"] as? String ?? ""
        let payload = json["payload"] as? [String: Any] ?? [:]
        if event == "phx_reply", topic == self.topic {
            let ok = (payload["status"] as? String) == "ok"
            DispatchQueue.main.async { self.retry = 2 }
            report(ok)
        } else if event == "postgres_changes" {
            DispatchQueue.main.async { self.onChange?() }
        } else if event == "phx_error" || event == "phx_close" || (event == "system" && (payload["status"] as? String) == "error") {
            DispatchQueue.main.async { self.report(false); self.scheduleReconnect() }
        }
    }

    private func scheduleReconnect() {
        guard active else { return }
        heartbeat?.invalidate(); heartbeat = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        let delay = retry
        retry = min(retry * 2, 60)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.connect() }
    }
}
