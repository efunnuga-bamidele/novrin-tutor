import Foundation

extension Shelf {
    /// What is new or different in `new`, and what is gone.
    static func compare(_ old: Shelf, _ new: Shelf, changed: (T) throws -> Void, gone: (T) throws -> Void) rethrows {
        if old == new { return }
        var a = 0, b = 0
        while a < old.count || b < new.count {
            if b == new.count || a < old.count && old[a].id < new[b].id { try gone(old[a]); a += 1 } else if a == old.count || new[b].id < old[a].id { try changed(new[b]); b += 1 } else { if old[a] != new[b] { try changed(new[b]) }; a += 1; b += 1 }
        }
    }
}

/// What must be true of the data, for the forms, for every change and for every file.
public enum Check {
    private static func text(_ s: String, _ what: String, most: Int = Limits.text, mayBeEmpty: Bool = false) throws(Refusal) {
        if !mayBeEmpty, s.allSatisfy(\.isWhitespace) { throw Refusal("\(what) is empty.") }
        if s.utf8.count > most, s.count > most { throw Refusal("\(what) is too long. At most \(most) letters fit.") }
        if s.utf8.contains(0) { throw Refusal("\(what) has a sign in it that cannot be used.") }
    }
    private static func number(_ id: ID) throws(Refusal) { guard (1...Limits.id).contains(id) else { throw Refusal("Something has a wrong number.") } }

    public static func course(_ c: Course) throws(Refusal) { try number(c.id); try text(c.name, "The name", most: Limits.name) }
    static func material(_ m: Material) throws(Refusal) { try number(m.id); try text(m.name, "The name", most: Limits.name); try text(m.note ?? "", "The note", mayBeEmpty: true) }
    static func passage(_ p: Passage) throws(Refusal) {
        try number(p.id)
        try text(p.text, "A passage"); try text(p.heading, "A heading", most: Limits.name, mayBeEmpty: true)
        guard p.number >= 1, p.page.map({ $0 >= 1 }) ?? true else { throw Refusal("A passage has a wrong number.") }
    }
    static func memory(_ m: Memory) throws(Refusal) {
        let isSeen = m.stability != nil
        guard isSeen == (m.difficulty != nil), isSeen == (m.last != nil), isSeen == (m.phase != .new), m.stability.map({ $0.isFinite && $0 > 0 && $0 < 1e9 }) ?? true, m.difficulty.map({ $0 >= 1 && $0 <= 10 }) ?? true,
              (0...Method.longest).contains(m.interval), (m.phase == .known) == (m.interval > 0), (m.phase == .learning || m.phase == .relearning) == (m.back != nil), (0...10).contains(m.step), m.count >= (isSeen ? 1 : 0), m.count < Limits.id, (0...m.count).contains(m.lapses) else { throw Refusal("What is known about a card does not fit together.") }
    }
    public static func card(_ c: Card, isDraft: Bool = false) throws(Refusal) {
        if !isDraft { try number(c.id) }
        try text(c.front, "The front", mayBeEmpty: c.frontPicture != nil && c.kind == .basic)
        try text(c.back, "The back", mayBeEmpty: c.backPicture != nil || c.kind == .gap)
        if c.kind == .gap, !Gap.isRight(c.front) { throw Refusal("Put the words that are to be hidden in double curly brackets, like this: Water boils at {{100}} degrees.") }
        guard (1...2).contains(c.memory.count), c.kind == .basic || c.memory.count == 1 else { throw Refusal("The card has a wrong number of sides.") }
        guard c.tags.count <= Limits.tags else { throw Refusal("A card can have at most \(Limits.tags) tags.") }
        for t in c.tags { try text(t, "A tag", most: Limits.name) }
        for m in c.memory { try memory(m) }
        if isDraft, c.memory.contains(where: { $0.phase != .new }) { throw Refusal("A draft was never asked.") }
    }
    public static func lesson(_ l: Lesson, isDraft: Bool = false) throws(Refusal) { if !isDraft { try number(l.id) }; try text(l.title, "The title", most: Limits.name); try text(l.text, "The lesson", most: Limits.lesson) }
    public static func question(_ q: Question, isDraft: Bool = false) throws(Refusal) {
        if !isDraft { try number(q.id) }
        try text(q.prompt, "The question"); try text(q.explanation, "The explanation", mayBeEmpty: true)
        for s in q.right + q.wrong + q.steps + q.pairs.flatMap({ [$0.left, $0.right] }) { try text(s, "An answer", most: 1_000) }
        func distinct(_ s: [String]) -> Bool { Set(s.map(Words.plain)).count == s.count }
        switch q.kind {
        case .choice:
            guard q.right.count == 1 else { throw Refusal("Exactly one answer must be the right one.") }
            guard (1..<Limits.choices).contains(q.wrong.count) else { throw Refusal("Give one to \(Limits.choices - 1) wrong answers.") }
            guard distinct(q.right + q.wrong) else { throw Refusal("Two of the answers are the same.") }
        case .typed: guard (1...20).contains(q.right.count) else { throw Refusal("Say which answer is right.") }
        case .gap: guard Gap.isRight(q.prompt), Gap.hidden(q.prompt).count == 1 else { throw Refusal("Put the one part that is to be hidden in double curly brackets, like this: Water boils at {{100}} degrees.") }; guard q.right.count <= 20 else { throw Refusal("There are too many answers.") }
        case .match:
            guard (2...Limits.choices).contains(q.pairs.count) else { throw Refusal("Give 2 to \(Limits.choices) pairs.") }
            guard distinct(q.pairs.map(\.left)), distinct(q.pairs.map(\.right)) else { throw Refusal("Two of the pairs have the same text, so there would be two right ways.") }
        case .order:
            guard (2...Limits.steps).contains(q.steps.count) else { throw Refusal("Give 2 to \(Limits.steps) steps.") }
            guard distinct(q.steps) else { throw Refusal("Two of the steps are the same.") }
        }
    }
    static func draft(_ d: Draft) throws(Refusal) {
        try number(d.id)
        guard d.origin != .own, d.warnings.count <= 10 else { throw Refusal("A draft is not right.") }
        switch d.thing {
        case .card(let c): try card(c, isDraft: true); guard c.origin == d.origin, c.course == d.course, c.passage == d.passage else { throw Refusal("A draft does not say who wrote it.") }
        case .lesson(let l): try lesson(l, isDraft: true); guard l.origin == d.origin, l.course == d.course, l.passage == d.passage else { throw Refusal("A draft does not say who wrote it.") }
        case .question(let q): try question(q, isDraft: true); guard q.origin == d.origin, q.course == d.course, q.passage == d.passage else { throw Refusal("A draft does not say who wrote it.") }
        }
    }
    static func result(_ r: Result) throws(Refusal) {
        try number(r.id)
        guard r.count >= 1, r.right >= 0, r.open >= 0, r.missed >= 0, r.right + r.open + r.missed <= r.count, r.seconds >= 0 else { throw Refusal("The result of a quiz is not right.") }
    }
    static func settings(_ s: Settings) throws(Refusal) {
        guard (0...1_000).contains(s.newPerDay), (0...10_000).contains(s.duePerDay), (80...95).contains(s.wanted) else { throw Refusal("A setting is outside of what is possible.") }
    }
    static func answer(_ a: Answer) throws(Refusal) {
        try number(a.id); try number(a.card)
        guard (0...1).contains(a.side), a.chance.map({ $0 >= 0 && $0 <= 1 }) ?? true, (0...86_400).contains(a.seconds) else { throw Refusal("A record of learning is not right.") }
    }

    /// The whole document, or only what is different from `old`, which was right.
    public static func document(_ d: Document, old: Document = Document()) throws(Refusal) {
        do {
            try settings(d.settings)
            func most(_ n: Int, _ of: Int, _ what: String) throws { if n > of { throw Refusal("There would be more than \(of.formatted()) \(what).") } }
            try most(d.courses.count, Limits.courses, "courses"); try most(d.materials.count, Limits.materials, "pieces of material"); try most(d.cards.count, Limits.cards, "cards")
            try most(d.drafts.count, Limits.drafts, "drafts"); try most(d.questions.count, Limits.questions, "questions"); try most(d.lessons.count, Limits.lessons, "lessons"); try most(d.log.count, Limits.answers, "answers"); try most(d.results.count, Limits.results, "results")
            var isGone = false, top = 0
            func course(_ id: ID) throws { guard d.courses[id: id] != nil else { throw Refusal("Something belongs to a course that is not there.") } }
            func passage(_ id: ID?) throws { if let id { guard d.passages[id: id] != nil else { throw Refusal("Something names a passage that is not there.") } } }
            try Shelf.compare(old.courses, d.courses) { try Check.course($0); top = max(top, $0.id) } gone: { _ in isGone = true }
            try Shelf.compare(old.materials, d.materials) { try material($0); try course($0.course); top = max(top, $0.id) } gone: { _ in isGone = true }
            try Shelf.compare(old.passages, d.passages) { try Check.passage($0); guard d.materials[id: $0.material] != nil else { throw Refusal("A passage belongs to no material.") }; top = max(top, $0.id) } gone: { _ in isGone = true }
            func cardLinks(_ c: Card) throws { try course(c.course); try passage(c.passage) }
            func draftLinks(_ x: Draft) throws { try course(x.course); try passage(x.passage) }
            func lessonLinks(_ x: Lesson) throws { try course(x.course); try passage(x.passage) }
            func questionLinks(_ x: Question) throws { try course(x.course); try passage(x.passage) }
            try Shelf.compare(old.cards, d.cards) { try card($0); try cardLinks($0); top = max(top, $0.id) } gone: { _ in }
            try Shelf.compare(old.drafts, d.drafts) { try draft($0); try draftLinks($0); top = max(top, $0.id) } gone: { _ in }
            try Shelf.compare(old.lessons, d.lessons) { try lesson($0); try lessonLinks($0); top = max(top, $0.id) } gone: { _ in }
            try Shelf.compare(old.questions, d.questions) { try question($0); try questionLinks($0); top = max(top, $0.id) } gone: { _ in }
            try Shelf.compare(old.results, d.results) { try result($0); top = max(top, $0.id) } gone: { _ in }
            if isGone {
                for m in d.materials { try course(m.course) }
                for p in d.passages where d.materials[id: p.material] == nil { throw Refusal("A passage belongs to no material.") }
                try d.cards.forEach(cardLinks); try d.drafts.forEach(draftLinks); try d.lessons.forEach(lessonLinks); try d.questions.forEach(questionLinks)
            }
            for p in d.log.pieces.dropFirst(d.log.same(old.log)) { for a in p { try answer(a); top = max(top, a.id) } }
            guard d.next > top, d.next <= Limits.id else { throw Refusal("The numbers of the things do not fit together.") }
        } catch let r as Refusal { throw r } catch { throw Refusal(error.localizedDescription) }
    }
}
