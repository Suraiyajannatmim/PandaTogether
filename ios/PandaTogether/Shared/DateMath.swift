import Foundation

/// Calendar math on "YYYY-MM-DD" strings, same rules as lib/dates.js.
enum DateMath {
    private static var utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    static func parse(_ s: String?) -> DateComponents? {
        guard let s, s.count >= 10 else { return nil }
        let parts = s.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return DateComponents(year: parts[0], month: parts[1], day: parts[2])
    }

    static func date(_ s: String?) -> Date? {
        guard let c = parse(s) else { return nil }
        return utc.date(from: c)
    }

    static func string(_ d: Date) -> String {
        let c = utc.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Today's date in a timezone, e.g. "2026-12-10".
    static func today(in tz: String, now: Date = Date()) -> String {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: tz) ?? TimeZone(identifier: "Asia/Dhaka")!
        let p = c.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    static func daysBetween(_ from: String, _ to: String) -> Int {
        guard let a = date(from), let b = date(to) else { return 0 }
        return Int(((b.timeIntervalSince(a)) / 86_400).rounded())
    }

    /// Day 1 is the start date itself.
    static func dayNumber(start: String, today: String) -> Int { daysBetween(start, today) + 1 }

    struct Occurrence { let date: String; let days: Int; let years: Int }

    /// Next yearly occurrence on or after today (29 Feb → 28 Feb in common years).
    static func nextYearly(_ date: String, today: String) -> Occurrence? {
        guard let d = parse(date), let t = parse(today), let month = d.month, let day = d.day, let year = t.year else { return nil }
        for y in [year, year + 1] {
            let leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0
            let dd = (month == 2 && day == 29 && !leap) ? 28 : day
            let candidate = String(format: "%04d-%02d-%02d", y, month, dd)
            if candidate >= today {
                return Occurrence(date: candidate, days: daysBetween(today, candidate), years: y - (d.year ?? y))
            }
        }
        return nil
    }

    static func pretty(_ s: String?, style: DateFormatter.Style = .long) -> String {
        guard let d = date(s) else { return "" }
        let f = DateFormatter()
        f.dateStyle = style
        f.timeZone = TimeZone(identifier: "UTC")
        return f.string(from: d)
    }

    static func ordinal(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .ordinal
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    static func relative(_ iso: String?, now: Date = Date()) -> String {
        guard let d = PDate.parse(iso) else { return "never" }
        let s = now.timeIntervalSince(d)
        if s < 45 { return "just now" }
        if s < 3600 { return "\(Int(s / 60)) min ago" }
        if s < 86_400 { return "\(Int(s / 3600)) h ago" }
        let days = Int(s / 86_400)
        return days == 1 ? "yesterday" : "\(days) days ago"
    }
}
