import Foundation

public enum Judgement: Equatable, Sendable {
    case right
    /// Counts as right, and the slip is shown.
    case slip(String)
    /// The app does not know. The user decides.
    case close(String)
    case wrong
}

/// Compares a typed answer with what is right.
public enum Judge {
    private enum Piece: Equatable { case word(String), number(String), sign(Character) }
    /// `right` are all answers that count. `others` are answers to other cards of the course. `isWord` knows real words: a slip rarely makes one.
    public static func typed(_ given: String, right: [String], others: [String] = [], isWord: (String) -> Bool = { _ in false }) -> Judgement {
        guard given.contains(where: { !$0.isWhitespace }), given.count <= Limits.text else { return .wrong }
        var best = Judgement.wrong
        for r in right {
            var j = one(given, r, isWord)
            if j == .right || rank(j) == 2, marks(given) != marks(r) { j = .close("A minus, a bracket or a “!” is different.") }
            if rank(j) > rank(best) { best = j }
            if best == .right { return .right }
        }
        if best != .wrong {
            let g = pieces(given)
            // What is right somewhere else was meant for there
            let first = Words.fold(given).first, rights = right.map { pieces($0) }
            for o in others where abs(o.count - given.count) <= 6 && Words.fold(String(o.prefix(4))).first == first { let p = pieces(o); if p == g, !rights.contains(where: { $0 == p || isSame($0, p) }) { return .wrong } }
        }
        return best
    }
    private static func rank(_ j: Judgement) -> Int { switch j { case .right: 3; case .slip: 2; case .close: 1; case .wrong: 0 } }

    // MARK: Taking apart

    private static let raised: [Character: Character] = ["⁰": "0", "¹": "1", "²": "2", "³": "3", "⁴": "4", "⁵": "5", "⁶": "6", "⁷": "7", "⁸": "8", "⁹": "9", "⁻": "-", "⁺": "+"]
    /// Signs that can be written in several ways.
    private static let signs = [("!=", "≠"), (">=", "≥"), ("<=", "≤"), ("+-", "±"), ("->", "→"), ("×", "*"), ("÷", "/")]
    private static let money = Set("$€£¥")
    /// In small letters, and each sign in one way.
    private static func written(_ s: String, raises: Bool = true) -> String {
        var t = "", wasRaised = false
        for c in s.precomposedStringWithCanonicalMapping {
            // 2½ is not 21⁄2
            if let u = c.unicodeScalars.first?.value, (0xBC...0xBE).contains(u) || (0x2150...0x215E).contains(u), t.last?.isNumber == true { t.append(" ") }
            if let r = raised[c] { if raises, !wasRaised { t.append("^") }; t.append(r); wasRaised = true } else { t.append(c); wasRaised = false }
        }
        t = Words.plain(t).replacingOccurrences(of: "\u{2044}", with: "/")
        for (a, b) in signs where t.contains(a) { t = t.replacingOccurrences(of: a, with: b) }
        t = t.replacingOccurrences(of: "(?<=[0-9)]) ?· ?(?=[\\p{L}0-9(])|(?<=[0-9]) ?x ?(?=[0-9])", with: "*", options: .regularExpression)
        // don't, do not
        if t.contains("t") {
            t = t.replacingOccurrences(of: "\\bcan'?t\\b", with: "cannot", options: .regularExpression).replacingOccurrences(of: "\\bwon't\\b", with: "will not", options: .regularExpression)
            t = t.replacingOccurrences(of: "\\b(do|does|did|is|are|was|were|has|have|had|would|could|should)n'?t\\b", with: "$1 not", options: .regularExpression)
        }
        // .5 is 0.5
        t = t.replacingOccurrences(of: "(^|[\\s(+*/=<>~≈$€£-])[.,](?=[0-9])", with: "$10.", options: .regularExpression)
        // U.S.A. is one word
        t = t.replacingOccurrences(of: "(?<=\\p{L})\\.(?=\\p{L}(?:\\.|$|\\s))", with: "", options: .regularExpression)
        // Thousands with a space between
        t = t.replacingOccurrences(of: "(?<![0-9.,])([0-9]{1,3})((?: [0-9]{3})+)(?![0-9])", with: "$1\u{1}$2", options: .regularExpression)
        if t.contains("\u{1}") { t = t.replacingOccurrences(of: "\u{1} ([0-9]{3})(?: ([0-9]{3}))?(?: ([0-9]{3}))?", with: "$1$2$3", options: .regularExpression) }
        return t
    }
    /// `splits`: a comma parts numbers and is never in one.
    private static func pieces(_ s: String, raises: Bool = true, splits: Bool = false) -> [Piece] {
        let c = Array(written(s, raises: raises))
        var out: [Piece] = [], n = 0
        func isDigit(_ k: Int) -> Bool { c.indices.contains(k) && c[k].isASCII && c[k].isNumber }
        while n < c.count {
            let x = c[n]
            if isDigit(n) || x == "-" && isDigit(n + 1) && (n == 0 || !(c[n - 1].isLetter || c[n - 1].isNumber || c[n - 1] == ")" || c[n - 1] == " " && n > 1 && isMinus(c, n))) {
                var s = String(x)
                n += 1
                while isDigit(n) || n < c.count && isDigit(n + 1) && isDigit(n - 1) && (c[n] == "." || c[n] == "," && !splits || c[n] == "'" && isDigit(n + 2) && isDigit(n + 3)) { s.append(c[n]); n += 1 }
                out.append(.number(s))
            } else if x.isLetter || x.isNumber {
                var s = ""
                while n < c.count, !isDigit(n), c[n].isLetter || c[n].isNumber || c[n] == "'" && n + 1 < c.count && c[n + 1].isLetter { if c[n] != "'" { s.append(c[n]) }; n += 1 }
                out.append(.word(s))
            } else {
                // Minus between numbers or words is only a hyphen; the other signs carry a meaning
                if !x.isWhitespace, !".,;:!?\"'()[]{}…·•¿¡-_".contains(x) { out.append(.sign(x)) }
                n += 1
            }
        }
        // €5 and 5 €
        for k in out.indices.dropLast() { if case .sign(let m) = out[k], money.contains(m), case .number = out[k + 1] { out.swapAt(k, k + 1) } }
        return out
    }
    /// A minus with a space before it: after a number or a single letter it takes away (x −1), after a word it belongs to the number.
    private static func isMinus(_ c: [Character], _ n: Int) -> Bool { let a = c[n - 2]; return a.isNumber || a == ")" || a.isLetter && (n < 4 || !c[n - 3].isLetter) }
    /// Signs that mostly mean nothing (well-known, leaf (green), Paris!) and sometimes everything: −x, Cl⁻, n!, 2·(3+4).
    private static func marks(_ s: String) -> String {
        let c = Array(written(s))
        // The longest word: km/h (speed) is no sum
        let longest = c.split { !$0.isLetter }.map(\.count).max() ?? 0
        let isMaths = c.contains { "+*=<>^√∫∑±≤≥≠".contains($0) } || longest < 4 && c.contains("/")
        var out = ""
        for (n, x) in c.enumerated() {
            let a = n > 0 ? c[n - 1] : " ", b = n + 1 < c.count ? c[n + 1] : " "
            func isEdge(_ c: Character) -> Bool { c.isWhitespace || "([{=+*/,;<>".contains(c) }
            switch x {
            case "-":
                // Between two words or numbers it is a hyphen; before a number it belongs to the number
                let takesAway = a == " " && n > 1 && isMinus(c, n)
                if isMaths ? !b.isNumber || !isEdge(a) || takesAway : (isEdge(a) && (b.isLetter || b == "(" || money.contains(b) || b.isNumber && takesAway)) || (a.isLetter && (b.isWhitespace || b == "+" || b == ")") && c.count <= 12) { out.append(x) }
            case "!": if longest < 2 || isMaths, a.isNumber || a == ")" || a.isLetter && (n < 2 || !c[n - 2].isLetter) { out.append(x) }
            case "(", ")", "[", "]", "{", "}": if isMaths { out.append(x) }
            default: break
            }
        }
        return out
    }
    /// 0.5, 1/2 and 2 1/2 as one number.
    private static func amount(_ p: [Piece]) -> (Double, isFraction: Bool)? {
        func whole(_ x: Piece) -> Double? { if case .number(let s) = x { values(s).first } else { nil } }
        switch p.count {
        case 1: return whole(p[0]).map { ($0, false) }
        case 3: guard p[1] == .sign("/"), let a = whole(p[0]), let b = whole(p[2]), b != 0 else { return nil }; return (a / b, true)
        case 4: guard p[2] == .sign("/"), let w = whole(p[0]), let a = whole(p[1]), let b = whole(p[3]), w >= 0, a > 0, b > a else { return nil }; return (w + a / b, true)
        default: return nil
        }
    }
    private static func isSame(_ a: [Piece], _ b: [Piece]) -> Bool { if let x = amount(a), let y = amount(b) { abs(x.0 - y.0) < 1e-9 } else { false } }
    /// 0.5 and 1/2.
    static func isSameAmount(_ a: String, _ b: String) -> Bool { a.count < 24 && b.count < 24 && a.contains(where: \.isNumber) && b.contains(where: \.isNumber) && isSame(pieces(a), pieces(b)) }
    /// How a number can be read; the usual way first.
    private static func values(_ s: String) -> [Double] {
        let isNegative = s.hasPrefix("-"), t = s.replacingOccurrences(of: "'", with: "").drop { $0 == "-" }
        let commas = t.filter { $0 == "," }.count, dots = t.filter { $0 == "." }.count
        func v(_ x: String) -> Double? { Double(x).map { isNegative ? -$0 : $0 } }
        func isGrouped(_ c: Character) -> Bool { let p = t.split(separator: c, omittingEmptySubsequences: false); return p.count > 1 && (1...3).contains(p[0].count) && p[0] != "0" && p.dropFirst().allSatisfy { $0.count == 3 } }
        let bare = t.filter(\.isNumber)
        if commas == 0, dots == 0 { return [v(bare)].compactMap(\.self) }
        if commas > 0, dots > 0 {
            // The last sign is the decimal one
            let last = t.lastIndex { $0 == "," || $0 == "." }!
            return [v(t[..<last].filter(\.isNumber) + "." + t[t.index(after: last)...])].compactMap(\.self)
        }
        let sign: Character = commas > 0 ? "," : "."
        let asPoint = commas + dots == 1 ? v(t.replacingOccurrences(of: ",", with: ".")) : nil, asGroup = isGrouped(sign) ? v(bare) : nil
        return (sign == "," ? [asGroup, asPoint] : [asPoint, asGroup]).compactMap(\.self)
    }
    private static let names: [String: String] = ["zero": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10", "eleven": "11", "twelve": "12", "thirteen": "13", "fourteen": "14", "fifteen": "15", "sixteen": "16", "seventeen": "17", "eighteen": "18", "nineteen": "19", "twenty": "20", "thirty": "30", "forty": "40", "fifty": "50", "sixty": "60", "seventy": "70", "eighty": "80", "ninety": "90"]
    private static let denials: Set<String> = ["not", "no", "never", "without", "nicht", "kein", "keine", "nie", "ohne", "ne", "pas", "non", "sans", "nunca", "sin"]

    // MARK: Comparing

    private static func one(_ given: String, _ right: String, _ isWord: (String) -> Bool) -> Judgement {
        if given == right { return .right }
        var g = pieces(given), r = pieces(right)
        // Only signs: compared as they are
        guard !r.isEmpty, !g.isEmpty else { return given.filter { !$0.isWhitespace } == right.filter { !$0.isWhitespace } ? .right : .wrong }
        if g != r {
            func bare(_ p: [Piece]) -> [Piece] { if p.count > 1, case .word(let w) = p[0], ["a", "an", "the", "to"].contains(w) { Array(p.dropFirst()) } else { p } }
            (g, r) = (bare(g), bare(r))
        }
        if g == r {
            // its and it's
            let marks = { (s: String) in written(s).components(separatedBy: "'").dropLast().filter { $0.last?.isLetter == true }.count }
            if marks(given) != marks(right), letters(given, right) == .right { return .slip("Written “\(short(right))”.") }
            return letters(given, right)
        }
        // 2,3,5 and 2, 3, 5
        if pieces(given, splits: true) == pieces(right, splits: true) {
            let numbers = pieces(right, splits: true).filter { if case .number = $0 { true } else { false } }.count
            return numbers > 2 && !given.contains(where: \.isLetter) || given.contains("(") && right.contains("(") ? .right : .close("The comma can part two numbers or be in one.")
        }
        if let a = amount(g), let b = amount(r), a.isFraction || b.isFraction { return abs(a.0 - b.0) < 1e-9 ? .close("It is the same number, written in another way.") : .wrong }
        // Ca²⁺ and Ca²⁻, x+1 and x−1
        let plus = { (s: String) in s.filter { $0 == "+" || $0 == "⁺" }.count }, minus = { (s: String) in s.filter { "-−–⁻".contains($0) }.count }
        if plus(given) != plus(right), minus(given) != minus(right), plus(given) + minus(given) == plus(right) + minus(right) { return .wrong }
        if pieces(given, raises: false) == pieces(right, raises: false) { return .close("A raised number can mean something else.") }
        func joined(_ p: [Piece]) -> String? { var s = ""; for x in p { guard case .word(let w) = x else { return nil }; s += w }; return s }
        if g.count != r.count, let a = joined(g), a == joined(r) { return .slip("Written “\(short(right))”.") }
        if g.count == r.count, isTurned(g, r) { return .close("The same words in another order.") }
        guard g.count == r.count else { return lengths(g, r) }

        var slips: [String] = [], close: String?, same = 0, small = 0
        for (a, b) in zip(g, r) {
            if a == b { same += 1; continue }
            switch (a, b) {
            case (.number(let x), .number(let y)):
                let v = values(x), w = values(y)
                guard let p = v.first, let q = w.first else { return .wrong }
                // More places than the computer compares
                if p == q, max(x.count, y.count) > 15 { close = "The long numbers are not written in the same way." } else if p == q { same += 1 } else if !Set(v).isDisjoint(with: w) { close = "The point or comma in the number can be read in two ways." } else { return .wrong }
            case (.sign("&"), .word(let w)), (.word(let w), .sign("&")): if ["and", "und", "y", "et", "e"].contains(w) { same += 1 } else { return .wrong }
            case (.sign("%"), .word(let w)), (.word(let w), .sign("%")): if ["percent", "prozent"].contains(w) { same += 1 } else { return .wrong }
            case (.number(let x), .word(let y)): if names[y] == x { same += 1 } else { return .wrong }
            case (.word(let x), .number(let y)): if names[x] == y { same += 1 } else { return .wrong }
            case (.word(let x), .word(let y)):
                switch word(x, y, isWord) {
                case .right: same += 1
                case .slip(let s): slips.append(s); same += 1
                case .close(let s): close = s
                case .wrong: if max(x.count, y.count) < 4, !denials.contains(x), !denials.contains(y), x.first?.isASCII == true { small += 1 } else { return .wrong }
                }
            default: return .wrong
            }
        }
        // A little word is different, and the rest is right
        if small > 0 { if same > small, r.count > 1 { close = close ?? "One little word is different." } else { return .wrong } }
        if let close { return .close(close) }
        return slips.isEmpty ? .right : .slip(slips.joined(separator: " "))
    }
    /// July 14, 1789 and 14 July 1789. Not for sums.
    private static func isTurned(_ g: [Piece], _ r: [Piece]) -> Bool {
        guard r.count < 100, r.contains(where: { if case .word(let w) = $0 { w.count >= 3 } else { false } }), !r.contains(where: { if case .sign = $0 { true } else { false } }) else { return false }
        var rest = r
        for p in g { guard let k = rest.firstIndex(of: p) else { return false }; rest.remove(at: k) }
        return true
    }
    private static func short(_ s: String) -> String { s.count > 80 ? s.prefix(80) + "…" : s }

    /// The same but for small and capital letters. In a very short answer they can be the point: Mg and mg, CO and Co.
    private static func letters(_ given: String, _ right: String) -> Judgement {
        let a = given.filter(\.isLetter), b = right.filter(\.isLetter)
        guard a != b, b.count <= 3, a.lowercased() == b.lowercased() else { return .right }
        // No, Yes: these are no signs of chemistry
        if denials.contains(b.lowercased()) || ["yes", "ja", "si", "oui"].contains(b.lowercased()) { return .right }
        if b.count == 3, a.dropFirst() == b.dropFirst(), b.dropFirst().allSatisfy(\.isLowercase) { return .right }
        return .close("Small and capital letters are different.")
    }
    private static func lengths(_ g: [Piece], _ r: [Piece]) -> Judgement {
        let (few, many) = g.count < r.count ? (g, r) : (r, g)
        // Every piece of the shorter one stands in the longer one, in the same order
        var rest = many[...], extra: [Piece] = [], isInside = true
        for p in few { guard let k = rest.firstIndex(of: p) else { isInside = false; break }; extra += rest[rest.startIndex..<k]; rest = rest[(k + 1)...] }
        let weight = { (p: [Piece]) in p.contains { if case .word(let w) = $0 { w.count >= 4 || w.first?.isASCII == false } else if case .number = $0 { true } else { false } } }
        guard isInside, weight(few) else { return .wrong }
        extra += rest
        if extra.contains(where: { if case .word(let w) = $0 { denials.contains(w) } else { false } }) { return .close("There is a “not” in only one of them.") }
        return .close(g.count < r.count ? "Something is missing." : "There is more in your answer.")
    }

    /// Different ends or beginnings of words with different meanings.
    private static let ends: [[String]] = [["ate", "ite", "ide", "ic", "ous", "ine"], ["ane", "ene", "yne", "an", "en", "in"], ["ol", "al", "one", "yl"], ["ase", "ose"], ["a", "i", "o", "um", "us", "on", "e", "es", "is", "as", "os"], ["er", "or", "ee"], ["ion", "ium"]]
    private static let begins: [[String]] = [["hyper", "hypo"], ["inter", "intra", "intro"], ["ante", "anti"], ["endo", "ecto", "exo", "epi"], ["macro", "micro"], ["pre", "pro", "per", "peri", "para"], ["ab", "ad"], ["im", "em", "in", "en", "un"], ["pro", "eu"], ["meso", "meta"], ["super", "supra", "sub"]]

    private static func word(_ a: String, _ b: String, _ isWord: (String) -> Bool) -> Judgement {
        if a == b { return .right }
        let x = Array(Words.fold(a)), y = Array(Words.fold(b))
        func umlauts(_ s: String) -> String { s.replacingOccurrences(of: "ä", with: "ae").replacingOccurrences(of: "ö", with: "oe").replacingOccurrences(of: "ü", with: "ue").replacingOccurrences(of: "ß", with: "ss").replacingOccurrences(of: "æ", with: "ae").replacingOccurrences(of: "ø", with: "oe").replacingOccurrences(of: "œ", with: "oe") }
        if umlauts(a) == umlauts(b) { return .right }
        if x == y { return isWord(a) ? .close("“\(a)” is another word than “\(b)”.") : .slip("Written “\(b)”.") }
        // In writing without letters for sounds, one sign is a whole word
        guard y.count >= 5, y.count <= 60, x.first == y.first, abs(x.count - y.count) <= 2, y.allSatisfy({ $0.unicodeScalars.first!.value < 0x0E00 }) else { return .wrong }
        guard edits(x, y) <= (y.count >= 10 ? 2 : 1) else { return .wrong }
        let s = String(x), t = String(y)
        let isOtherEnd = ends.contains { g in g.contains { e in s.hasSuffix(e) && g.contains { f in e != f && t.hasSuffix(f) && s.dropLast(e.count) == t.dropLast(f.count) } } }
        let isOtherBegin = begins.contains { g in g.contains { e in s.hasPrefix(e) && g.contains { f in e != f && t.hasPrefix(f) && s.dropFirst(e.count) == t.dropFirst(f.count) } } }
        if isOtherEnd || isOtherBegin { return .close("“\(a)” can mean something else than “\(b)”.") }
        if isWord(a) || isWord(a.capitalized) { return .close("“\(a)” is a word too. Did you mean “\(b)”?") }
        return .slip("Written “\(b)”.")
    }
    /// One changed, missing, added or swapped letter each.
    static func edits(_ a: [Character], _ b: [Character]) -> Int {
        var two: [Int] = [], one = Array(0...b.count)
        for i in 1...max(1, a.count) where !a.isEmpty {
            var now = [i]
            for j in 1...max(1, b.count) where !b.isEmpty {
                var v = min(one[j] + 1, now[j - 1] + 1, one[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { v = min(v, two[j - 2] + 1) }
                now.append(v)
            }
            (two, one) = (one, now)
        }
        return one.last ?? 0
    }
}
