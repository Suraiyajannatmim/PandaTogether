import Foundation

/// Calls to the existing Vercel API (unchanged v6 endpoints). The server keeps
/// validating, rate-limiting and waking the Pandas over MQTT exactly as for the web app.
enum PandaAPI {
    @discardableResult
    static func call(_ path: String, method: String = "POST", body: [String: Any]? = nil) async throws -> [String: Any] {
        do {
            return try await attempt(path, method: method, body: body, forceRefresh: false)
        } catch let error as PandaError where error.status == 401 {
            // The access token was rejected (for example the phone clock is off): refresh once and retry.
            return try await attempt(path, method: method, body: body, forceRefresh: true)
        }
    }

    private static func attempt(_ path: String, method: String, body: [String: Any]?, forceRefresh: Bool) async throws -> [String: Any] {
        guard AppConfig.isConfigured, let base = AppConfig.apiBase else { throw PandaError.notConfigured }
        let token = try await AuthManager.shared.validToken(forceRefresh: forceRefresh)
        var r = URLRequest(url: base.appendingPathComponent(path))
        r.httpMethod = method
        r.timeoutInterval = 25
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data
        let response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: r) } catch { throw PandaError.network }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) ?? [:]
        guard (200..<300).contains(status) else {
            throw PandaError.server(message: (json["error"] as? String) ?? "Something went wrong (\(status)). Try again.",
                                    status: status, code: json["code"] as? String)
        }
        return json
    }

    /// Idempotent: resending the same id never creates a second message.
    static func send(payload: String, id: String) async throws {
        try await call("api/messages", body: ["payload": payload, "id": id])
    }

    static func markRead(_ ids: [String]) async throws {
        try await call("api/messages", method: "PATCH", body: ["action": "read", "ids": ids])
    }

    /// Returns whether the Panda was woken over MQTT, and the settings exactly as the server stored them.
    static func saveSettings(deviceId: String, settings: PandaSettings) async throws -> (woke: Bool, saved: PandaSettings?) {
        let res = try await call("api/settings", body: ["device_id": deviceId, "settings": settings.json])
        var saved: PandaSettings?
        if let stored = res["settings"], let data = try? JSONSerialization.data(withJSONObject: stored) {
            saved = try? JSONDecoder().decode(PandaSettings.self, from: data)
        }
        return ((res["woke"] as? Bool) ?? false, saved)
    }

    static func diagnostics() async throws -> [String: Any] {
        try await call("api/diagnostics", method: "GET")
    }
}
