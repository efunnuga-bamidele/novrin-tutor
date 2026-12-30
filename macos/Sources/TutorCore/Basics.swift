import Foundation

public typealias ID = Int

/// Something is not done, in words for the user.
public struct Refusal: Error, Equatable, LocalizedError, Sendable {
    public let text: String
    public init(_ text: String) { self.text = text }
    public var errorDescription: String? { text }
}
typealias Trouble = Refusal
enum Reason {
    static let damaged = "It is damaged, or it is not what its name says."
    static let locked = "It is protected with a password."
}

public enum Limits {
    /// Letters of a card, a prompt or an explanation; of a name; of a lesson.
    public static let text = 4_000, name = 200, lesson = 20_000
    public static let courses = 500, materials = 2_000, cards = 100_000, answers = 3_000_000, drafts = 20_000, questions = 50_000, lessons = 10_000, results = 100_000
    /// Of one material, and of all together.
    public static let letters = 2_000_000, allLetters = 40_000_000, pages = 3_000
    public static let file = 100_000_000, parts = 5_000, unpacked = 400_000_000
    public static let passage = 1_800, choices = 8, steps = 12, tags = 20
    public static let picture = 2_000_000, pictureSide = 1_600
    public static let list = 20_000_000, lines = 100_000, columns = 50
    public static let id = 2_000_000_000
}

public enum Words {
    public static func count(_ n: Int, _ one: String, _ many: String? = nil) -> String { "\(n.formatted(.number.locale(Locale(identifier: "en_US")))) \(n == 1 ? one : many ?? one + "s")" }

    /// Text from outside: no control signs, nothing that turns the direction of writing or hides letters, no more than two empty lines.
    public static func clean(_ s: String, most: Int = Limits.text, lines: Bool = true) -> String {
        var out = String.UnicodeScalarView(), breaks = 0
        for u in s.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars {
            switch u.value {
            case 10, 13, 0x2028, 0x2029, 0x85, 11, 12:
                breaks += 1
                if lines { if breaks <= 2 { out.append("\n") } } else if breaks == 1 { out.append(" ") }
                continue
            case 9, 0xA0: out.append(" ")
            // Direction marks, invisible letters and tags; the joiners of emoji and of Arabic or Indian writing stay
            case 0..<32, 127..<160, 0x202A...0x202E, 0x2066...0x2069, 0x200B, 0x200E, 0x200F, 0x2060...0x2064, 0xFEFF, 0xFFF9...0xFFFC, 0xE0000...0xE007F: continue
            default: out.append(u)
            }
            if u.value != 32 { breaks = 0 }
        }
        let t = String(out).trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count > most ? String(t.prefix(most)) : t
    }
    /// For comparing and searching: without case, accents, kinds of quotation marks and doubled spaces.
    public static func fold(_ s: String) -> String { plain(s).folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX")) }
    /// The same, but accents stay.
    public static func plain(_ s: String) -> String {
        var out = "", isGap = true
        for c in s.precomposedStringWithCompatibilityMapping.lowercased() {
            if c.isWhitespace { if !isGap { out.append(" ") }; isGap = true; continue }
            isGap = false
            switch c {
            case "’", "‘", "`", "´", "ʼ": out.append("'")
            case "“", "”", "„", "«", "»": out.append("\"")
            case "–", "—", "−", "‐", "‑": out.append("-")
            default: out.append(c)
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }
    /// Its words, folded, without signs.
    public static func list(_ s: String) -> [String] { fold(s).split { !$0.isLetter && !$0.isNumber }.map(String.init) }
}

/// Things in the order of their numbers.
public struct Shelf<T: Identifiable & Equatable & Sendable>: Equatable, Sendable, RandomAccessCollection where T.ID == ID {
    public private(set) var all: [T] = []
    public init() {}
    /// Nil when two have the same number.
    init?(_ some: [T]) {
        all = some.sorted { $0.id < $1.id }
        for (a, b) in zip(all, all.dropFirst()) where a.id == b.id { return nil }
    }
    public var startIndex: Int { 0 }
    public var endIndex: Int { all.count }
    public subscript(n: Int) -> T { all[n] }
    private func place(_ id: ID) -> Int {
        var a = 0, b = all.count
        while a < b { let m = (a + b) / 2; if all[m].id < id { a = m + 1 } else { b = m } }
        return a
    }
    public subscript(id id: ID) -> T? { let p = place(id); return p < all.count && all[p].id == id ? all[p] : nil }
    public mutating func put(_ x: T) { let p = place(x.id); if p < all.count, all[p].id == x.id { all[p] = x } else { all.insert(x, at: p) } }
    @discardableResult public mutating func remove(_ id: ID) -> T? { let p = place(id); return p < all.count && all[p].id == id ? all.remove(at: p) : nil }
    public mutating func removeAll(where f: (T) -> Bool) { all.removeAll(where: f) }
}

/// Always the same numbers for the same seed.
public struct Dice: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(_ seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ z >> 30) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ z >> 27) &* 0x94D0_49BB_1331_11EB
        return z ^ z >> 31
    }
    /// 0 to less than 1.
    mutating func part() -> Double { Double(next() >> 11) / Double(1 << 53) }
}
