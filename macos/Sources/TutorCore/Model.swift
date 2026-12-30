import Foundation

/// Who wrote something.
public enum Origin: String, Codable, Sendable, CaseIterable { case own, pattern, model, imported }

public struct Course: Codable, Equatable, Sendable, Identifiable {
    public var id: ID, name: String
    public init(id: ID = 0, name: String) { (self.id, self.name) = (id, name) }
}

public struct Material: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case typed, text, markdown, word, pdf, epub }
    public var id: ID, course: ID, name: String, kind: Kind
    /// Seconds since 1970.
    public var added: Int
    /// What was not read.
    public var note: String?
    /// Taken away by the user; its used passages stay.
    public var isRemoved = false
    public init(id: ID = 0, course: ID, name: String, kind: Kind, added: Int, note: String? = nil) { (self.id, self.course, self.name, self.kind, self.added, self.note) = (id, course, name, kind, added, note) }
}

public struct Passage: Codable, Equatable, Sendable, Identifiable {
    public var id: ID, material: ID
    /// From 1, in the order of the material.
    public var number: Int
    public var heading: String, page: Int?, text: String
    public init(id: ID = 0, material: ID = 0, number: Int, heading: String = "", page: Int? = nil, text: String) { (self.id, self.material, self.number, self.heading, self.page, self.text) = (id, material, number, heading, page, text) }
}

/// What is known about one side of a card.
public struct Memory: Codable, Equatable, Sendable {
    public enum Phase: String, Codable, Sendable { case new, learning, known, relearning }
    public var phase = Phase.new
    /// Nil until the first answer.
    public var stability: Double?, difficulty: Double?
    public var step = 0
    /// The day of learning of the last answer.
    public var last: Day?
    /// While known: the days until it is due.
    public var interval = 0
    /// While being learned: seconds since 1970 when it comes back, and how long that wait was.
    public var back: Int?, wait: Int?
    /// How often it was answered, and how often it was forgotten after it was known.
    public var count = 0, lapses = 0
    /// Put away until this day.
    public var away: Day?
    public init() {}
    public var due: Day? { phase == .known ? last?.adding(days: interval) : nil }
}

public struct Card: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable { case basic, gap }
    public var id: ID, course: ID, kind: Kind
    /// Of a gap card: the sentence, with the hidden words in double curly brackets.
    public var front: String
    /// Of a gap card: something to add, may be empty.
    public var back: String
    public var frontPicture: ID?, backPicture: ID?
    public var passage: ID?, origin: Origin
    /// Changed by the user after somebody else wrote it.
    public var isChanged = false
    public var tags: [String] = []
    public var isPaused = false
    /// One for each direction that is asked: front to back, and back to front.
    public var memory: [Memory]
    public init(id: ID = 0, course: ID, kind: Kind = .basic, front: String, back: String, both: Bool = false, passage: ID? = nil, origin: Origin = .own, tags: [String] = []) {
        (self.id, self.course, self.kind, self.front, self.back, self.passage, self.origin, self.tags) = (id, course, kind, front, back, passage, origin, tags)
        memory = both && kind == .basic ? [Memory(), Memory()] : [Memory()]
    }
    public var both: Bool { memory.count == 2 }
    public var lapses: Int { memory.map(\.lapses).max() ?? 0 }
    public static let hardAfter = 6
    public var isHard: Bool { lapses >= Self.hardAfter }

    /// What is asked and what is right, of one side.
    public func ask(_ side: Int) -> (text: String, picture: ID?) { kind == .gap ? (Gap.asked(front), frontPicture) : side == 0 ? (front, frontPicture) : (back, backPicture) }
    public func reply(_ side: Int) -> (text: String, picture: ID?) { kind == .gap ? (Gap.answer(front), backPicture) : side == 0 ? (back, backPicture) : (front, frontPicture) }
    /// The text for lists.
    public var title: String { let t = kind == .gap ? Gap.filled(front) : front; return t.isEmpty ? "(a picture)" : t }
}

/// Sentences with `{{hidden}}` words.
public enum Gap {
    static func parts(_ s: String) -> [(text: String, isGap: Bool)] {
        var out: [(String, Bool)] = [], rest = s[...]
        while let a = rest.range(of: "{{"), let b = rest.range(of: "}}", range: a.upperBound..<rest.endIndex) {
            out.append((String(rest[..<a.lowerBound]), false))
            out.append((String(rest[a.upperBound..<b.lowerBound]), true))
            rest = rest[b.upperBound...]
        }
        out.append((String(rest), false))
        return out
    }
    public static func hidden(_ s: String) -> [String] { parts(s).filter(\.isGap).map { $0.text.trimmingCharacters(in: .whitespaces) } }
    public static func asked(_ s: String) -> String { parts(s).map { $0.isGap ? "[ … ]" : $0.text }.joined() }
    public static func filled(_ s: String) -> String { parts(s).map(\.text).joined() }
    public static func answer(_ s: String) -> String { hidden(s).joined(separator: " … ") }
    public static func isRight(_ s: String) -> Bool { let h = hidden(s); return !h.isEmpty && h.allSatisfy { !$0.isEmpty && !$0.contains("{{") } && parts(s).contains { !$0.isGap && $0.text.contains { $0.isLetter || $0.isNumber } } }
    /// Hides the first place where the word stands by itself. Nil when it does not.
    static func hide(_ word: String, in s: String) -> String? {
        guard !word.isEmpty, !s.contains("{{"), !s.contains("}}") else { return nil }
        var from = s.startIndex
        while let r = s.range(of: word, options: [.caseInsensitive], range: from..<s.endIndex) {
            let before = r.lowerBound > s.startIndex ? s[s.index(before: r.lowerBound)] : " ", after = r.upperBound < s.endIndex ? s[r.upperBound] : " "
            let isPart = { (c: Character) in c.isLetter || c.isNumber }
            // 1.5 is one number, not 1 and 5
            let next = r.upperBound < s.endIndex ? s.index(after: r.upperBound) : s.endIndex
            let isNumber = word.last?.isNumber == true && ".,".contains(after) && next < s.endIndex && s[next].isNumber || word.first?.isNumber == true && ".,".contains(before) && r.lowerBound > s.index(after: s.startIndex) && s[s.index(r.lowerBound, offsetBy: -2)].isNumber
            if !isPart(before), !isPart(after), !isNumber { return s.replacingCharacters(in: r, with: "{{" + s[r] + "}}") }
            from = r.upperBound
        }
        return nil
    }
}

public struct Lesson: Codable, Equatable, Sendable, Identifiable {
    public var id: ID, course: ID, title: String, text: String, passage: ID?, origin: Origin, isChanged = false
    public init(id: ID = 0, course: ID, title: String, text: String, passage: ID? = nil, origin: Origin = .own) { (self.id, self.course, self.title, self.text, self.passage, self.origin) = (id, course, title, text, passage, origin) }
}

public struct Pair: Codable, Equatable, Hashable, Sendable {
    public var left: String, right: String
    public init(_ l: String, _ r: String) { (left, right) = (l, r) }
}
public struct Question: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable, CaseIterable { case choice, gap, typed, match, order }
    public var id: ID, course: ID, kind: Kind
    /// Of a gap: the sentence, with one hidden part in double curly brackets.
    public var prompt: String
    /// Typed: every answer that counts. Choice: the right one.
    public var right: [String] = []
    public var wrong: [String] = []
    public var pairs: [Pair] = []
    /// In the right order.
    public var steps: [String] = []
    public var explanation = ""
    public var passage: ID?, origin: Origin, isChanged = false
    public init(id: ID = 0, course: ID, kind: Kind, prompt: String, right: [String] = [], wrong: [String] = [], pairs: [Pair] = [], steps: [String] = [], explanation: String = "", passage: ID? = nil, origin: Origin = .own) {
        (self.id, self.course, self.kind, self.prompt, self.right, self.wrong, self.pairs, self.steps, self.explanation, self.passage, self.origin) = (id, course, kind, prompt, right, wrong, pairs, steps, explanation, passage, origin)
    }
}

/// Something suggested, beside its passage. It is asked nowhere until it is taken.
public struct Draft: Codable, Equatable, Sendable, Identifiable {
    public enum Thing: Codable, Equatable, Sendable { case card(Card), lesson(Lesson), question(Question) }
    public var id: ID, course: ID, passage: ID?, origin: Origin
    /// Why to look twice.
    public var warnings: [String]
    public var thing: Thing
    public init(id: ID = 0, course: ID, passage: ID?, origin: Origin, warnings: [String] = [], thing: Thing) { (self.id, self.course, self.passage, self.origin, self.warnings, self.thing) = (id, course, passage, origin, warnings, thing) }
}

public struct Result: Codable, Equatable, Sendable, Identifiable {
    public var id: ID, course: ID?, at: Int, day: Day, count: Int, right: Int
    /// Close answers that nobody decided, and questions without an answer.
    public var open: Int, missed: Int
    public var isTest: Bool, seconds: Int
    public init(id: ID = 0, course: ID?, at: Int, day: Day, count: Int, right: Int, open: Int, missed: Int, isTest: Bool, seconds: Int) {
        (self.id, self.course, self.at, self.day, self.count, self.right, self.open, self.missed, self.isTest, self.seconds) = (id, course, at, day, count, right, open, missed, isTest, seconds)
    }
}

public struct Settings: Codable, Equatable, Sendable {
    public var newPerDay = 10, duePerDay = 100
    /// Percent that should still be known when a card comes back.
    public var wanted = 90
    public init() {}
}

/// One answer to a card. Never changed afterwards.
public struct Answer: Equatable, Sendable, Identifiable {
    public var id: ID, card: ID, side: Int, at: Int, day: Day, grade: Grade
    /// Before the answer.
    public var phase: Memory.Phase
    /// How likely it was to be known, by the method. Nil for a new one.
    public var chance: Double?
    public var seconds: Int
}
public enum Grade: Int, Codable, Sendable, CaseIterable { case again = 1, hard, good, easy }

/// Answers in pieces, so that one more does not copy millions.
public struct Log: Equatable, Sendable {
    static let size = 1_000
    private(set) var pieces: [[Answer]] = []
    public private(set) var count = 0
    public init() {}
    public mutating func append(_ a: Answer) {
        if pieces.last.map({ $0.count < Self.size }) != true { pieces.append([]) }
        pieces[pieces.count - 1].append(a)
        count += 1
    }
    public var last: Answer? { pieces.last?.last }
    /// The newest first, until `body` says false.
    public func back(_ body: (Answer) -> Bool) { for p in pieces.reversed() { for a in p.reversed() where !body(a) { return } } }
    public var all: [Answer] { pieces.flatMap { $0 } }
    /// The number of pieces at the beginning that are the same in both.
    func same(_ o: Log) -> Int { var n = 0; while n < pieces.count, n < o.pieces.count, pieces[n] == o.pieces[n] { n += 1 }; return n }
}

public struct Document: Equatable, Sendable {
    /// The next free number, for everything.
    public var next: ID = 1
    public var settings = Settings()
    public var courses = Shelf<Course>(), materials = Shelf<Material>(), passages = Shelf<Passage>(), drafts = Shelf<Draft>(), cards = Shelf<Card>(), lessons = Shelf<Lesson>(), questions = Shelf<Question>(), results = Shelf<Result>()
    public var log = Log()
    public init() {}
    public mutating func number() -> ID { defer { next += 1 }; return next }
}
