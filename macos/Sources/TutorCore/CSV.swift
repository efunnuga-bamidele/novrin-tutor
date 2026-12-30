import Foundation

public enum Letters: String, Codable, CaseIterable, Sendable {
    case utf8, utf16, western, central, cyrillic, euro, mac, dos
    public var title: String {
        switch self { case .utf8: "UTF-8"; case .utf16: "UTF-16"; case .western: "Windows, Western"; case .central: "Windows, Central Europe"; case .cyrillic: "Windows, Cyrillic"; case .euro: "ISO 8859-15"; case .mac: "Old Mac"; case .dos: "Old DOS" }
    }
    /// Those that can be tried on a file that is neither UTF-8 nor UTF-16.
    public static let old: [Letters] = [.western, .central, .cyrillic, .euro, .mac, .dos]
    private var encoding: String.Encoding {
        func cf(_ e: CFStringEncodings) -> String.Encoding { String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(e.rawValue))) }
        return switch self { case .utf8: .utf8; case .utf16: .utf16; case .western: .windowsCP1252; case .central: .windowsCP1250; case .cyrillic: .windowsCP1251; case .euro: cf(.isoLatin9); case .mac: .macOSRoman; case .dos: cf(.dosLatin1) }
    }
    /// The text of a file, and how it was read. `asked` is only used for the old ways.
    static func read(_ d: Data, asked: Letters? = nil) throws(Refusal) -> (text: String, letters: Letters) {
        let b = [UInt8](d.prefix(4))
        if b.starts(with: [0xEF, 0xBB, 0xBF]) { if let s = String(data: d.dropFirst(3), encoding: .utf8) { return (s, .utf8) }; throw Refusal("The file says it is written in UTF-8, but it is not. It is damaged.") }
        if b.starts(with: [0xFF, 0xFE]) || b.starts(with: [0xFE, 0xFF]) {
            if d.count % 2 == 0, let s = String(data: d.dropFirst(2), encoding: b[0] == 0xFF ? .utf16LittleEndian : .utf16BigEndian) { return (s, .utf16) }
            throw Refusal("The file says it is written in UTF-16, but it is not. It is damaged.")
        }
        // UTF-16 without its mark: every other byte is empty
        if b.count == 4, d.count % 2 == 0, (b[0] == 0) != (b[1] == 0), (b[2] == 0) == (b[0] == 0), let s = String(data: d, encoding: b[1] == 0 ? .utf16LittleEndian : .utf16BigEndian), !s.contains("\0") { return (s, .utf16) }
        guard !d.contains(0) else { throw Refusal("This is not a plain text file.") }
        if let s = String(data: d, encoding: .utf8) { return (s, .utf8) }
        let how = asked.flatMap { old.contains($0) ? $0 : nil } ?? .western
        if let s = String(data: d, encoding: how.encoding) { return (s, how) }
        // A few bytes mean nothing in the Windows ways
        if let s = String(data: d, encoding: .isoLatin1) { return (s, how) }
        throw Refusal("The letters in this file are written in a way that Novrin Tutor does not know.")
    }
}

/// A table, before anything is understood.
public struct CSV: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public var line: Int, cells: [String]
        /// Its quotation marks are not right, so they count as letters.
        var isTorn = false
    }
    public var rows: [Row] = [], letters = Letters.utf8, separator = ","
    /// A quotation mark that is never closed; then they count as letters.
    public var isOpen = false
    public var columns: Int { rows.lazy.map(\.cells.count).max() ?? 0 }
    public static let separators = [",", ";", "\t", "|"]

    init(_ data: Data, letters: Letters? = nil, separator: String? = nil) throws(Refusal) {
        let (text, how) = try Letters.read(data, asked: letters)
        self.letters = how
        var u = Array(text.utf8), start = 1
        var hint: String?
        if u.count >= 5, String(decoding: u.prefix(4), as: UTF8.self).lowercased() == "sep=", let end = u.firstIndex(where: { $0 == 10 || $0 == 13 }), end == 5 {
            hint = String(UnicodeScalar(u[4]))
            u.removeFirst(end + (u[end] == 13 && end + 1 < u.count && u[end + 1] == 10 ? 2 : 1))
            start = 2
        }
        self.separator = separator ?? hint.flatMap { Self.separators.contains($0) ? $0 : nil } ?? Self.guess(u)
        let sign = self.separator.utf8.first ?? 44
        let (all, torn, isBroken) = Self.rows(u, sign, most: Limits.lines + 1)
        isOpen = isBroken
        guard all.count <= Limits.lines else { throw Refusal("The file has more than 100,000 lines. Save a part of it.") }
        guard all.allSatisfy({ $0.cells.count <= Limits.columns }) else { throw Refusal("The file has more than 50 columns.") }
        rows = all.map { Row(line: $0.line + start - 1, cells: $0.cells, isTorn: torn.contains($0.line)) }.filter { !$0.cells.allSatisfy(\.isEmpty) }
    }
    /// The cells of a text. When its quotation marks cannot be right, no cell goes on over the end of a line, so that a stray mark never swallows the lines after it.
    private static func rows(_ u: [UInt8], _ sep: UInt8, most: Int) -> (rows: [(line: Int, cells: [String])], torn: Set<Int>, isBroken: Bool) {
        let (all, isBroken) = cells(u, sep, most: most, quotes: true)
        guard isBroken else { return (all, [], false) }
        var out: [(line: Int, cells: [String])] = [], torn: Set<Int> = [], from = 0, line = 1
        while from < u.count, out.count < most {
            let end = u[from...].firstIndex { $0 == 10 || $0 == 13 } ?? u.count, one = Array(u[from..<end])
            let (r, isWrong) = cells(one, sep, most: 1, quotes: true)
            if isWrong { torn.insert(line) }
            for x in isWrong ? cells(one, sep, most: 1, quotes: false).rows : r { out.append((line, x.cells)) }
            from = end + (end + 1 < u.count && u[end] == 13 && u[end + 1] == 10 ? 2 : 1)
            line += 1
        }
        return (out, torn, true)
    }
    /// Without spaces around them. A cell in quotes may hold the separator and line ends. Broken: a mark is never closed, text follows a closed one; or a cell has more than 100 lines.
    private static func cells(_ u: [UInt8], _ sep: UInt8, most: Int, quotes: Bool) -> (rows: [(line: Int, cells: [String])], isBroken: Bool) {
        var rows: [(line: Int, cells: [String])] = [], row: [String] = [], cell: [UInt8] = [], isQuoted = false, wasQuoted = false, isBlank = true, hasEnd = false, isBroken = false, n = 0, line = 1, first = 1, from = 0
        // A card can have some lines; a mark that swallows a whole list is a mistake
        func endRow(_ to: Int) { if hasEnd, u[from..<to].lazy.filter({ $0 == 10 }).count > 100 { isBroken = true }; hasEnd = false }
        func end() {
            var t = String(decoding: cell, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            // Excel's way to keep zeros in front: ="00123"
            if !wasQuoted, t.hasPrefix("=\""), t.hasSuffix("\""), t.utf8.count >= 3 { t = String(t.dropFirst(2).dropLast()) }
            t = Exchange.unsafed(t)
            // One more than allowed is enough to refuse the file
            if row.count <= Limits.columns { row.append(t) }
            cell.removeAll(keepingCapacity: true)
            (wasQuoted, isBlank) = (false, true)
        }
        while n < u.count {
            let c = u[n]
            if c == 10 || c == 13 && !(n + 1 < u.count && u[n + 1] == 10) { line += 1 }
            if isQuoted {
                if c == 34 { if n + 1 < u.count, u[n + 1] == 34 { cell.append(34); n += 1 } else { isQuoted = false } } else { cell.append(c); if c == 10 || c == 13 { hasEnd = true } }
            } else if quotes, c == 34, !wasQuoted, isBlank { (isQuoted, wasQuoted) = (true, true); cell.removeAll(keepingCapacity: true) } else if c == sep { end() } else if c == 10 || c == 13 {
                endRow(n)
                if c == 13, n + 1 < u.count, u[n + 1] == 10 { n += 1; line += 1 }
                end(); rows.append((first, row)); row = []; first = line; from = n + 1
                if rows.count >= most { return (rows, isBroken) }
            } else {
                cell.append(c)
                if c != 32, c != 9 { isBlank = false; if wasQuoted { isBroken = true } }
            }
            n += 1
        }
        if !row.isEmpty || !cell.isEmpty || wasQuoted { endRow(u.count); end(); rows.append((first, row)) }
        return (rows, isBroken || isQuoted)
    }
    /// The sign that stands equally often in most lines.
    private static func guess(_ u: [UInt8]) -> String {
        var best = (score: 0, sign: ",")
        for s in ["\t", ";", "|", ","] {
            var counts: [Int: Int] = [:]
            for r in rows(Array(u.prefix(200_000)), s.utf8.first!, most: 300).rows where r.cells.count > 1 { counts[r.cells.count, default: 0] += 1 }
            let score = counts.values.max() ?? 0
            if score > best.score { best = (score, s) }
        }
        return best.sign
    }
}
