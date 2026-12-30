import Foundation
import PDFKit

/// Goes through an XML part without building it. Nothing from outside, no entities, no document type.
enum Markup {
    /// Names come without their prefix.
    static func read(_ data: Data, start: @escaping (String, [String: String]) throws -> Void, end: @escaping (String) throws -> Void = { _ in }, text: @escaping (String) throws -> Void = { _ in }) throws {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) || data.prefix(4).contains(0) { throw Trouble(Reason.damaged) }
        // Entities can make a few bytes into gigabytes, or read other files
        for w in ["<!DOCTYPE", "<!ENTITY", "<!doctype"] where data.range(of: Data(w.utf8)) != nil { throw Trouble("It has something in it that such a file should not have (a document type).") }
        let d = Reader(start, end, text), p = XMLParser(data: data)
        p.shouldResolveExternalEntities = false
        p.delegate = d
        let isFine = p.parse()
        if let t = d.trouble { throw t }
        guard isFine else { throw Trouble(Reason.damaged) }
    }
    static func bare(_ s: String) -> String { s.firstIndex(of: ":").map { String(s[s.index(after: $0)...]) } ?? s }
    private final class Reader: NSObject, XMLParserDelegate {
        let start: (String, [String: String]) throws -> Void, end: (String) throws -> Void, text: (String) throws -> Void
        var trouble: (any Error)?, depth = 0
        init(_ s: @escaping (String, [String: String]) throws -> Void, _ e: @escaping (String) throws -> Void, _ t: @escaping (String) throws -> Void) { (start, end, text) = (s, e, t) }
        private func go(_ p: XMLParser, _ body: () throws -> Void) { guard trouble == nil else { return }; do { try body() } catch { trouble = error; p.abortParsing() } }
        func parser(_ p: XMLParser, didStartElement q: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            depth += 1
            go(p) { if depth > 250 { throw Trouble(Reason.damaged) }; var b: [String: String] = [:]; for (k, v) in a { b[bare(k)] = v }; try start(bare(q), b) }
        }
        func parser(_ p: XMLParser, didEndElement q: String, namespaceURI: String?, qualifiedName: String?) { depth -= 1; go(p) { try end(bare(q)) } }
        func parser(_ p: XMLParser, foundCharacters s: String) { go(p) { try text(s) } }
        func parser(_ p: XMLParser, foundCDATA d: Data) { go(p) { try text(String(decoding: d, as: UTF8.self)) } }
    }
}

enum Word {
    static func blocks(_ data: Data) throws -> [Block] {
        var z = try Zip(data)
        var main = "word/document.xml"
        if let r = try z.read("_rels/.rels") { try Markup.read(r, start: { n, a in if n == "Relationship", a["Type"]?.hasSuffix("/officeDocument") == true, let t = a["Target"] { main = t.hasPrefix("/") ? String(t.dropFirst()) : t } }) }
        // The names of the looks are always English in the file, whatever the language of Word
        var headings = Set<String>(), numbers: [String: Bool] = [:]
        let folder = (main as NSString).deletingLastPathComponent
        if let s = try z.read(folder + "/styles.xml") {
            var id = ""
            try Markup.read(s, start: { n, a in
                if n == "style" { id = a["styleId"] ?? "" } else if n == "name", let v = a["val"]?.lowercased(), v.hasPrefix("heading ") || v == "title" { headings.insert(id) }
            })
        }
        if let s = try z.read(folder + "/numbering.xml") {
            var abstract = "", num = "", level = "", kinds: [String: Bool] = [:]
            try Markup.read(s, start: { n, a in
                switch n {
                case "abstractNum": abstract = a["abstractNumId"] ?? ""
                case "lvl": level = a["ilvl"] ?? ""
                case "numFmt": if level == "0", !abstract.isEmpty { kinds[abstract] = a["val"] != "bullet" && a["val"] != "none" }
                case "num": (num, abstract) = (a["numId"] ?? "", "")
                case "abstractNumId": numbers[num] = kinds[a["val"] ?? ""] ?? false
                default: break
                }
            })
        }
        guard let d = try z.read(main) else { throw Trouble(Reason.damaged) }
        var out: [Block] = [], text = "", isOn = false, hidden = 0, isHeading = false, list: String?, cells: [String] = [], cell = "", table = 0, room = Limits.letters * 2
        try Markup.read(d, start: { n, a in
            if hidden > 0 { hidden += 1; return }
            switch n {
            // The same text once more, for older programs; and what was deleted
            case "Fallback", "del", "moveFrom", "instrText": hidden = 1
            case "p":
                // A text box stands inside of a paragraph: what came before it is not lost
                if table == 0 { if !text.allSatisfy(\.isWhitespace) { out.append(isHeading ? .heading(text) : .paragraph(text)) }; (text, isHeading, list) = ("", false, nil) }
            case "pStyle": if headings.contains(a["val"] ?? "") { isHeading = true }
            case "numId": if let v = a["val"], v != "0" { list = v }
            case "tbl": table += 1
            case "tr": if table == 1 { cells = [] }
            case "tc": if table == 1 { cell = "" }
            case "t": isOn = true
            case "tab": text += " "
            case "br", "cr": text += "\n"
            case "noBreakHyphen": text += "-"
            default: break
            }
        }, end: { n in
            if hidden > 0 { hidden -= 1; return }
            switch n {
            case "t": isOn = false
            case "p":
                if table > 0 { cell += (cell.isEmpty ? "" : " ") + text; text = "" } else { out.append(isHeading ? .heading(text) : list.map { .item(text, isNumbered: numbers[$0] ?? false) } ?? .paragraph(text)); text = "" }
            case "tc": if table == 1 { cells.append(cell) }
            case "tr": if table == 1 { out.append(.row(cells)) }
            case "tbl": table = max(0, table - 1)
            default: break
            }
        }, text: { s in
            guard isOn, hidden == 0 else { return }
            room -= s.count
            if room > 0 { text += s }
        })
        return out
    }
}

enum PDF {
    static func blocks(_ data: Data) throws -> ([Block], String?) {
        guard data.prefix(1_024).range(of: Data("%PDF".utf8)) != nil, let d = PDFDocument(data: data) else { throw Trouble(Reason.damaged) }
        if d.isLocked { throw Trouble(Reason.locked) }
        var out: [Block] = [], empty = 0, letters = 0
        let count = min(d.pageCount, Limits.pages)
        for n in 0..<count where letters < Limits.letters {
            autoreleasepool {
                let t = d.page(at: n)?.string ?? ""
                if !t.contains(where: \.isLetter) { empty += 1; return }
                letters += t.count
                out.append(.page(n + 1))
                out += paragraphs(t)
            }
        }
        if out.isEmpty { throw Refusal("There are no letters in it, only pictures of pages. Reading scanned pages is not possible yet.") }
        if letters >= Limits.letters { return (out, "The file is too long: its end was left out.") }
        if d.pageCount > Limits.pages { return (out, "Only the first 3,000 pages were read.") }
        return (out, empty > 0 ? "\(Words.count(empty, "page")) had no letters, only pictures, and \(empty == 1 ? "was" : "were") left out." : nil)
    }
    /// The lines of a page put together again. A paragraph ends where a line is clearly shorter than the others and ends a sentence, or at an empty one.
    static func paragraphs(_ s: String) -> [Block] {
        let lines = s.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        let longest = lines.map(\.count).sorted().dropLast(lines.count / 10).last ?? 0
        var out = "", isOpen = false
        for l in lines {
            // A page number by itself
            if l.isEmpty || l.count <= 4 && l.allSatisfy(\.isNumber) { if isOpen { out += "\n\n"; isOpen = false }; continue }
            let isItem = l.first.map { "•◦▪".contains($0) } ?? false || l.range(of: "^[0-9]{1,2}[.)] ", options: .regularExpression) != nil
            if isItem, isOpen { out += "\n" } else if isOpen {
                // A word cut at the end of its line
                if out.hasSuffix("-"), l.first?.isLowercase == true, out.dropLast().last?.isLetter == true { out.removeLast() } else { out += " " }
            }
            out += l
            isOpen = true
            if l.count * 10 < longest * 8, l.last.map({ ".!?:".contains($0) }) ?? false { out += "\n\n"; isOpen = false }
        }
        return Plain.blocks(out, isMarkdown: false)
    }
}

enum Epub {
    /// Paths inside the container. Only ever keys.
    private static func path(_ href: String, from file: String) -> String? {
        guard href.range(of: "^([A-Za-z][A-Za-z0-9+.-]*:|//)", options: .regularExpression) == nil else { return nil }
        let bare = href.prefix { $0 != "#" }, h = String(bare).removingPercentEncoding ?? String(bare)
        var out = h.hasPrefix("/") ? [] : file.split(separator: "/").dropLast().map(String.init)
        for p in h.split(separator: "/") { if p == ".." { _ = out.popLast() } else if p != "." { out.append(String(p)) } }
        return out.joined(separator: "/")
    }
    static func blocks(_ data: Data) throws -> ([Block], String?) {
        var z = try Zip(data)
        guard let box = try z.read("META-INF/container.xml") else { throw Trouble("It is a ZIP file, but not an EPUB book.") }
        if z.has("META-INF/license.lcpl") || z.has("META-INF/sinf.xml") || z.has("META-INF/rights.xml") { throw Trouble("This book has copy protection.") }
        if let e = try z.read("META-INF/encryption.xml") {
            // Scrambled fonts are usual and do not matter here
            try Markup.read(e, start: { n, a in if n == "EncryptionMethod", !["http://www.idpf.org/2008/embedding", "http://ns.adobe.com/pdf/enc#RC"].contains(a["Algorithm"] ?? "") { throw Trouble("This book has copy protection.") } })
        }
        var root: String?
        try Markup.read(box, start: { n, a in if n == "rootfile", root == nil { root = a["full-path"] } })
        guard let root, let opf = try z.read(root) else { throw Trouble("The book has no list of its contents.") }
        var items: [String: String] = [:], order: [String] = []
        try Markup.read(opf, start: { n, a in
            if n == "item", let id = a["id"], let h = a["href"], let p = path(h, from: root) { items[id] = p } else if n == "itemref", let id = a["idref"], a["linear"] != "no" { order.append(id) }
        })
        var out: [Block] = [], bad = 0, seen = Set<String>(), letters = 0, isCut = false
        for id in order {
            guard let p = items[id], seen.insert(p).inserted else { continue }
            guard letters < Limits.letters else { isCut = true; break }
            do {
                guard let d = try z.read(p) else { bad += 1; continue }
                let b = HTML.blocks(try Plain.text(d))
                letters += b.reduce(0) { $0 + $1.letters }
                out += b
            } catch { bad += 1 }
        }
        let notes = [bad > 0 ? "\(Words.count(bad, "part")) of the book could not be read and \(bad == 1 ? "was" : "were") left out." : nil, isCut ? "The book is too long: its end was left out." : nil].compactMap(\.self)
        return (out, notes.isEmpty ? nil : notes.joined(separator: " "))
    }
}

/// The words of a page of a book or of a card. Scripts are not run, and nothing is loaded.
enum HTML {
    private static let silent: Set<String> = ["script", "style", "noscript", "template", "svg", "math", "object", "iframe", "select", "textarea", "head", "title"]
    private static let ends: Set<String> = ["p", "div", "br", "ul", "ol", "table", "section", "article", "header", "footer", "nav", "main", "aside", "blockquote", "pre", "hr", "dt", "dd", "figcaption", "address", "tr", "li", "h1", "h2", "h3", "h4", "h5", "h6"]
    private static let names: [String: String] = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "auml": "ä", "ouml": "ö", "uuml": "ü", "Auml": "Ä", "Ouml": "Ö", "Uuml": "Ü", "szlig": "ß", "eacute": "é", "egrave": "è", "ecirc": "ê", "euml": "ë", "agrave": "à", "aacute": "á", "acirc": "â", "atilde": "ã", "aring": "å", "aelig": "æ", "ccedil": "ç", "iacute": "í", "igrave": "ì", "icirc": "î", "iuml": "ï", "ntilde": "ñ", "oacute": "ó", "ograve": "ò", "ocirc": "ô", "otilde": "õ", "oslash": "ø", "uacute": "ú", "ugrave": "ù", "ucirc": "û", "Eacute": "É", "Agrave": "À", "Ccedil": "Ç", "Ntilde": "Ñ", "euro": "€", "pound": "£", "copy": "©", "reg": "®", "ndash": "–", "mdash": "—", "hellip": "…", "laquo": "«", "raquo": "»", "bdquo": "„", "ldquo": "“", "rdquo": "”", "lsquo": "‘", "rsquo": "’", "bull": "•", "middot": "·", "shy": "", "deg": "°", "times": "×", "sect": "§", "rarr": "→", "larr": "←", "alpha": "α", "beta": "β", "gamma": "γ", "pi": "π", "micro": "µ"]

    enum Token { case text(String), open(String, String), close(String) }
    /// In one pass. Wrong markup is read as well as possible.
    static func tokens(_ html: String, _ body: (Token) -> Void) {
        let u = Array(html.utf8)
        var i = 0, text: [UInt8] = []
        func isLetter(_ c: UInt8) -> Bool { c >= 65 && c <= 90 || c >= 97 && c <= 122 }
        func flush() { if !text.isEmpty { body(.text(String(decoding: text, as: UTF8.self))); text.removeAll(keepingCapacity: true) } }
        var isWithoutEnd = Set<String>(), noComment = false
        while i < u.count {
            let c = u[i]
            if c == 60, i + 1 < u.count {
                if u[i + 1] == 33 || u[i + 1] == 63 {
                    if !noComment, i + 3 < u.count, u[i + 2] == 45, u[i + 3] == 45 {
                        var k = i + 4
                        while k + 2 < u.count, !(u[k] == 45 && u[k + 1] == 45 && u[k + 2] == 62) { k += 1 }
                        if k + 2 < u.count { i = k + 3; continue }
                        // Not looked for again: a file full of `<!--` would take for ever
                        noComment = true
                    }
                    while i < u.count, u[i] != 62 { i += 1 }
                    i += 1
                    continue
                }
                let closes = u[i + 1] == 47, a = i + (closes ? 2 : 1)
                guard a < u.count, isLetter(u[a]) else { text.append(c); i += 1; continue }
                var b = a
                while b < u.count, isLetter(u[b]) || u[b] >= 48 && u[b] <= 57 || u[b] == 58 { b += 1 }
                let name = Markup.bare(String(decoding: u[a..<b], as: UTF8.self).lowercased())
                var k = b, quote: UInt8 = 0
                // A tag of more than 20,000 signs is none; a lost quotation mark would swallow the page
                let stop = min(u.count, b + 20_000)
                while k < stop { if quote != 0 { if u[k] == quote { quote = 0 } } else if u[k] == 34 || u[k] == 39 { quote = u[k] } else if u[k] == 62 { break }; k += 1 }
                if k >= stop { k = b; while k < stop, u[k] != 62 { k += 1 } }
                let inner = String(decoding: u[b..<min(k, u.count)], as: UTF8.self)
                i = min(k + 1, u.count)
                flush()
                if !closes, silent.contains(name), !inner.hasSuffix("/"), !isWithoutEnd.contains(name) {
                    let want = Array(name.utf8)
                    var e = i, isFound = false
                    while e + 2 + want.count <= u.count {
                        if u[e] == 60, u[e + 1] == 47, (0..<want.count).allSatisfy({ u[e + 2 + $0] | 32 == want[$0] | 32 }) { isFound = true; break }
                        e += 1
                    }
                    if isFound { while e < u.count, u[e] != 62 { e += 1 }; i = min(e + 1, u.count) } else { isWithoutEnd.insert(name) }
                    continue
                }
                body(closes ? .close(name) : .open(name, inner))
                continue
            }
            if c == 38 {
                var k = i + 1
                while k < u.count, k - i < 12, u[k] != 59, u[k] > 32, u[k] != 38, u[k] != 60 { k += 1 }
                if k < u.count, u[k] == 59 {
                    let e = String(decoding: u[i + 1..<k], as: UTF8.self)
                    var s = names[e]
                    if e.hasPrefix("#") { let n = e.lowercased().hasPrefix("#x") ? UInt32(e.dropFirst(2), radix: 16) : UInt32(e.dropFirst()); s = n.flatMap(Unicode.Scalar.init).map { $0.value < 32 ? " " : String(Character($0)) } }
                    if let s { text.append(contentsOf: Array(s.utf8)); i = k + 1; continue }
                }
            }
            // Line ends in the source mean nothing
            text.append(c == 10 || c == 13 || c == 9 ? 32 : c)
            i += 1
        }
        flush()
    }
    static func blocks(_ html: String) -> [Block] {
        var out: [Block] = [], text = "", heading = false, lists: [Bool] = [], isItem = false, cells: [String]?, cell: String?
        func end() {
            let t = text.trimmingCharacters(in: .whitespaces)
            text = ""
            if cell != nil { cell! += (cell!.isEmpty ? "" : " ") + t; return }
            guard !t.isEmpty else { return }
            out.append(heading ? .heading(t) : isItem ? .item(t, isNumbered: lists.last ?? false) : .paragraph(t))
        }
        tokens(html) { t in
            switch t {
            case .text(let s): text += s
            case .open(let n, _):
                if ends.contains(n) || n == "td" || n == "th" { end() }
                switch n {
                case "h1", "h2", "h3", "h4", "h5", "h6": heading = true
                case "ul", "ol": lists.append(n == "ol"); isItem = false
                case "li": isItem = true
                case "tr": cells = []
                case "td", "th": if cells != nil { cell = "" }
                default: break
                }
            case .close(let n):
                if ends.contains(n) || n == "td" || n == "th" { end() }
                switch n {
                case "h1", "h2", "h3", "h4", "h5", "h6": heading = false
                case "ul", "ol": _ = lists.popLast(); isItem = !lists.isEmpty
                case "li": isItem = false
                case "td", "th": if let c = cell { cells?.append(c) }; cell = nil
                case "tr": if let c = cells { out.append(.row(c)) }; (cells, cell) = (nil, nil)
                default: break
                }
            }
        }
        cell = nil
        end()
        return out
    }
    /// Of a card: lines, and how many pictures and sounds were in it.
    static func card(_ html: String) -> (text: String, media: Int) {
        var out = "", media = 0
        tokens(html) { t in
            switch t {
            case .text(let s): out += s
            case .open(let n, _):
                if n == "img" || n == "audio" || n == "video" { media += 1 } else if n == "li" { out += (out.isEmpty || out.hasSuffix("\n") ? "" : "\n") + "• " } else if n == "br" || ends.contains(n) && !out.isEmpty && !out.hasSuffix("\n") { out += "\n" }
            case .close(let n): if ends.contains(n), n != "br", !out.hasSuffix("\n") { out += "\n" }
            }
        }
        return (out, media)
    }
}
