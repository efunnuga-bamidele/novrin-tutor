import Foundation

public struct Side: Hashable, Sendable {
    public let card: ID, side: Int
    public init(_ c: ID, _ s: Int) { (card, side) = (c, s) }
}

/// What there is to do on a day. Made anew from the document each time, so nothing can get out of step.
public struct Plan: Equatable, Sendable {
    /// Being learned, and their minutes are over.
    public var steps: [Side] = []
    /// Being learned, with the time when they come back; the next one first.
    public var waiting: [Wait] = []
    public struct Wait: Equatable, Sendable { public let side: Side, at: Int }
    public var due: [Side] = [], fresh: [Side] = []
    /// More than the limits of the day allow.
    public var dueBeyond = 0, freshBeyond = 0
    /// Answers given today, and different cards.
    public var answered = 0, cards = 0
    public var isDone: Bool { steps.isEmpty && due.isEmpty && fresh.isEmpty }
    public var left: Int { steps.count + due.count + fresh.count }

    public struct More: Equatable, Sendable { public var due = 0, fresh = 0; public init() {} }

    /// `course` nil means all of them.
    public init(_ d: Document, day: Day, now: Int, course: ID? = nil, more: More = More()) {
        var newToday = 0, dueToday = 0, seen = Set<ID>()
        d.log.back { a in
            if a.day == day {
                answered += 1
                seen.insert(a.card)
                if a.phase == .new { newToday += 1 } else if a.phase == .known { dueToday += 1 }
            }
            // The clock may have been set back in between
            return a.day.number >= day.number - 2
        }
        cards = seen.count
        var dueAll: [(Side, Double)] = [], freshAll: [Side] = []
        for c in d.cards.all where !c.isPaused && (course == nil || c.course == course) {
            // Only one side of a card each day
            var isTaken = c.memory.count > 1 && c.memory.contains { $0.last == day }
            for (n, m) in c.memory.enumerated() {
                // A day far ahead comes from a wrong clock
                if let a = m.away, a > day, a.number <= day.number + 1 { continue }
                let s = Side(c.id, n)
                switch m.phase {
                case .learning, .relearning: if Self.isBack(m, now) { steps.append(s) } else { waiting.append(Wait(side: s, at: m.back ?? now)) }; isTaken = true
                case .known: if !isTaken, let due = m.due, due <= day { dueAll.append((s, Method.chance(m, on: day) ?? 0)); isTaken = true }
                case .new: if !isTaken { freshAll.append(s); isTaken = true }
                }
            }
        }
        dueAll.sort { ($0.1, $0.0.card, $0.0.side) < ($1.1, $1.0.card, $1.0.side) }
        let dueRoom = max(0, d.settings.duePerDay - dueToday + more.due), freshRoom = max(0, d.settings.newPerDay - newToday + more.fresh)
        due = dueAll.prefix(dueRoom).map(\.0)
        fresh = Array(freshAll.prefix(freshRoom))
        (dueBeyond, freshBeyond) = (dueAll.count - due.count, freshAll.count - fresh.count)
        steps.sort { (d.cards[id: $0.card]?.memory[$0.side].back ?? 0, $0.card) < (d.cards[id: $1.card]?.memory[$1.side].back ?? 0, $1.card) }
        waiting.sort { ($0.at, $0.side.card) < ($1.at, $1.side.card) }
    }
    /// The minutes are over, or the clock was set back so far that they would never be.
    static func isBack(_ m: Memory, _ now: Int) -> Bool { guard let b = m.back else { return true }; return b <= now || b - now > (m.wait ?? 0) }

    public func holds(_ s: Side) -> Bool { steps.contains(s) || due.contains(s) || fresh.contains(s) || waiting.contains { $0.side == s } }
    /// New ones are spread evenly among the due ones.
    public var next: Side? {
        if let s = steps.first { return s }
        guard let f = fresh.first else { return due.first }
        guard let d = due.first else { return f }
        return answered % ((due.count + fresh.count) / fresh.count + 1) == 0 && answered > 0 ? f : d
    }
}

/// What is known, honestly.
public struct Progress: Equatable, Sendable {
    public var fresh = 0, learning = 0, known = 0, paused = 0, total = 0
    /// Seen at least once, and how many of them would probably be known now.
    public var seen = 0, expected = 0.0
    /// Due cards that were asked in the last 30 days, and how many were known.
    public var asked = 0, remembered = 0
    /// Due today (with everything late) and on each of the next 13 days.
    public var coming = [Int](repeating: 0, count: 14)
    /// Days until it would fall below the wanted chance.
    public static let firm = 21
    public init(_ d: Document, day: Day, course: ID? = nil) {
        var mine = Set<ID>()
        let method = Method(wanted: d.settings.wanted)
        for c in d.cards.all where course == nil || c.course == course {
            if course != nil { mine.insert(c.id) }
            for m in c.memory {
                total += 1
                if let r = Method.chance(m, on: day) { seen += 1; expected += r }
                if c.isPaused { paused += 1; continue }
                switch m.phase {
                case .new: fresh += 1
                case .learning, .relearning: learning += 1; coming[0] += 1
                case .known:
                    if method.days(m.stability ?? 0) >= Self.firm { known += 1 } else { learning += 1 }
                    if let x = m.due { let n = max(0, x.number - day.number); if n < 14 { coming[n] += 1 } }
                }
            }
        }
        d.log.back { a in
            if a.phase == .known, a.day <= day, a.day.number > day.number - 30, course == nil || mine.contains(a.card) { asked += 1; if a.grade != .again { remembered += 1 } }
            return a.day.number > day.number - 32
        }
    }
}
