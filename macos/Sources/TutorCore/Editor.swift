import Foundation

/// Every change goes through here, is checked, and can be undone.
public struct Editor: Sendable {
    public private(set) var document: Document
    /// Goes up with every change, also with undo and with another file.
    public private(set) var revision: Int
    private struct Step: Sendable { var title: String, before: Document }
    private var past: [Step] = [], future: [Step] = []
    static let most = 100

    /// `document` has been checked.
    public init(_ d: Document = Document(), revision: Int = 0) { (document, self.revision) = (d, revision) }
    public var undoTitle: String? { past.last?.title }
    public var redoTitle: String? { future.last?.title }

    /// What cannot be right is refused, and nothing has changed then.
    @discardableResult public mutating func change<T>(_ title: String, _ body: (inout Document) throws -> T) throws -> T {
        var d = document
        let x = try body(&d)
        guard d != document else { return x }
        try Check.document(d, old: document)
        past.append(Step(title: title, before: document))
        if past.count > Self.most { past.removeFirst(past.count - Self.most) }
        future = []
        document = d
        revision += 1
        return x
    }
    public mutating func undo() -> String? { step(\.past, \.future) }
    public mutating func redo() -> String? { step(\.future, \.past) }
    private mutating func step(_ from: WritableKeyPath<Editor, [Step]>, _ to: WritableKeyPath<Editor, [Step]>) -> String? {
        guard var s = self[keyPath: from].popLast() else { return nil }
        self[keyPath: to].append(Step(title: s.title, before: document))
        s.before.next = max(s.before.next, document.next)
        document = s.before
        revision += 1
        return s.title
    }
}

// MARK: What can be done

extension Document {
    public mutating func addCourse(_ name: String) -> ID { let id = number(); courses.put(Course(id: id, name: Words.clean(name, most: Limits.name, lines: false))); return id }
    public mutating func removeCourse(_ id: ID) {
        courses.remove(id)
        cards.removeAll { $0.course == id }; drafts.removeAll { $0.course == id }; lessons.removeAll { $0.course == id }; questions.removeAll { $0.course == id }
        let gone = Set(materials.filter { $0.course == id }.map(\.id))
        passages.removeAll { gone.contains($0.material) }
        materials.removeAll { $0.course == id }
    }
    @discardableResult public mutating func add(_ text: Text, name: String, course: ID, at: Int) throws -> ID {
        let id = number(), name = Words.clean(name, most: Limits.name, lines: false)
        let letters = passages.reduce(0) { $0 + $1.text.utf8.count } + text.passages.reduce(0) { $0 + $1.text.utf8.count }
        guard letters <= Limits.allLetters else { throw Refusal("All material together may have at most 40 million letters. Remove some first.") }
        guard !text.passages.isEmpty else { throw Refusal("There are no words in it.") }
        materials.put(Material(id: id, course: course, name: name.isEmpty ? "Material" : name, kind: text.kind, added: at, note: text.note))
        for var p in text.passages { p.id = number(); p.material = id; passages.put(p) }
        return id
    }
    /// Passages that a card, lesson, question or draft uses stay.
    public mutating func removeMaterial(_ id: ID) {
        guard var m = materials[id: id] else { return }
        m.isRemoved = true
        materials.put(m)
        drafts.removeAll { d in d.passage.flatMap { passages[id: $0]?.material } == id }
        sweep()
    }
    /// Takes away what belongs to removed material and is used by nothing any more.
    mutating func sweep() {
        let gone = Set(materials.filter(\.isRemoved).map(\.id))
        guard !gone.isEmpty else { return }
        var used = Set<ID>()
        for c in cards { if let p = c.passage { used.insert(p) } }
        for c in drafts { if let p = c.passage { used.insert(p) } }
        for c in lessons { if let p = c.passage { used.insert(p) } }
        for c in questions { if let p = c.passage { used.insert(p) } }
        passages.removeAll { gone.contains($0.material) && !used.contains($0.id) }
        let left = Set(passages.map(\.material))
        materials.removeAll { $0.isRemoved && !left.contains($0.id) }
    }
    public func passages(of material: ID) -> [Passage] { passages.filter { $0.material == material }.sorted { $0.number < $1.number } }
    /// Where a passage stands, in words.
    public func place(_ passage: ID?) -> String? {
        guard let p = passage.flatMap({ passages[id: $0] }), let m = materials[id: p.material] else { return nil }
        return [m.name, p.page.map { "page \($0)" }, p.heading.isEmpty ? (p.page == nil ? "passage \(p.number)" : nil) : p.heading].compactMap(\.self).joined(separator: ", ")
    }

    @discardableResult public mutating func put(_ c: Card) -> ID { var c = c; if c.id == 0 { c.id = number() }; cards.put(c); return c.id }
    @discardableResult public mutating func put(_ l: Lesson) -> ID { var l = l; if l.id == 0 { l.id = number() }; lessons.put(l); return l.id }
    @discardableResult public mutating func put(_ q: Question) -> ID { var q = q; if q.id == 0 { q.id = number() }; questions.put(q); return q.id }
    @discardableResult public mutating func put(_ d: Draft) -> ID { var d = d; if d.id == 0 { d.id = number() }; drafts.put(d); return d.id }
    public mutating func removeCards(_ ids: Set<ID>) { cards.removeAll { ids.contains($0.id) }; sweep() }
    public mutating func removeLesson(_ id: ID) { lessons.remove(id); sweep() }
    public mutating func removeQuestion(_ id: ID) { questions.remove(id); sweep() }
    public mutating func removeDrafts(_ ids: Set<ID>) { drafts.removeAll { ids.contains($0.id) }; sweep() }
    /// The user takes a draft as it is, or as they changed it. Who wrote it stays known.
    public mutating func take(_ id: ID, as changed: Draft.Thing? = nil) throws {
        guard let d = drafts[id: id] else { throw Refusal("This draft is not there any more.") }
        // Only other words count as changed, not a tag or a second direction
        let isChanged = switch (d.thing, changed) {
        case (_, nil): false
        case (.card(let a), .card(let b)): a.front != b.front || a.back != b.back || a.kind != b.kind
        case (.lesson(let a), .lesson(let b)): a.title != b.title || a.text != b.text
        default: changed != d.thing
        }
        switch changed ?? d.thing {
        case .card(var c): (c.id, c.origin, c.isChanged, c.course, c.passage) = (0, d.origin, isChanged, d.course, d.passage); put(c)
        case .lesson(var l): (l.id, l.origin, l.isChanged, l.course, l.passage) = (0, d.origin, isChanged, d.course, d.passage); put(l)
        case .question(var q): (q.id, q.origin, q.isChanged, q.course, q.passage) = (0, d.origin, isChanged, d.course, d.passage); put(q)
        }
        drafts.remove(id)
    }

    // MARK: Learning

    public mutating func answer(_ s: Side, _ g: Grade, day: Day, at: Int, seconds: Int) throws {
        guard var c = cards[id: s.card], c.memory.indices.contains(s.side) else { throw Refusal("This card is not there any more.") }
        let m = c.memory[s.side]
        c.memory[s.side] = Method(wanted: settings.wanted).after(m, g, day: day, at: at, seed: Method.seed(s.card, s.side))
        cards.put(c)
        log.append(Answer(id: number(), card: s.card, side: s.side, at: at, day: max(day, m.last ?? day), grade: g, phase: m.phase, chance: Method.chance(m, on: day), seconds: min(max(seconds, 0), 86_400)))
    }
    public mutating func putAway(_ card: ID, until: Day) { guard var c = cards[id: card] else { return }; for n in c.memory.indices { c.memory[n].away = until }; cards.put(c) }
    public mutating func pause(_ ids: Set<ID>, _ isPaused: Bool) { for i in ids { if var c = cards[id: i] { c.isPaused = isPaused; cards.put(c) } } }
    /// Begins again with a card. What was answered stays in the record.
    public mutating func forget(_ card: ID) { guard var c = cards[id: card] else { return }; c.memory = c.memory.map { _ in Memory() }; cards.put(c) }
    /// Cards that were answered while the clock was far ahead would sleep for years. How many were put right.
    public mutating func mendClock(today: Day) -> Int {
        var n = 0
        for c in cards.all where c.memory.contains(where: { ($0.last?.number ?? 0) > today.number + 1 || ($0.away?.number ?? 0) > today.number + 1 }) {
            var c = c
            for k in c.memory.indices { if let l = c.memory[k].last, l.number > today.number + 1 { c.memory[k].last = today }; if let a = c.memory[k].away, a.number > today.number + 1 { c.memory[k].away = nil } }
            cards.put(c)
            n += 1
        }
        return n
    }
}
