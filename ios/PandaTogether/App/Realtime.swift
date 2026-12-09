import Foundation

/// One row change delivered by Supabase Realtime.
struct RowChange {
    let table: String
    let type: String              // INSERT | UPDATE | DELETE
    let record: [String: Any]?
    let oldRecord: [String: Any]?
}

/// Supabase Realtime (Phoenix protocol over a websocket) without third-party packages.
/// Used only while the app is open. Each change carries the new row, so the app applies it
/// directly instead of reloading everything (a Panda heartbeat no longer triggers 8 requests).
/// RLS still applies, so only the couple's rows are delivered.
final class RealtimeClient {
    /// A row changed. Called on the main queue.
    var onChange: ((RowChange) -> Void)?
    /// Joined (true) or lost (false). After every successful join the app reloads once,
    /// because changes made while disconnected are not replayed.
    var onStatus: ((Bool) -> Void)?

    private var task: URLSessionWebSocketTask?
    private var heartbeat: Timer?
    private var tokenTimer: Timer?
    private var ref = 0
    private var joinRef: String?
    private var active = false
    private var retry: TimeInterval = 2
    private var lastHeard = Date()
    private var reconnectWork: DispatchWorkItem?
    private let topic = "realtime:panda-ios"

    func start() {
        guard !active else { return }
        active = true
        retry = 2
        connect()
    }

    func stop() {
        active = false
        reconnectWork?.cancel(); reconnectWork = nil
        teardown()
        report(false)
    }

    /// Reconnect straight away (for example when the network comes back).
    func reconnectNow() {
        guard active else { return }
        retry = 2
        reconnectWork?.cancel(); reconnectWork = nil
        teardown()
        connect()
    }

    private func teardown() {
        heartbeat?.invalidate(); heartbeat = nil
        tokenTimer?.invalidate(); tokenTimer = nil
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        joinRef = nil
    }

    private func nextRef() -> String { ref += 1; return String(ref) }

    private func report(_ joined: Bool) {
        DispatchQueue.main.async { self.onStatus?(joined) }
    }

    private func connect() {
        guard active, task == nil, let base = AppConfig.supabaseURL,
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
                guard self.active, self.task == nil else { return }
                let ws = URLSession.shared.webSocketTask(with: url)
                self.task = ws
                self.lastHeard = Date()
                ws.resume()
                self.receive(on: ws)
                self.join(token: token)
                self.heartbeat = Timer.scheduledTimer(withTimeInterval: 25, repeats: true) { [weak self] _ in
                    guard let self else { return }
                    // No reply to two heartbeats: the socket is dead even if iOS hasn't noticed.
                    if Date().timeIntervalSince(self.lastHeard) > 60 {
                        self.report(false)
                        self.scheduleReconnect()
                        return
                    }
                    self.send(["topic": "phoenix", "event": "heartbeat", "payload": [String: Any](), "ref": self.nextRef()])
                }
                self.tokenTimer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in self?.refreshToken() }
            }
        }
    }

    private func join(token: String) {
        let changes: [[String: Any]] = ["messages", "device_status", "device_settings"].map {
            ["event": "*", "schema": "public", "table": $0]
        }
        let r = nextRef()
        joinRef = r
        send(["topic": topic, "event": "phx_join", "ref": r, "join_ref": r,
              "payload": ["config": ["broadcast": ["self": false], "presence": ["key": ""], "postgres_changes": changes],
                          "access_token": token]])
    }

    private func refreshToken() {
        Task {
            guard let token = try? await AuthManager.shared.validToken() else { return }
            DispatchQueue.main.async {
                self.send(["topic": self.topic, "event": "access_token", "payload": ["access_token": token], "ref": self.nextRef()])
            }
        }
    }

    private func send(_ message: [String: Any]) {
        guard let task, let data = try? JSONSerialization.data(withJSONObject: message),
              let text = String(data: data, encoding: .utf8) else { return }
        task.send(.string(text)) { _ in }
    }

    private func receive(on ws: URLSessionWebSocketTask) {
        ws.receive { [weak self] result in
            DispatchQueue.main.async {
                guard let self, ws === self.task else { return }
                switch result {
                case .failure:
                    self.report(false)
                    self.scheduleReconnect()
                case .success(let message):
                    self.lastHeard = Date()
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
    }

    private func handle(_ json: [String: Any]) {
        let event = json["event"] as? String ?? ""
        let topic = json["topic"] as? String ?? ""
        let payload = json["payload"] as? [String: Any] ?? [:]
        if event == "phx_reply", topic == self.topic, (json["ref"] as? String) == joinRef {
            // Only the reply to our join decides whether we are live.
            if (payload["status"] as? String) == "ok" {
                retry = 2
                report(true)
            } else {
                report(false)
                scheduleReconnect()
            }
        } else if event == "postgres_changes" {
            let data = payload["data"] as? [String: Any] ?? [:]
            guard let table = data["table"] as? String else { return }
            onChange?(RowChange(table: table, type: data["type"] as? String ?? "",
                                record: data["record"] as? [String: Any], oldRecord: data["old_record"] as? [String: Any]))
        } else if topic == self.topic, event == "phx_error" || event == "phx_close" {
            report(false)
            scheduleReconnect()
        } else if event == "system", (payload["status"] as? String) == "error" {
            report(false)
            scheduleReconnect()
        }
    }

    private func scheduleReconnect() {
        guard active, reconnectWork == nil else { return }
        teardown()
        let delay = retry
        retry = min(retry * 2, 60)
        let work = DispatchWorkItem { [weak self] in
            self?.reconnectWork = nil
            self?.connect()
        }
        reconnectWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}
