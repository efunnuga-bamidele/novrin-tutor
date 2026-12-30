import Foundation

/// A quiz or a practice test, made from questions and cards. It changes nothing in the document.
public struct Quiz: Equatable, Sendable {
    public struct Item: Equatable, Sendable, Identifiable {
        public var id: Int, kind: Question.Kind, prompt: String, picture: ID? = nil
        /// Choice.
        public var choices: [String] = [], choice = 0
        /// Typed and gap: all that count, the first is shown.
        public var right: [String] = [], others: [String] = []
        /// Answers of cards whose front differs only in small and capital letters.
        public var near: [String] = []
        /// Matching: `partners` are mixed; `matching[n]` is the right one for `left[n]`.
        public var left: [String] = [], partners: [String] = [], matching: [Int] = []
        /// Order: mixed; `order` are the places of `mixed` in the right order.
        public var mixed: [String] = [], order: [Int] = []
        public var explanation = "", passage: ID?, origin = Origin.own, isChanged = false
        /// The right answer in words.
        public var solution: String {
            switch kind {
            case .choice: choices[choice]
            case .typed, .gap: right.first ?? ""
            case .match: left.indices.map { "\(left[$0]) – \(partners[matching[$0]])" }.joined(separator: "\n")
            case .order: order.enumerated().map { "\($0 + 1). \(mixed[$1])" }.joined(separator: "\n")
            }
        }
    }
    public enum Reply: Equatable, Sendable { case choice(Int), text(String), match([Int?]), order([Int]) }
    public enum Verdict: Equatable, Sendable {
        case right, slip(String), close(String), wrong, missed
        /// The user has decided.
        case decided(Bool)
        public var isRight: Bool? { switch self { case .right, .slip, .decided(true): true; case .wrong, .missed, .decided(false): false; case .close: nil } }
    }
    public private(set) var items: [Item]
    public private(set) var replies: [Reply?], verdicts: [Verdict?]

    public init(_ items: [Item]) { self.items = items; replies = items.map { _ in nil }; verdicts = replies.map { _ in nil } }

    /// Nothing is judged yet; in a test it can be changed until the end.
    public mutating func reply(_ n: Int, _ r: Reply?) { if verdicts.indices.contains(n), verdicts[n] == nil { replies[n] = r } }
    @discardableResult public mutating func judge(_ n: Int, isWord: (String) -> Bool = { _ in false }) -> Verdict {
        if let v = verdicts[n] { return v }
        let v = Self.verdict(items[n], replies[n], isWord)
        verdicts[n] = v
        return v
    }
    public mutating func judgeAll(isWord: (String) -> Bool = { _ in false }) { for n in items.indices { judge(n, isWord: isWord) } }
    /// The user knows better.
    public mutating func decide(_ n: Int, _ isRight: Bool) { if verdicts.indices.contains(n), verdicts[n] != nil { verdicts[n] = .decided(isRight) } }
    public var rightCount: Int { verdicts.count { $0?.isRight == true } }
    public var openCount: Int { verdicts.count { if case .close = $0 { true } else { false } } }
    public var missedCount: Int { verdicts.count { $0 == .missed } }
    public var judged: Int { verdicts.count { $0 != nil } }

    static func verdict(_ q: Item, _ r: Reply?, _ isWord: (String) -> Bool) -> Verdict {
        switch (q.kind, r) {
        case (.choice, .choice(let n)): return n == q.choice ? .right : .wrong
        case (.typed, .text(let s)), (.gap, .text(let s)):
            if s.allSatisfy(\.isWhitespace) { return .missed }
            switch Judge.typed(s, right: q.right, others: q.others, isWord: isWord) { case .right: return .right; case .slip(let s): return .slip(s); case .close(let s): return .close(s); case .wrong:
                // “Polish” and “polish”: the app cannot know which was meant
                if !q.near.isEmpty, case .right = Judge.typed(s, right: q.near) { return .close("This is the answer to a card that differs only in small and capital letters.") }
                return .wrong
            }
        case (.match, .match(let m)): return m.allSatisfy { $0 == nil } ? .missed : m.map { $0 ?? -1 } == q.matching ? .right : .wrong
        case (.order, .order(let o)): return o == q.order ? .right : .wrong
        default: return .missed
        }
    }
    public func result(course: ID?, at: Int, day: Day, isTest: Bool, seconds: Int) -> Result { Result(course: course, at: at, day: day, count: max(1, judged), right: rightCount, open: openCount, missed: missedCount, isTest: isTest, seconds: max(0, seconds)) }

    // MARK: Making one

    /// The same seed gives the same quiz. Drafts are never in it.
    public static func make(_ d: Document, course: ID?, count: Int, kinds: Set<Question.Kind> = Set(Question.Kind.allCases), seed: UInt64) -> Quiz {
        var dice = Dice(seed), items: [Item] = []
        let questions = d.questions.filter { (course == nil || $0.course == course) && kinds.contains($0.kind) }.shuffled(using: &dice)
        let cards = d.cards.filter { (course == nil || $0.course == course) && !$0.isPaused }
        let books = Dictionary(grouping: cards, by: \.course).mapValues(Book.init)
        var mixed = cards.shuffled(using: &dice)[...], own = questions[...], isOwn = !own.isEmpty
        var pairs = kinds.contains(.match) ? books.keys.sorted().compactMap { books[$0]!.pairs(&dice) }[...] : []
        func add(_ i: Item) { var i = i; i.id = items.count; items.append(i) }
        while items.count < count, !own.isEmpty || !mixed.isEmpty {
            // One in eight is a matching question
            if items.count % 8 == 3, let p = pairs.popFirst() { add(p); continue }
            if isOwn || mixed.isEmpty, let q = own.popFirst() { add(item(q, books[q.course], &dice)); isOwn = mixed.isEmpty; continue }
            isOwn = !own.isEmpty
            while let c = mixed.popFirst() { if let i = item(c, books[c.course]!, kinds, &dice) { add(i); break } }
        }
        if items.count < count, let p = pairs.popFirst() { add(p) }
        return Quiz(items)
    }

    /// The cards of a course, ready for looking up.
    private struct Book {
        let cards: [Card]
        /// All backs that are right for a front: exactly this one, and any that looks like it.
        var exact: [String: [String]] = [:], backs: [String: [String]] = [:]
        var all: [(front: String, back: String, plain: String)] = [], like: [String: [Card]] = [:]
        init(_ c: [Card]) {
            cards = c.filter { $0.kind == .basic && !$0.front.isEmpty && !$0.back.isEmpty && $0.frontPicture == nil }
            for x in c where x.kind == .basic && !x.back.isEmpty {
                backs[Self.key(x), default: []].append(x.back)
                exact[Self.exact(x), default: []].append(x.back)
                all.append((Self.key(x), x.back, Words.fold(x.back)))
                like[Self.key(x), default: []].append(x)
            }
        }
        static func key(_ c: Card) -> String { Words.fold(c.front) + (c.frontPicture.map { "#\($0)" } ?? "") }
        /// With accents and capitals: schon and schön, Co and CO are different questions.
        static func exact(_ c: Card) -> String { Words.clean(c.front, most: .max, lines: false).precomposedStringWithCanonicalMapping + (c.frontPicture.map { "#\($0)" } ?? "") }
        /// Answers of other cards that are not also right here.
        func wrong(for front: String, right: [String], _ dice: inout Dice) -> [String] {
            let mine = Set((right + (backs[front] ?? [])).map(Words.fold)), size = right[0].count, hasNumber = right[0].contains(where: \.isNumber)
            var seen = mine, out: [(String, Int)] = []
            guard !all.isEmpty else { return [] }
            let from = Int.random(in: 0..<all.count, using: &dice)
            for k in 0..<min(all.count, 400) {
                let x = all[(from + k) % all.count]
                // “Paris” and “Paris, the capital” would both be right
                guard x.front != front, x.back.count <= 200, !mine.contains(where: { $0.contains(x.plain) || x.plain.contains($0) }), !right.contains(where: { Judge.isSameAmount($0, x.back) }), seen.insert(x.plain).inserted else { continue }
                out.append((x.back, abs(x.back.count - size) + (x.back.contains(where: \.isNumber) == hasNumber ? 0 : 30)))
            }
            return Array(out.sorted { $0.1 < $1.1 }.prefix(8).map(\.0).shuffled(using: &dice).prefix(3))
        }
        func pairs(_ dice: inout Dice) -> Item? {
            var left: [String] = [], right: [String] = [], keys: [String] = [], ends: [String] = [], ids: [Card] = []
            for c in cards.shuffled(using: &dice).prefix(300) where c.front.count <= 80 && c.back.count <= 80 && !c.back.contains("\n") {
                let f = Words.fold(c.front), b = Words.fold(c.back)
                // Each must have only one partner here
                guard !keys.contains(f), !ends.contains(where: { $0.contains(b) || b.contains($0) || Judge.isSameAmount($0, b) }), !(backs[Book.key(c)] ?? []).contains(where: { ends.contains(Words.fold($0)) }), !zip(keys, ends).contains(where: { k, e in (backs[k] ?? []).contains { Words.fold($0) == b } || e == f }) else { continue }
                left.append(c.front); right.append(c.back); keys.append(f); ends.append(b); ids.append(c)
                if left.count == 4 { break }
            }
            guard left.count == 4 else { return nil }
            var i = Item(id: 0, kind: .match, prompt: "Which belong together?")
            i.mix(left, right, &dice)
            i.origin = ids.contains { $0.origin == .model } ? .model : .own
            i.isChanged = ids.allSatisfy { $0.origin != .model || $0.isChanged }
            return i
        }
    }
    private static func item(_ q: Question, _ book: Book?, _ dice: inout Dice) -> Item {
        var i = Item(id: 0, kind: q.kind, prompt: q.prompt, explanation: q.explanation, passage: q.passage, origin: q.origin, isChanged: q.isChanged)
        switch q.kind {
        case .choice: i.choose(q.right[0], q.wrong, &dice)
        case .typed: i.right = q.right
        case .gap: i.prompt = Gap.asked(q.prompt); i.right = Gap.hidden(q.prompt) + q.right
        case .match: i.mix(q.pairs.map(\.left), q.pairs.map(\.right), &dice)
        case .order:
            let places = Array(q.steps.indices)
            var m = places.shuffled(using: &dice)
            if m == places { m.append(m.removeFirst()) }
            i.mixed = m.map { q.steps[$0] }
            i.order = places.map { p in m.firstIndex(of: p)! }
        }
        return i
    }
    private static func item(_ c: Card, _ book: Book, _ kinds: Set<Question.Kind>, _ dice: inout Dice) -> Item? {
        var i = Item(id: 0, kind: .typed, prompt: c.ask(0).text, picture: c.frontPicture, passage: c.passage, origin: c.origin, isChanged: c.isChanged)
        let isShort = { (s: String) in s.count <= 60 && !s.contains("\n") && Words.list(s).count <= 6 }
        if c.kind == .gap {
            let h = Gap.hidden(c.front)
            guard kinds.contains(.gap), h.count == 1, isShort(h[0]) else { return nil }
            i.kind = .gap; i.right = h; i.explanation = c.back
            return i
        }
        guard !c.back.isEmpty else { return nil }
        let key = Book.key(c), exact = Book.exact(c), rights = [c.back] + (book.exact[exact] ?? []).filter { $0 != c.back }
        let wrong = kinds.contains(.choice) && c.back.count <= 200 ? book.wrong(for: key, right: rights, &dice) : []
        let mayType = kinds.contains(.typed) && isShort(c.back)
        if wrong.count >= 2, !mayType || Bool.random(using: &dice) { i.kind = .choice; i.choose(c.back, wrong, &dice); return i }
        guard mayType else { return nil }
        i.right = rights
        let same = Words.plain(c.front)
        i.near = (book.like[key] ?? []).filter { Book.exact($0) != exact && Words.plain($0.front) == same }.map(\.back)
        i.others = book.all.lazy.filter { $0.front != key }.map(\.back) + (book.like[key] ?? []).filter { Words.plain($0.front) != same }.map(\.back)
        return i
    }
}
private extension Quiz.Item {
    mutating func choose(_ right: String, _ wrong: [String], _ dice: inout Dice) {
        let all = ([right] + wrong).enumerated().shuffled(using: &dice)
        choices = all.map(\.element)
        choice = all.firstIndex { $0.offset == 0 }!
    }
    mutating func mix(_ l: [String], _ r: [String], _ dice: inout Dice) {
        let m = Array(r.indices).shuffled(using: &dice)
        left = l
        partners = m.map { r[$0] }
        matching = l.indices.map { p in m.firstIndex(of: p)! }
    }
}

/// The time of a practice test. It goes on while the Mac sleeps, and setting the clock changes nothing.
public struct Stopwatch: Sendable {
    public let limit: Int?
    private let began: ContinuousClock.Instant
    public init(limit: Int?, now: ContinuousClock.Instant = .now) { (self.limit, began) = (limit, now) }
    public func passed(_ now: ContinuousClock.Instant = .now) -> Int { Int(began.duration(to: now).components.seconds) }
    public func left(_ now: ContinuousClock.Instant = .now) -> Int? { limit.map { max(0, $0 - passed(now)) } }
}
