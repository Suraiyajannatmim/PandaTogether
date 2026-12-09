import Foundation

// MARK: - Errors

enum PandaError: LocalizedError {
    case notConfigured
    case signedOut
    case network
    case server(message: String, status: Int, code: String?)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "The app isn’t configured yet. Add your Supabase details to Secrets.xcconfig."
        case .signedOut: return "Please sign in again."
        case .network: return "No connection. Check your internet and try again."
        case let .server(message, _, _): return message
        }
    }

    var status: Int {
        if case let .server(_, status, _) = self { return status }
        return 0
    }

    var code: String? {
        if case let .server(_, _, code) = self { return code }
        return nil
    }
}

// MARK: - Session (stored in the Keychain, never in UserDefaults)

struct AuthSession: Codable, Equatable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var userId: String
    var email: String?
}

actor AuthManager {
    static let shared = AuthManager()
    private static let account = "supabase-session"
    private var session: AuthSession?
    private var loaded = false
    private var refreshing: Task<AuthSession, Error>?

    private func readKeychain() -> AuthSession? {
        guard let data = Keychain.load(account: Self.account) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(AuthSession.self, from: data)
    }

    func current() -> AuthSession? {
        if !loaded { session = readKeychain(); loaded = true }
        return session
    }

    func store(_ new: AuthSession?) {
        session = new
        loaded = true
        if let new {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .secondsSince1970
            if let data = try? encoder.encode(new) { Keychain.save(data, account: Self.account) }
        } else {
            Keychain.delete(account: Self.account)
        }
    }

    /// A valid access token, refreshing it when it expires within 90 seconds.
    /// The widget, Siri and the app share one session, so the Keychain is re-read first:
    /// another process may already have rotated the refresh token. A refresh that fails
    /// only signs the user out when Supabase says the session is really gone, never because
    /// of a network problem or a race with the widget.
    func validToken(forceRefresh: Bool = false) async throws -> String {
        if let fresh = readKeychain() { session = fresh; loaded = true }
        guard let s = session else { throw PandaError.signedOut }
        if !forceRefresh && s.expiresAt.timeIntervalSinceNow > 90 { return s.accessToken }
        if let task = refreshing { return try await task.value.accessToken }
        let task = Task { try await Supabase.refresh(refreshToken: s.refreshToken) }
        refreshing = task
        defer { refreshing = nil }
        do {
            let renewed = try await task.value
            store(renewed)
            return renewed.accessToken
        } catch let error as PandaError {
            guard error.status == 400 || error.status == 401 else { throw error }
            // Someone else (widget or Siri) may have refreshed first and stored a newer session.
            if let other = readKeychain(), other.refreshToken != s.refreshToken {
                session = other
                if other.expiresAt.timeIntervalSinceNow > 30 { return other.accessToken }
            }
            store(nil)
            throw PandaError.signedOut
        }
    }
}

// MARK: - Supabase REST (Auth, PostgREST, Storage) without third-party packages

enum Supabase {
    static let photoBucket = "our-space"

    /// Percent-encodes everything except unreserved characters ('+' in timestamps must be escaped).
    private static func encode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    static func endpoint(_ path: String, query: [(String, String)] = []) throws -> URL {
        guard AppConfig.isConfigured, let base = AppConfig.supabaseURL else { throw PandaError.notConfigured }
        guard var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw PandaError.notConfigured
        }
        if !query.isEmpty {
            comps.percentEncodedQuery = query.map { "\(encode($0.0))=\(encode($0.1))" }.joined(separator: "&")
        }
        guard let url = comps.url else { throw PandaError.notConfigured }
        return url
    }

    static func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw PandaError.network
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let message = (json?["error_description"] as? String) ?? (json?["msg"] as? String)
                ?? (json?["message"] as? String) ?? (json?["error"] as? String) ?? "Request failed (\(status))."
            throw PandaError.server(message: message, status: status, code: json?["code"] as? String)
        }
        return data
    }

    private static func request(_ url: URL, method: String, token: String?, body: Data? = nil,
                                contentType: String = "application/json", prefer: String? = nil) -> URLRequest {
        var r = URLRequest(url: url)
        r.httpMethod = method
        r.timeoutInterval = 20
        r.setValue(AppConfig.supabaseKey, forHTTPHeaderField: "apikey")
        r.setValue("Bearer \(token ?? AppConfig.supabaseKey)", forHTTPHeaderField: "Authorization")
        if body != nil { r.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        if let prefer { r.setValue(prefer, forHTTPHeaderField: "Prefer") }
        r.httpBody = body
        return r
    }

    // MARK: Auth

    private struct TokenResponse: Decodable {
        let access_token: String
        let refresh_token: String
        let expires_in: Double?
        let expires_at: Double?
        let user: TokenUser
    }
    private struct TokenUser: Decodable { let id: String; let email: String? }

    private static func token(grant: String, body: [String: Any]) async throws -> AuthSession {
        let url = try endpoint("auth/v1/token", query: [("grant_type", grant)])
        let data = try await send(request(url, method: "POST", token: nil, body: try JSONSerialization.data(withJSONObject: body)))
        let t = try JSONDecoder().decode(TokenResponse.self, from: data)
        let expires = t.expires_at.map { Date(timeIntervalSince1970: $0) } ?? Date().addingTimeInterval(t.expires_in ?? 3600)
        return AuthSession(accessToken: t.access_token, refreshToken: t.refresh_token, expiresAt: expires, userId: t.user.id, email: t.user.email)
    }

    static func signIn(email: String, password: String) async throws -> AuthSession {
        do {
            return try await token(grant: "password", body: ["email": email, "password": password])
        } catch let error as PandaError where error.status == 400 {
            throw PandaError.server(message: "That email and password don’t match. Check both and try again.", status: 400, code: nil)
        }
    }

    static func refresh(refreshToken: String) async throws -> AuthSession {
        try await token(grant: "refresh_token", body: ["refresh_token": refreshToken])
    }

    static func signOut() async {
        guard let s = await AuthManager.shared.current(), let url = try? endpoint("auth/v1/logout") else { return }
        _ = try? await send(request(url, method: "POST", token: s.accessToken))
    }

    // MARK: PostgREST

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    /// Runs an authenticated request; if the token is rejected (401), refreshes once and retries.
    private static func authed(_ make: (String) throws -> URLRequest) async throws -> Data {
        let token = try await AuthManager.shared.validToken()
        do {
            return try await send(try make(token))
        } catch let error as PandaError where error.status == 401 {
            let renewed = try await AuthManager.shared.validToken(forceRefresh: true)
            return try await send(try make(renewed))
        }
    }

    static func select<T: Decodable>(_ table: String, _ query: [(String, String)] = []) async throws -> [T] {
        let url = try endpoint("rest/v1/\(table)", query: query.isEmpty ? [("select", "*")] : query)
        let data = try await authed { request(url, method: "GET", token: $0) }
        return try decoder.decode([T].self, from: data)
    }

    static func insert(_ table: String, _ row: [String: Any]) async throws {
        let body = try JSONSerialization.data(withJSONObject: row)
        let url = try endpoint("rest/v1/\(table)")
        _ = try await authed { request(url, method: "POST", token: $0, body: body, prefer: "return=minimal") }
    }

    static func update(_ table: String, where filters: [(String, String)], _ patch: [String: Any]) async throws {
        let body = try JSONSerialization.data(withJSONObject: patch)
        let url = try endpoint("rest/v1/\(table)", query: filters)
        _ = try await authed { request(url, method: "PATCH", token: $0, body: body, prefer: "return=minimal") }
    }

    static func delete(_ table: String, where filters: [(String, String)]) async throws {
        let url = try endpoint("rest/v1/\(table)", query: filters)
        _ = try await authed { request(url, method: "DELETE", token: $0, prefer: "return=minimal") }
    }

    // MARK: Storage (private bucket, signed URLs)

    static func signedURLs(_ paths: [String], expiresIn: Int = 3600) async throws -> [String: URL] {
        guard !paths.isEmpty, let base = AppConfig.supabaseURL else { return [:] }
        let body = try JSONSerialization.data(withJSONObject: ["expiresIn": expiresIn, "paths": paths])
        let url = try endpoint("storage/v1/object/sign/\(photoBucket)")
        let data = try await authed { request(url, method: "POST", token: $0, body: body) }
        let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
        var out: [String: URL] = [:]
        for row in rows {
            guard let path = row["path"] as? String, let rel = (row["signedURL"] as? String) ?? (row["signedUrl"] as? String) else { continue }
            out[path] = URL(string: base.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/storage/v1" + rel)
        }
        return out
    }

    static func upload(path: String, data: Data, contentType: String = "image/jpeg") async throws {
        let url = try endpoint("storage/v1/object/\(photoBucket)/\(path)")
        _ = try await authed { request(url, method: "POST", token: $0, body: data, contentType: contentType) }
    }

    static func removePhoto(_ path: String) async {
        guard let token = try? await AuthManager.shared.validToken(),
              let url = try? endpoint("storage/v1/object/\(photoBucket)"),
              let body = try? JSONSerialization.data(withJSONObject: ["prefixes": [path]]) else { return }
        _ = try? await send(request(url, method: "DELETE", token: token, body: body))
    }
}
