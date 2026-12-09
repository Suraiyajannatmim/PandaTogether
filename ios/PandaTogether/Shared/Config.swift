import Foundation

/// Values injected at build time from Config/Secrets.xcconfig through Info.plist.
/// Only public values live here (Supabase URL + publishable key, API base URL).
enum AppConfig {
    static func value(_ key: String) -> String {
        let raw = (Bundle.main.object(forInfoDictionaryKey: key) as? String) ?? ""
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var supabaseURL: URL? { URL(string: value("PTSupabaseURL")) }
    static var supabaseKey: String { value("PTSupabaseKey") }
    static var apiBase: URL? { URL(string: value("PTAPIBaseURL")) }
    static var appGroup: String { value("PTAppGroup") }
    static var webAppURL: URL? { apiBase }

    static var isConfigured: Bool {
        guard let url = supabaseURL, url.host != nil, let api = apiBase, api.host != nil else { return false }
        return !supabaseKey.isEmpty && !supabaseKey.contains("$(") && !supabaseKey.contains("your-")
    }

    /// Shared storage between the app and the widget (App Groups work with a free Personal Team).
    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroup.isEmpty ? nil : appGroup) ?? .standard
    }
}
