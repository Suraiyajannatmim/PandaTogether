import Foundation

/// The 20 expressions — identical codes to lib/expressions.js, the database and both firmware sketches.
struct Reaction: Identifiable, Hashable {
    let code: String
    let emoji: String
    let label: String
    let proto: Int
    var id: String { code }
}

enum Expressions {
    static let all: [Reaction] = [
        .init(code: "LOVE", emoji: "❤️", label: "I love you", proto: 5),
        .init(code: "MISS", emoji: "🥺", label: "I miss you", proto: 5),
        .init(code: "KISS", emoji: "😘", label: "Kiss", proto: 5),
        .init(code: "HUG", emoji: "🫂", label: "Hug", proto: 5),
        .init(code: "SORRY", emoji: "🥹", label: "Sorry", proto: 5),
        .init(code: "MORNING", emoji: "☀️", label: "Good morning", proto: 5),
        .init(code: "NIGHT", emoji: "🌙", label: "Good night", proto: 5),
        .init(code: "THINKING", emoji: "💭", label: "Thinking of you", proto: 6),
        .init(code: "OKAY", emoji: "🫣", label: "Are you okay?", proto: 6),
        .init(code: "CALL", emoji: "📞", label: "Call me", proto: 6),
        .init(code: "HUNGRY", emoji: "🍜", label: "I am hungry", proto: 6),
        .init(code: "SLEEPY", emoji: "😴", label: "I am sleepy", proto: 6),
        .init(code: "ANGRY", emoji: "😤", label: "I am angry", proto: 6),
        .init(code: "SAD", emoji: "😢", label: "I am sad", proto: 6),
        .init(code: "HAPPY", emoji: "😊", label: "I am happy", proto: 6),
        .init(code: "JEALOUS", emoji: "😒", label: "I am jealous", proto: 6),
        .init(code: "EXCITED", emoji: "🤩", label: "I am excited", proto: 6),
        .init(code: "PROUD", emoji: "🏅", label: "Proud of you", proto: 6),
        .init(code: "TAKECARE", emoji: "🫶", label: "Take care", proto: 6),
        .init(code: "WATER", emoji: "💧", label: "Drink water", proto: 6),
    ]
    private static let byCode = Dictionary(uniqueKeysWithValues: all.map { ($0.code, $0) })

    static func find(_ code: String) -> Reaction? { byCode[code] }

    static let textPrefix = "TEXT:"
    static let textMax = 80

    static func isText(_ payload: String) -> Bool { payload.hasPrefix(textPrefix) }

    static func validPayload(_ p: String) -> Bool {
        if byCode[p] != nil { return true }
        guard p.hasPrefix(textPrefix) else { return false }
        let body = String(p.dropFirst(textPrefix.count))
        guard (1...textMax).contains(body.count), !body.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        return body.unicodeScalars.allSatisfy { $0.value >= 32 && $0.value <= 126 }
    }

    static func proto(_ payload: String) -> Int { isText(payload) ? 5 : (byCode[payload]?.proto ?? 99) }
    static func label(_ payload: String) -> String { isText(payload) ? String(payload.dropFirst(textPrefix.count)) : (byCode[payload]?.label ?? payload) }
    static func emoji(_ payload: String) -> String { isText(payload) ? "💌" : (byCode[payload]?.emoji ?? "💌") }

    /// Curly quotes → straight, dashes, ellipsis; collapses whitespace (the LCD is ASCII only).
    static func normalize(_ s: String) -> String {
        var t = s
        for (a, b) in [("\u{2018}", "'"), ("\u{2019}", "'"), ("\u{201C}", "\""), ("\u{201D}", "\""), ("\u{2013}", "-"), ("\u{2014}", "-"), ("\u{2026}", "...")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}

struct PandaDevice {
    let id: String
    let color: String
    let owner: String
    let defaultName: String

    static let pink = PandaDevice(id: "PANDA_01", color: "pink", owner: "Mim", defaultName: "Mim’s Panda")
    static let blue = PandaDevice(id: "PANDA_02", color: "blue", owner: "Ashraful", defaultName: "Ashraful’s Panda")
    static let all = [pink, blue]

    static func find(_ id: String?) -> PandaDevice { id == blue.id ? blue : pink }
    static func partner(of id: String) -> String { id == pink.id ? blue.id : pink.id }

    /// Same window as the web app (lib/expressions.js ONLINE_WINDOW_MS): firmware 6.1 checks in every 60 s.
    static let onlineWindow: TimeInterval = 150

    /// Online only if the heartbeat is fresh. A heartbeat slightly in the future (phone clock behind) counts as fresh.
    static func isFresh(_ lastSeen: String?, now: Date = Date()) -> Bool {
        guard let d = PDate.parse(lastSeen) else { return false }
        return now.timeIntervalSince(d) < onlineWindow
    }
}
