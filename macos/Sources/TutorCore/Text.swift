import Foundation

/// What every reader makes of a file.
enum Block: Equatable, Sendable {
    case heading(String), paragraph(String), item(String, isNumbered: Bool), row([String]), page(Int)
    var letters: Int { switch self { case .heading(let s), .paragraph(let s), .item(let s, _): s.count; case .row(let c): c.reduce(0) { $0 + $1.count }; case .page: 0 } }
}

/// Material that was read, cut into passages.
public struct Text: Equatable, Sendable {
    public var kind: Material.Kind, passages: [Passage]
    /// What was left out.
    public var note: String?

    init(kind: Material.Kind, blocks: [Block], note: String? = nil) {
        self.kind = kind
        self.note = note
        var out: [Passage] = [], heading = "", page: Int?, lines: [(text: String, isTight: Bool)] = [], size = 0, start: Int?, count = 0, room = Limits.letters, isFull = false
        func end() {
            let t = lines.enumerated().map { n, l in (n == 0 ? "" : l.isTight && lines[n - 1].isTight ? "\n" : "\n\n") + l.text }.joined()
            if t.contains(where: { $0.isLetter || $0.isNumber }) { out.append(Passage(number: out.count + 1, heading: heading, page: start, text: t)) }
            (lines, size, start) = ([], 0, page)
        }
        func add(_ s: String, tight: Bool) {
            guard !isFull else { return }
            for piece in Self.cut(s) {
                if piece.count > room { isFull = true; return }
                room -= piece.count
                if size > 0, size + piece.count > Limits.passage { end() }
                if lines.isEmpty { start = page }
                lines.append((piece, tight))
                size += piece.count + 2
            }
        }
        for b in blocks {
            switch b {
            case .page(let n): page = n
            case .heading(let s): let t = Words.clean(s, most: Limits.name, lines: false); if !t.isEmpty { end(); heading = t }
            case .paragraph(let s): count = 0; let t = Words.clean(s, most: Limits.letters); if !t.isEmpty { add(t, tight: false) }
            case .item(let s, let isNumbered):
                count = isNumbered ? count + 1 : 0
                let t = Words.clean(s, most: Limits.letters, lines: false)
                if !t.isEmpty { add(isNumbered ? "\(count). \(t)" : "• \(t)", tight: true) }
            case .row(let c): count = 0; let r = c.map { Words.clean($0, most: Limits.text, lines: false).replacingOccurrences(of: "|", with: "/") }; if r.contains(where: { !$0.isEmpty }) { add(r.joined(separator: " | "), tight: true) }
            }
            if isFull { break }
        }
        end()
        passages = out
        if isFull { self.note = "Only the first 2 million letters were read." }
    }

    /// A paragraph that is too long, at its sentences, else at words, else anywhere.
    static func cut(_ s: String) -> [String] {
        guard s.count > Limits.passage else { return [s] }
        var out: [String] = [], now = ""
        func add(_ p: String) {
            if now.count + p.count > Limits.passage, !now.isEmpty { out.append(now.trimmingCharacters(in: .whitespacesAndNewlines)); now = "" }
            now += p
        }
        for sentence in sentences(s, trimmed: false) {
            if sentence.count <= Limits.passage { add(sentence); continue }
            var word = ""
            for c in sentence {
                word.append(c)
                if c.isWhitespace || word.count >= 200 { add(word); word = "" }
            }
            if !word.isEmpty { add(word) }
        }
        if !now.isEmpty { out.append(now.trimmingCharacters(in: .whitespacesAndNewlines)) }
        return out.filter { !$0.isEmpty }
    }
    static func sentences(_ s: String, trimmed: Bool = true) -> [String] {
        var out: [String] = []
        s.enumerateSubstrings(in: s.startIndex..., options: [.bySentences, .substringNotRequired]) { _, _, r, _ in out.append(String(s[r])) }
        return trimmed ? out.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } : out
    }

    // MARK: Files

    public static let endings = ["txt", "text", "md", "markdown", "docx", "pdf", "epub"]
    /// Slow for large files; for a thread of its own. The file is only read.
    public static func read(_ u: URL) throws -> Text {
        let v = try u.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard v.isRegularFile == true else { throw Refusal("This is not a file.") }
        guard (v.fileSize ?? 0) <= Limits.file else { throw Refusal("It is larger than 100 MB.") }
        return try read(Data(contentsOf: u), name: u.lastPathComponent)
    }
    static func read(_ data: Data, name: String) throws -> Text {
        guard !data.isEmpty else { throw Refusal("The file is empty.") }
        let t: Text
        switch (name as NSString).pathExtension.lowercased() {
        case "txt", "text": t = Text(kind: .text, blocks: Plain.blocks(try Plain.text(data), isMarkdown: false))
        case "md", "markdown": t = Text(kind: .markdown, blocks: Plain.blocks(try Plain.text(data), isMarkdown: true))
        case "docx": t = Text(kind: .word, blocks: try Word.blocks(data))
        case "pdf": let (b, note) = try PDF.blocks(data); t = Text(kind: .pdf, blocks: b, note: note)
        case "epub": let (b, note) = try Epub.blocks(data); t = Text(kind: .epub, blocks: b, note: note)
        case "doc", "rtf", "odt", "pages": throw Refusal("Novrin Tutor reads text, Markdown, Word (.docx), PDF and EPUB. Save it as one of these first.")
        default: throw Refusal("Novrin Tutor reads text, Markdown, Word (.docx), PDF and EPUB.")
        }
        guard !t.passages.isEmpty else { throw Refusal("There are no words in it.") }
        return t
    }
    /// Typed or pasted. Headings, lists and tables are written as in Markdown.
    public static func typed(_ s: String) -> Text { Text(kind: .typed, blocks: Plain.blocks(s, isMarkdown: true)) }
}

enum Plain {
    static func text(_ data: Data) throws -> String {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { return String(decoding: data.dropFirst(3), as: UTF8.self) }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { guard let s = String(data: data, encoding: .utf16) else { throw Refusal(Reason.damaged) }; return s }
        if data.prefix(8_000).contains(0) { throw Refusal("It is not a text, though its name says so.") }
        if let s = String(data: data, encoding: .utf8) { return s }
        return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1) ?? String(decoding: data, as: UTF8.self)
    }
    private static func item(_ s: Substring) -> (String, Bool)? {
        if let f = s.first, "-*+•◦▪–".contains(f), s.dropFirst().first?.isWhitespace == true { return (String(s.dropFirst(2)), false) }
        let n = s.prefix { $0.isASCII && $0.isNumber }
        guard (1...3).contains(n.count) else { return nil }
        let rest = s.dropFirst(n.count)
        guard let f = rest.first, ".)".contains(f), rest.dropFirst().first?.isWhitespace == true else { return nil }
        return (String(rest.dropFirst(2)), true)
    }
    private static func isTermLine(_ s: String) -> Bool {
        let head = s.prefix(60)
        guard let r = [": ", " – ", " — ", " - "].compactMap({ head.range(of: $0) }).min(by: { $0.lowerBound < $1.lowerBound }) else { return false }
        let t = head[..<r.lowerBound]
        return t.count >= 2 && t.split(separator: " ").count <= 6 && !t.contains { ".!?;".contains($0) }
    }
    static func blocks(_ s: String, isMarkdown: Bool) -> [Block] {
        var out: [Block] = [], paragraph: [String] = [], isCode = false, isList = false
        func end() { if !paragraph.isEmpty { out.append(.paragraph(paragraph.joined(separator: isCode ? "\n" : " "))); paragraph = [] } }
        func bare(_ s: String) -> String { isMarkdown ? Self.bare(s) : s }
        for raw in s.replacingOccurrences(of: "\r\n", with: "\n").split(omittingEmptySubsequences: false, whereSeparator: { "\n\r\u{2028}\u{2029}\u{0C}".contains($0) }) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if isMarkdown, line.hasPrefix("```") || line.hasPrefix("~~~") { end(); isCode.toggle(); continue }
            if isCode { paragraph.append(String(raw)); continue }
            if line.isEmpty { end(); isList = false; continue }
            if isMarkdown {
                let marks = line.prefix { $0 == "#" }.count
                if (1...6).contains(marks), line.dropFirst(marks).first?.isWhitespace == true { end(); isList = false; out.append(.heading(bare(line.dropFirst(marks).trimmingCharacters(in: CharacterSet(charactersIn: "# "))))); continue }
                // A line under a line makes it a heading
                if paragraph.count == 1, line.count >= 3, line.allSatisfy({ $0 == "=" }) || line.allSatisfy({ $0 == "-" }) { let h = paragraph[0]; paragraph = []; out.append(.heading(h)); continue }
                if line.count >= 3, line.allSatisfy({ "-*_ ".contains($0) }), Set(line.filter { $0 != " " }).count == 1 { end(); continue }
                if line.hasPrefix(">") { paragraph.append(bare(line.drop { "> ".contains($0) }.description)); continue }
            }
            if line.contains("|"), line.hasPrefix("|") || isMarkdown && line.components(separatedBy: " | ").count > 1 {
                end()
                var c = line[...]
                if c.hasPrefix("|") { c = c.dropFirst() }
                if c.hasSuffix("|") { c = c.dropLast() }
                let cells = c.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
                if !cells.allSatisfy({ !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } }) { out.append(.row(cells.map(bare))) }
                continue
            }
            if !isMarkdown, line.contains("\t") { end(); out.append(.row(line.components(separatedBy: "\t"))); continue }
            if let (t, isNumbered) = item(line[...]) { end(); isList = true; out.append(.item(bare(t), isNumbered: isNumbered)); continue }
            // The rest of an item on its next line
            if isList, raw.first?.isWhitespace == true, case .item(let t, let k) = out.last { out[out.count - 1] = .item(t + " " + bare(line), isNumbered: k); continue }
            isList = false
            // “Term: meaning” in line after line: each is one of its own
            if isTermLine(line), let f = paragraph.first, isTermLine(f) { end() }
            paragraph.append(bare(line))
        }
        end()
        return out
    }
    /// Without the marks of Markdown. Links leave their words.
    private static func bare(_ s: String) -> String {
        var t = s
        for (p, r) in [("!\\[([^\\]]{0,500})\\]\\([^)]{0,500}\\)", "$1"), ("\\[([^\\]]{1,500})\\]\\([^)]{0,500}\\)", "$1"), ("(\\*\\*|__)(?=\\S)(.{1,500}?)(?<=\\S)\\1", "$2"), ("(?<![\\w*])\\*(?=\\S)([^*]+?)(?<=\\S)\\*(?![\\w*])", "$1"), ("(?<!\\w)_(?=\\S)([^_]+?)(?<=\\S)_(?!\\w)", "$1"), ("`([^`]+)`", "$1")] where t.utf8.count < 100_000 { t = t.replacingOccurrences(of: p, with: r, options: .regularExpression) }
        return t
    }
}
