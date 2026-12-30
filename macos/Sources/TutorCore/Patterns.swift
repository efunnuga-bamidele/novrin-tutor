import Foundation

/// Suggestions without a model: what is written in a way that already is a card.
public enum Patterns {
    private static let notTerms: Set<String> = ["note", "notes", "example", "examples", "for example", "warning", "tip", "hint", "important", "remember", "figure", "table", "source", "sources", "see also", "answer", "question", "exercise", "task", "summary", "chapter", "page", "http", "https", "mailto", "file", "this", "that", "it", "he", "she", "they", "we", "you", "i", "there", "here", "what", "which", "who", "these", "those", "one", "all", "both", "each", "some", "most", "many", "another", "other", "result", "reason", "problem", "first", "second", "next", "last"]
    private static let heads: Set<String> = ["term", "terms", "word", "words", "name", "meaning", "definition", "translation", "english", "german", "french", "spanish", "italian", "latin", "country", "capital", "year", "date", "event", "symbol", "element", "question", "answer", "front", "back", "description", "value", "unit", "part", "work", "function", "use", "person", "place", "kind", "type"]

    private static func isTerm(_ s: String) -> Bool {
        let t = Words.fold(s), n = Words.list(s)
        guard (1...6).contains(n.count), s.count <= 60, !notTerms.contains(t), !notTerms.contains(n[0]) || n.count > 1 && n[0].count > 2 && !["this", "that", "these", "those", "there", "here", "what", "which", "each", "some", "most", "many", "figure", "table", "chapter", "page", "another", "one"].contains(n[0]) else { return false }
        return s.contains(where: \.isLetter) && !s.contains { ".!?;\"|".contains($0) }
    }
    private static func groups(_ pattern: String, _ s: String) -> [String]? {
        guard let r = try? NSRegularExpression(pattern: pattern), let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (1..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
    }
    private static func bare(_ line: String) -> (text: String, isItem: Bool, isNumbered: Bool) {
        if line.hasPrefix("• ") { return (String(line.dropFirst(2)), true, false) }
        if let g = groups("^[0-9]{1,3}\\. (.+)$", line) { return (g[0], true, true) }
        return (line, false, false)
    }

    /// Everything that is found in a passage, in its order.
    public static func drafts(_ p: Passage, course: ID, most: Int = 40) -> [Draft] {
        var out: [Draft] = [], seen = Set<String>(), terms: [String] = [], defined = Set<String>()
        func add(_ t: Draft.Thing, key: String) { if out.count < most, seen.insert(Words.fold(key)).inserted { out.append(Draft(course: course, passage: p.id, origin: .pattern, thing: t)) } }
        func card(_ front: String, _ back: String, kind: Card.Kind = .basic) {
            let f = Words.clean(front, most: 1_000), b = Words.clean(back, most: 1_000)
            guard !f.isEmpty, kind == .gap || !b.isEmpty, Words.fold(f) != Words.fold(b) else { return }
            add(.card(Card(course: course, kind: kind, front: f, back: b, passage: p.id, origin: .pattern)), key: f)
        }
        func term(_ t: String, _ meaning: String) { let t = t.trimmingCharacters(in: .whitespaces); terms.append(t); card(t, meaning) }

        let lines = p.text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var n = 0
        while n < lines.count {
            let line = lines[n]
            // A table: lines with the same number of cells
            if line.contains(" | ") {
                var rows: [[String]] = []
                while n < lines.count, case let c = lines[n].components(separatedBy: " | "), c.count > 1, rows.isEmpty || c.count == rows[0].count { rows.append(c.map { $0.trimmingCharacters(in: .whitespaces) }); n += 1 }
                table(rows, card: { card($0, $1, kind: $2) }, term: term)
                continue
            }
            // A list below its line
            let own = bare(line)
            if !own.isItem, n + 2 < lines.count, line.hasSuffix(":") {
                var items: [String] = [], isNumbered = true, k = n + 1
                while k < lines.count, case let b = bare(lines[k]), b.isItem { items.append(b.text); isNumbered = isNumbered && b.isNumbered; k += 1 }
                if items.count >= 2 { list(String(line.dropLast()), items, isNumbered, p, course, add: { add($0, key: $1) }, card: { card($0, $1, kind: $2) }) }
            } else if own.isItem, n == 0, !p.heading.isEmpty {
                var items: [String] = [], isNumbered = true, k = 0
                while k < lines.count, case let b = bare(lines[k]), b.isItem { items.append(b.text); isNumbered = isNumbered && b.isNumbered; k += 1 }
                if items.count >= 2 { list(p.heading, items, isNumbered, p, course, add: { add($0, key: $1) }, card: { card($0, $1, kind: $2) }) }
            }
            if let g = groups("^(.{2,60}?)(?::| –| —| -)\\s+(\\S.{2,})$", own.text), isTerm(g[0]) {
                let meaning = g[1].count <= 400 ? g[1] : Text.sentences(g[1]).first ?? ""
                if (3...400).contains(meaning.count) { term(g[0], meaning); defined.insert(own.text) }
            } else {
                for s in Text.sentences(own.text) {
                    if let g = groups("^(.{10,300}?)\\s+(?:is|are)\\s+(?:called|known as|named)\\s+(?:an?\\s+|the\\s+)?([\\p{L}][\\p{L}\\p{N}' -]{1,50})[.!]?$", s), isTerm(g[1]), !Words.fold(g[0]).hasSuffix(" also") { term(g[1], g[0]); defined.insert(s) } else if let g = groups("^(?:(?:An?|The)\\s+)?([\\p{L}][\\p{L}\\p{N}' -]{1,50}?)\\s+(?:is|are|means|refers to)\\s+((?:an?|the|any|one of)\\s.{8,300}?)[.!]?$", s), isTerm(g[0]), Words.list(g[0]).count <= 4 { term(g[0], g[1]); defined.insert(s) }
                }
            }
            n += 1
        }
        // Gaps: numbers first, then a term of the passage
        for line in lines where !line.contains(" | ") && !defined.contains(bare(line).text) {
            for s in Text.sentences(bare(line).text) where (30...300).contains(s.count) && !defined.contains(s) {
                guard let word = number(s) ?? terms.sorted(by: { $0.count > $1.count }).first(where: { Words.fold(s).contains(Words.fold($0)) }), let g = Gap.hide(word, in: s) else { continue }
                // The hidden word must not stand there a second time
                if Words.fold(Gap.parts(g).filter { !$0.isGap }.map(\.text).joined(separator: " ")).contains(Words.fold(word)) { continue }
                card(g, "", kind: .gap)
            }
        }
        return out
    }
    private static func number(_ s: String) -> String? { groups("(?<![\\p{L}\\p{N}.,-])([0-9]+(?:[.,][0-9]+)*)(?![\\p{L}\\p{N}])", s)?[0] }

    private static func list(_ title: String, _ items: [String], _ isNumbered: Bool, _ p: Passage, _ course: ID, add: (Draft.Thing, String) -> Void, card: (String, String, Card.Kind) -> Void) {
        let title = title.trimmingCharacters(in: .whitespaces)
        guard title.count >= 3, title.count <= 300, items.allSatisfy({ $0.count <= 300 }) else { return }
        if isNumbered, items.count <= Limits.steps, Set(items.map(Words.plain)).count == items.count {
            add(.question(Question(course: course, kind: .order, prompt: "Put these in the right order: \(title)", steps: items, passage: p.id, origin: .pattern)), "order " + title)
        } else if items.count <= 8 { card("\(title): name the \(items.count).", items.map { "• " + $0 }.joined(separator: "\n"), .basic) }
    }
    private static func table(_ rows: [[String]], card: (String, String, Card.Kind) -> Void, term: (String, String) -> Void) {
        guard let head = rows.first, rows.count >= 2 else { return }
        if head.count == 2 {
            let hasNumbers = { (r: [String]) in r[1].contains(where: \.isNumber) }
            let isHead = head.allSatisfy { !heads.isDisjoint(with: Words.list($0)) } || rows.count >= 3 && !hasNumbers(head) && rows.dropFirst().allSatisfy(hasNumbers)
            for r in rows.dropFirst(isHead ? 1 : 0) where !r[0].isEmpty && !r[1].isEmpty { term(r[0], r[1]) }
        } else {
            for r in rows.dropFirst() where !r[0].isEmpty { for k in 1..<head.count where !head[k].isEmpty && !r[k].isEmpty { card("\(r[0]): \(head[k])?", r[k], .basic) } }
        }
    }
}

extension Document {
    /// Those that are not yet a card, a lesson, a question or a draft of the course.
    public func fresh(_ some: [Draft]) -> [Draft] {
        func key(_ t: Draft.Thing) -> String {
            switch t {
            case .card(let c): "card " + Words.fold(c.front)
            case .lesson(let l): "lesson " + Words.fold(l.title + " " + l.text)
            case .question(let q): "question " + Words.fold(q.prompt)
            }
        }
        guard let course = some.first?.course else { return [] }
        var seen = Set(drafts.lazy.filter { $0.course == course }.map { key($0.thing) })
        for c in cards where c.course == course { seen.insert(key(.card(c))) }
        for q in questions where q.course == course { seen.insert(key(.question(q))) }
        for l in lessons where l.course == course { seen.insert(key(.lesson(l))) }
        return some.filter { seen.insert(key($0.thing)).inserted }
    }
}
