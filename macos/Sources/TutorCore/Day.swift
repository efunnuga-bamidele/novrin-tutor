import Foundation

/// A date on the wall calendar (Gregorian), without clock or time zone.
public struct Day: Hashable, Comparable, Sendable {
    public let year, month, day: Int

    /// Nil when there is no such day.
    public init?(_ year: Int, _ month: Int, _ day: Int) {
        guard (1...9999).contains(year), (1...12).contains(month), day >= 1, day <= Self.length(year, month) else { return nil }
        (self.year, self.month, self.day) = (year, month, day)
    }
    public static func length(_ y: Int, _ m: Int) -> Int { m == 2 ? (y % 4 == 0 && (y % 100 != 0 || y % 400 == 0) ? 29 : 28) : [4, 6, 9, 11].contains(m) ? 30 : 31 }

    /// Days since 1 January 1970.
    public var number: Int {
        let y = month <= 2 ? year - 1 : year, era = (y >= 0 ? y : y - 399) / 400, yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }
    public init?(number: Int) {
        guard abs(number) < 4_000_000 else { return nil }
        let z = number + 719_468, era = (z >= 0 ? z : z - 146_096) / 146_097, doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365, doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153, m = mp + (mp < 10 ? 3 : -9)
        self.init(yoe + era * 400 + (m <= 2 ? 1 : 0), m, doy - (153 * mp + 2) / 5 + 1)
    }
    /// The last day there is, when it would be beyond.
    public func adding(days: Int) -> Day { days.magnitude < 5_000_000 ? Day(number: number + days) ?? self : self }

    /// The same day of the month, or the last one when that month is shorter.
    public func adding(months: Int, on wanted: Int? = nil) -> Day {
        let n = year * 12 + month - 1 + months, y = n / 12, m = n % 12 + 1
        guard (1...9999).contains(y) else { return self }
        return Day(y, m, min(wanted ?? day, Self.length(y, m))) ?? self
    }

    public static func < (a: Day, b: Day) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }

    /// `2026-12`
    public var monthText: String { Self.pad(year, 4) + "-" + Self.pad(month, 2) }
    public var text: String { monthText + "-" + Self.pad(day, 2) }
    static func pad(_ n: Int, _ width: Int) -> String { let s = String(n); return String(repeating: "0", count: max(0, width - s.count)) + s }
    static func digits(_ s: some StringProtocol) -> Int? { !s.isEmpty && s.utf8.allSatisfy { (48...57).contains($0) } ? Int(s) : nil }
    /// Only `2027-02-01`.
    public init?(text: String) {
        let p = text.split(separator: "-", omittingEmptySubsequences: false)
        guard p.count == 3, p[0].count == 4, p[1].count == 2, p[2].count == 2, let y = Self.digits(p[0]), let m = Self.digits(p[1]), let d = Self.digits(p[2]) else { return nil }
        self.init(y, m, d)
    }
    public init(_ date: Date, in zone: TimeZone) {
        let c = Self.calendar(zone).dateComponents([.year, .month, .day], from: date)
        self = Day(min(max(c.year ?? 1970, 1), 9999), c.month ?? 1, c.day ?? 1) ?? Day(1970, 1, 1)!
    }
    public static func calendar(_ zone: TimeZone) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = zone; c.locale = Locale(identifier: "en_US_POSIX"); return c }
    /// The day of learning: it begins at 4 in the morning, so that a late evening is not cut in two.
    public init(learning date: Date, in zone: TimeZone) {
        let day = Day(date, in: zone)
        self = Self.calendar(zone).component(.hour, from: date) < Self.begins ? day.adding(days: -1) : day
    }
    public static let begins = 4
    /// Noon of this day, for a date picker.
    public func noon(in zone: TimeZone) -> Date { Self.calendar(zone).date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date(timeIntervalSince1970: Double(number) * 86_400) }
}
extension Day: Codable {
    public init(from d: any Decoder) throws {
        let c = try d.singleValueContainer()
        guard let x = Day(text: try c.decode(String.self)) else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "no day") }
        self = x
    }
    public func encode(to e: any Encoder) throws { var c = e.singleValueContainer(); try c.encode(text) }
}
extension Day {
    public static let weekdays = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    public static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    /// 1 is Monday, 7 is Sunday. 1 January 1970 was a Thursday.
    public var weekday: Int { ((number + 3) % 7 + 7) % 7 + 1 }
    public var monday: Day { adding(days: 1 - weekday) }
    /// `7 September 2026`: no country reads it in another way.
    public var long: String { "\(day) \(Self.months[month - 1]) \(year)" }
    /// `7 Sep 2026`
    public var short: String { "\(day) \(Self.months[month - 1].prefix(3)) \(year)" }
    public var withWeekday: String { "\(Self.weekdays[weekday - 1]), \(long)" }
}
