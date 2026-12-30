import Foundation

/// A list from another program, understood as well as possible. The user sees and corrects it before anything is added.
public struct Incoming: Equatable, Sendable {
    public enum Role: String, CaseIterable, Sendable, Identifiable {
        case skip, front, back, extra, tags, kind, both, writer
        public var id: String { rawValue }
        public var title: String { switch self { case .skip: "Leave out"; case .front: "Front"; case .back: "Back"; case .extra: "More for the back"; case .tags: "Tags"; case .kind: "Kind of card"; case .both: "Both directions"; case .writer: "Written by" } }
    }
    public private(set) var rows: [[String]]
    public private(set) var head: [String]?
    public var roles: [Role]
    public var isHTML: Bool
    /// The first line names the columns.
    public var hasHead: Bool { didSet { if hasHead != oldValue { if hasHead { head = rows.isEmpty ? nil : rows.removeFirst() } else if let h = head { rows.insert(h, at: 0); head = nil } } } }
    public let isAnki: Bool
    private var tagsForAll: [String] = [], notetype = ""
    public var note: String?

    public init(_ data: Data) throws {
        guard data.count <= Limits.list else { throw Refusal("The list is larger than 20 MB.") }
        guard !data.isEmpty else { throw Refusal("The file is empty.") }
        // Anki writes what it is in the first lines
        var body = data, keys: [String: String] = [:], isPlain = false
        if body.starts(with: [0xEF, 0xBB, 0xBF]) { body = body.dropFirst(3) }
        while body.first == 35, let end = body.firstIndex(of: 10) ?? Optional(body.endIndex) {
            let line = String(decoding: body[body.startIndex..<end], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let c = line.firstIndex(of: ":"), case let k = line[line.index(after: line.startIndex)..<c].lowercased(), ["separator", "html", "tags", "columns", "notetype", "deck", "notetype column", "deck column", "tags column", "guid column", "if matches"].contains(k) else { break }
            keys[k] = line[line.index(after: c)...].trimmingCharacters(in: .whitespaces)
            isPlain = true
            body = end < body.endIndex ? body[body.index(after: end)...] : Data()
        }
        isAnki = isPlain
        let signs = ["comma": ",", "semicolon": ";", "tab": "\t", "space": " ", "pipe": "|", "colon": ":"]
        let sign = keys["separator"].map { signs[$0.lowercased()] ?? ($0 == "\\t" ? "\t" : $0) }
        let t = try CSV(Data(body), separator: sign.flatMap { $0.utf8.count == 1 ? $0 : nil })
        guard t.columns > 0 else { throw Refusal("There are no lines with text in it.") }
        let width = t.columns
        rows = t.rows.map { $0.cells + [String](repeating: "", count: width - $0.cells.count) }
        note = t.isOpen ? "The quotation marks in the file are not right. Look closely at the preview." : nil
        roles = [Role](repeating: .skip, count: width)
        isHTML = keys["html"].map { $0.lowercased() == "true" } ?? rows.prefix(500).contains { $0.contains { $0.range(of: "<(br|div|b|i|u|img|span|p)\\b[^>]*>|&nbsp;", options: [.regularExpression, .caseInsensitive]) != nil } }
        hasHead = false
        notetype = keys["notetype"] ?? ""
        tagsForAll = (keys["tags"] ?? "").split(separator: " ").map(String.init)
        var isTaken = Set<Int>()
        for (k, r) in [("notetype column", Role.kind), ("deck column", .skip), ("tags column", .tags), ("guid column", .skip)] { if let n = keys[k].flatMap({ Int($0) }), (1...width).contains(n) { roles[n - 1] = r; isTaken.insert(n - 1) } }
        if !isAnki, let first = rows.first, rows.count > 1 {
            let known = first.map(Self.role)
            if known.contains(.front), known.contains(.back) { roles = known.map { $0 ?? .skip }; hasHead = true; head = rows.removeFirst(); return }
        }
        let free = (0..<width).filter { k in !isTaken.contains(k) && !rows.allSatisfy { $0[k].isEmpty } }
        if let f = free.first { roles[f] = .front }
        if free.count > 1 { roles[free[1]] = .back }
    }
    private static func role(_ s: String) -> Role? {
        switch Words.fold(s) {
        case "front", "question", "term", "word", "vorderseite", "frage", "begriff", "wort": .front
        case "back", "answer", "definition", "meaning", "translation", "ruckseite", "antwort", "bedeutung", "ubersetzung": .back
        case "tags", "tag", "schlagworte": .tags
        case "kind", "type", "art": .kind
        case "both directions": .both
        case "written by": .writer
        default: nil
        }
    }
    public struct Outcome: Equatable, Sendable {
        public var cards: [Card] = []
        /// Lines without a front or back; already there; cut because they were too long. Pictures and sounds that are not in such a file.
        public var bad = 0, same = 0, cut = 0, media = 0
        public init() {}
    }
    /// The cards that would be added.
    public func outcome(course: ID, in d: Document) -> Outcome {
        var out = Outcome(), seen = Set(d.cards.lazy.filter { $0.course == course }.map(Self.key))
        let columns = { (r: Role) in roles.indices.filter { roles[$0] == r } }
        let fronts = columns(.front), backs = columns(.back) + columns(.extra), tagged = columns(.tags), kinds = columns(.kind), boths = columns(.both), writers = columns(.writer)
        for r in rows {
            func join(_ c: [Int], most: Int = Limits.text) -> String {
                Words.clean(c.map { k in
                    var s = r[k]
                    if isHTML { let (t, n) = HTML.card(s); s = t; out.media += n }
                    let bare = s.replacingOccurrences(of: "\\[sound:[^\\]]*\\]", with: "", options: .regularExpression)
                    if bare != s { out.media += s.components(separatedBy: "[sound:").count - 1 }
                    return Words.clean(bare, most: .max)
                }.filter { !$0.isEmpty }.joined(separator: "\n"), most: .max)
            }
            var front = join(fronts), back = join(backs)
            if front.count > Limits.text || back.count > Limits.text { out.cut += 1; front = String(front.prefix(Limits.text)); back = String(back.prefix(Limits.text)) }
            let kind = Words.fold(kinds.map { r[$0] }.joined(separator: " ") + " " + notetype)
            // Who wrote it stays known on the way through a list
            let by = writers.map { Words.fold(r[$0]) }.joined(separator: " "), marked = (tagged.map { Words.fold(r[$0]) } + tagsForAll.map(Words.fold)).joined(separator: " ")
            let isModel = by.contains("model") || marked.contains(Exchange.mark), isChanged = by.contains("changed") || marked.contains(Exchange.mark + "-changed")
            let tags = Array(Set((tagged.flatMap { r[$0].split { c in c == " " || c == "," || c == ";" }.map(String.init) } + tagsForAll).map { Words.clean($0, most: Limits.name, lines: false) }.filter { !$0.isEmpty && !$0.hasPrefix(Exchange.mark) })).sorted().prefix(Limits.tags)
            let isBoth = kind.contains("reversed") || boths.contains { ["yes", "1", "true"].contains(Words.fold(r[$0])) }
            func add(_ c: Card) {
                var c = c
                if isModel { (c.origin, c.isChanged) = (.model, isChanged) }
                guard (try? Check.card(c, isDraft: true)) != nil else { out.bad += 1; return }
                if seen.insert(Self.key(c)).inserted { out.cards.append(c) } else { out.same += 1 }
            }
            let gaps = Self.cloze(front)
            if !gaps.isEmpty { for g in gaps { add(Card(course: course, kind: .gap, front: g, back: back, origin: .imported, tags: Array(tags))) } } else if (kind.contains("gap") || back.isEmpty) && Gap.isRight(front) { add(Card(course: course, kind: .gap, front: front, back: back, origin: .imported, tags: Array(tags))) } else { add(Card(course: course, front: front, back: back, both: isBoth, origin: .imported, tags: Array(tags))) }
        }
        return out
    }
    private static func key(_ c: Card) -> String { c.kind.rawValue + "\u{1}" + Words.plain(c.front) + "\u{1}" + Words.plain(c.back) }
    /// Anki's `{{c1::word::hint}}`: a card for each number, with the others filled in.
    static func cloze(_ s: String) -> [String] {
        guard s.contains("{{c"), let r = try? NSRegularExpression(pattern: "\\{\\{c([0-9]{1,3})::(.*?)\\}\\}", options: .dotMatchesLineSeparators) else { return [] }
        let all = r.matches(in: s, range: NSRange(s.startIndex..., in: s)).compactMap { m -> (Range<String.Index>, Int, String, String?)? in
            guard let whole = Range(m.range, in: s), let n = Range(m.range(at: 1), in: s).flatMap({ Int(s[$0]) }), let t = Range(m.range(at: 2), in: s) else { return nil }
            let p = s[t].components(separatedBy: "::")
            return (whole, n, p[0].replacingOccurrences(of: "{{", with: "").trimmingCharacters(in: .whitespaces), p.count > 1 ? p[1] : nil)
        }
        return Set(all.map(\.1)).sorted().map { n in
            var out = "", at = s.startIndex
            for (range, k, text, hint) in all { out += s[at..<range.lowerBound]; out += k == n ? "{{\(text)}}" + (hint.map { " (\($0))" } ?? "") : text; at = range.upperBound }
            return out + s[at...]
        }
    }
}

public enum Exchange {
    /// A tag for Anki, and for the way back.
    static let mark = "written-by-model"
    private static let signs = Set("=+-@\t\r\n＝＋－＠".unicodeScalars)
    /// Would a table program take it for a formula?
    private static func isRisky(_ s: Substring) -> Bool {
        if let b = s.utf8.first, (48...57).contains(b) || (65...90).contains(b) || (97...122).contains(b) { return false }
        guard let c = s.drop(while: { $0 == "'" }).unicodeScalars.first(where: { !$0.properties.isWhitespace || signs.contains($0) }) else { return false }
        return signs.contains(c)
    }
    static func safe(_ s: String) -> String { isRisky(s[...]) ? "'" + s : s }
    /// The other way, so that a text comes back as it was.
    static func unsafed(_ s: String) -> String { s.first == "'" && isRisky(s.dropFirst()) ? String(s.dropFirst()) : s }
    private static func quoted(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }

    /// For table programs, and for this app. Without pictures and without the learning record.
    public static func table(_ cards: [Card], _ d: Document) -> Data {
        var out = "Front,Back,Kind,Both directions,Tags,Course,Source,Written by\r\n"
        for c in cards { out += [c.front, c.back, c.kind == .gap ? "gap" : "card", c.both ? "yes" : "no", c.tags.map { $0.replacingOccurrences(of: " ", with: "_") }.joined(separator: " "), d.courses[id: c.course]?.name ?? "", d.place(c.passage) ?? "", c.origin != .model ? "" : c.isChanged ? "Apple's model, changed by the user" : "Apple's model"].map { quoted(safe($0)) }.joined(separator: ",") + "\r\n" }
        return Data([0xEF, 0xBB, 0xBF]) + Data(out.utf8)
    }
    /// Anki's “Notes in Plain Text”.
    public static func anki(_ cards: [Card], _ d: Document) -> Data {
        func html(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\n", with: "<br>").replacingOccurrences(of: "\t", with: " ") }
        var out = "#separator:tab\n#html:true\n#notetype column:1\n#deck column:2\n#tags column:5\n"
        for c in cards {
            let front = c.kind == .gap ? Gap.parts(c.front).map { $0.isGap ? "{{c1::\(html($0.text))}}" : html($0.text) }.joined() : html(c.front)
            out += [c.kind == .gap ? "Cloze" : c.both ? "Basic (and reversed card)" : "Basic", html(d.courses[id: c.course]?.name ?? ""), front, html(c.back), (c.tags + (c.origin != .model ? [] : [c.isChanged ? mark + "-changed" : mark])).map { $0.replacingOccurrences(of: " ", with: "_") }.joined(separator: " ")].map(quoted).joined(separator: "\t") + "\n"
        }
        return Data(out.utf8)
    }
}
