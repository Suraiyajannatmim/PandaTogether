import Foundation

// Rows from the existing v6 Supabase schema (snake_case keys are converted to camelCase).

struct Profile: Codable, Identifiable, Equatable {
    let id: String
    var displayName: String?
    var deviceId: String?
    var theme: String?
    var historyClearedAt: String?
    var notify: [String: Bool]?
}

struct Message: Codable, Identifiable, Equatable {
    let id: String
    let senderDevice: String
    let recipientDevice: String
    let payload: String
    let createdAt: String
    var deliveredAt: String?
    var readAt: String?
    var deliveryMode: String?

    var created: Date { PDate.parse(createdAt) ?? .distantPast }
    var delivered: Date? { PDate.parse(deliveredAt) }
    var isQueued: Bool { deliveryMode == "queued" }
}

struct DeviceStatus: Codable, Equatable {
    let deviceId: String
    var isOnline: Bool?
    var lastSeen: String?
    var firmware: String?
    var proto: Int?
    var rssi: Int?
    var freeHeap: Int?
    var uptimeS: Int?
    var outbox: Int?
    var pendingAcks: Int?
    var mqttConnected: Bool?
    var identityConflictAt: String?

    enum CodingKeys: String, CodingKey {
        case deviceId, isOnline, lastSeen, firmware, rssi, freeHeap, uptimeS, outbox, pendingAcks, mqttConnected, identityConflictAt
        case proto = "protocol"
    }
}

struct DeviceRow: Codable, Equatable {
    let id: String
    var name: String?
    var color: String?
    var queueEnabled: Bool?
}

struct Night: Codable, Equatable {
    var enabled = false
    var start = "23:00"
    var end = "07:00"
}

/// Mirrors lib/device-settings.js. Missing keys fall back to defaults.
struct PandaSettings: Codable, Equatable {
    var name = ""
    var cheek = ""
    var face = "smile"
    var idle = "clock"            // clock | face | days | anniversary | sleep | rotate
    var clock24 = false
    var tz = "Asia/Dhaka"
    var anim = "lively"
    var statusDot = "always"
    var night = Night()
    var gestures: [String: String] = ["tap1": "LOVE", "tap2": "MISS", "tap3": "KISS", "hold": "HUG"]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PandaSettings()
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? d.name
        cheek = (try? c.decodeIfPresent(String.self, forKey: .cheek)) ?? d.cheek
        face = (try? c.decodeIfPresent(String.self, forKey: .face)) ?? d.face
        idle = (try? c.decodeIfPresent(String.self, forKey: .idle)) ?? d.idle
        clock24 = (try? c.decodeIfPresent(Bool.self, forKey: .clock24)) ?? d.clock24
        tz = (try? c.decodeIfPresent(String.self, forKey: .tz)) ?? d.tz
        anim = (try? c.decodeIfPresent(String.self, forKey: .anim)) ?? d.anim
        statusDot = (try? c.decodeIfPresent(String.self, forKey: .statusDot)) ?? d.statusDot
        night = (try? c.decodeIfPresent(Night.self, forKey: .night)) ?? d.night
        let g = (try? c.decodeIfPresent([String: String].self, forKey: .gestures)) ?? [:]
        gestures = d.gestures.merging(g) { _, new in new }
    }

    /// JSON body for POST /api/settings (the server validates every field again).
    var json: [String: Any] {
        ["name": name, "cheek": cheek, "face": face, "idle": idle, "clock24": clock24, "tz": tz, "anim": anim,
         "statusDot": statusDot, "night": ["enabled": night.enabled, "start": night.start, "end": night.end], "gestures": gestures]
    }
}

struct DeviceSettingsRow: Codable {
    let deviceId: String
    var settings: PandaSettings
    var rev: Int?
}

struct Couple: Codable, Equatable {
    var relationshipStart: String?
    var anniversary: String?
    var pinkBirthday: String?
    var blueBirthday: String?
    var timezone: String?
    var rev: Int?

    var tz: String { timezone ?? "Asia/Dhaka" }
    var anniversaryBase: String? { anniversary ?? relationshipStart }
}

struct SpecialDate: Codable, Identifiable, Equatable {
    let id: String
    var title: String
    var date: String
    var yearly: Bool?
    var emoji: String?
}

struct Countdown: Codable, Identifiable, Equatable {
    let id: String
    var title: String
    var target: String
    var emoji: String?
}

struct Memory: Codable, Identifiable, Equatable {
    let id: String
    var title: String
    var body: String?
    var happenedOn: String?
    var photoPath: String?
    var favorite: Bool?
    var createdBy: String?
}

struct Note: Codable, Identifiable, Equatable {
    let id: String
    var body: String
    var visibility: String
    var pinned: Bool?
    var color: String
    var createdBy: String?
    var updatedAt: String?
}

struct Schedule: Codable, Identifiable, Equatable {
    let id: String
    var senderDevice: String
    var payload: String
    var kind: String
    var timeOfDay: String?
    var weekdays: [Int]?
    var runAt: String?
    var enabled: Bool
    var timezone: String?
}

struct FavoriteRow: Codable { let messageId: String }

struct OutboxItem: Codable, Identifiable, Equatable {
    let id: String
    let payload: String
    let createdAt: Date
    var state: String        // "sending" | "sent" | "failed"
    var error: String?
    var sentAt: Date? = nil
    var retryable: Bool? = nil   // failed for lack of a connection: resent automatically when it returns
}

/// Parses Postgres/PostgREST timestamps ("2026-12-09T17:30:00.123456+00:00").
enum PDate {
    private static let withFraction: DateFormatter = make("yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX")
    private static let noFraction: DateFormatter = make("yyyy-MM-dd'T'HH:mm:ssXXXXX")
    private static func make(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = format
        return f
    }

    /// Accepts "2026-12-09T17:30:00.123456+00:00", "...Z", "2026-12-09 17:30:00+00" (Realtime) and "+0000" offsets.
    static func parse(_ s: String?) -> Date? {
        guard var s = s?.trimmingCharacters(in: .whitespaces), s.count >= 19 else { return nil }
        if s.count > 10, s[s.index(s.startIndex, offsetBy: 10)] == " " {
            s.replaceSubrange(s.index(s.startIndex, offsetBy: 10)...s.index(s.startIndex, offsetBy: 10), with: "T")
        }
        if s.hasSuffix("Z") { s = String(s.dropLast()) + "+00:00" }
        // Normalise the offset to ±HH:MM.
        let timePart = s[s.index(s.startIndex, offsetBy: 19)...]
        if let sign = timePart.lastIndex(where: { $0 == "+" || $0 == "-" }) {
            let off = String(s[s.index(after: sign)...]).replacingOccurrences(of: ":", with: "")
            let hh = String(off.prefix(2)), mm = off.count >= 4 ? String(off.dropFirst(2).prefix(2)) : "00"
            s = String(s[..<sign]) + String(s[sign]) + hh + ":" + mm
        } else {
            s += "+00:00"
        }
        // Trim fractional seconds to milliseconds.
        if let dot = s.firstIndex(of: "."), let tz = s[dot...].firstIndex(where: { $0 == "+" || $0 == "-" }) {
            var frac = String(s[s.index(after: dot)..<tz])
            frac = String((frac + "000").prefix(3))
            s = String(s[..<dot]) + "." + frac + String(s[tz...])
            return withFraction.date(from: s)
        }
        return noFraction.date(from: s)
    }

    static func iso(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: date)
    }
}
