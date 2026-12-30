import Foundation
import Testing
@testable import TutorCore

/// What a review found. Each of these was wrong once.
@Suite struct ReviewTests {
    enum Kind { case right, slip, close, wrong }
    func kind(_ a: String, _ b: String) -> Kind { switch Judge.typed(a, right: [b]) { case .right: .right; case .slip: .slip; case .close: .close; case .wrong: .wrong } }

    @Test func signsThatCarryTheMeaning() {
        for (a, b) in [("sin x", "-sin x"), ("x", "-x"), ("-x", "x"), ("2*3+4", "2*(3+4)"), ("n", "n!"), ("5", "5!"), ("Cl", "Cl-"), ("-(a+b)", "(a+b)")] { #expect(kind(a, b) != .right && kind(a, b) != .slip, "\(a) for \(b)") }
        for (a, b) in [("x+1", "x-1"), ("Ca2-", "Ca2+"), ("Ca²⁻", "Ca²⁺")] { #expect(kind(a, b) == .wrong, "\(a) for \(b)") }
        // And where they mean nothing
        for (a, b) in [("well known", "well-known"), ("Paris", "Paris!"), ("the leaf green", "the leaf (green)"), ("B 12", "B-12"), ("Sí", "¡Sí!"), ("1914 – 1918", "1914-1918"), ("- Paris", "Paris"), ("2 * 3", "2*3"), ("-5", "−5"), ("Smith-Jones", "Smith Jones")] { #expect(kind(a, b) == .right, "\(a) for \(b)") }
    }
    @Test func pointsWithoutAZeroAndFractions() {
        for (a, b) in [(".5", "0.5"), ("0.5", ".5"), ("-.5", "-0.5"), (",5", "0,5"), ("1/2", "½"), ("2 1/2", "2½"), ("$.50", "$0.50")] { #expect(kind(a, b) == .right, "\(a) for \(b)") }
        for (a, b) in [(".5", "5"), ("21/2", "2½"), ("1/3", "½"), ("0.6", "1/2")] { #expect(kind(a, b) == .wrong, "\(a) for \(b)") }
        #expect(kind("0.5", "½") == .close); #expect(kind("2.5", "2 1/2") == .close)
    }
    @Test func everydayWaysOfWriting() {
        for (a, b) in [("2,3,5", "2, 3, 5"), ("(3,4)", "(3, 4)"), ("(3, 4)", "(3,4)"), ("salt & pepper", "salt and pepper"), ("50 percent", "50%"), ("5€", "€5"), ("$5", "5 $"), ("6 x 7", "6 × 7"), ("6*7", "6 × 7"), ("2·3", "2*3"), ("x>=5", "x ≥ 5"), ("x -1=0", "x-1=0"), ("twenty", "20"), ("I don't know", "I do not know"), ("dont go", "don't go"), ("10^-3", "10⁻³"), ("SO4^2-", "SO₄²⁻"), ("km/h speed", "km/h (speed)"), ("It was 1914", "It was 1914!"), ("no", "No"), ("1'000", "1000"), ("can't", "cannot")] { #expect(kind(a, b) == .right, "\(a) for \(b)") }
        for (a, b) in [("July 14, 1789", "14 July 1789"), ("1914 -1918", "1914-1918"), ("3 5", "3 -5"), ("3,4", "3, 4"), ("3.14159265358979323800", "3.14159265358979323846"), ("$5", "-$5"), ("a/bc", "a/(bc)")] { #expect(kind(a, b) == .close, "\(a) for \(b)") }
        for (a, b) in [("its", "it's"), ("were", "we're")] { #expect(kind(a, b) == .slip, "\(a) for \(b)") }
        for (a, b) in [("56", "5'6\""), ("temperature 5", "temperature -5"), ("x-1", "1-x"), ("3.4", "3, 4"), ("50", "50%"), ("5€", "$5")] { #expect(kind(a, b) != .right && kind(a, b) != .slip, "\(a) for \(b)") }
        // The spell checker knows German nouns only with a capital
        #expect({ if case .close = Judge.typed("Kirsche", right: ["Kirche"], isWord: { $0 == "Kirsche" }) { true } else { false } }())
    }
    @Test func theSameAmountOnAnotherCard() {
        #expect({ if case .close = Judge.typed("1/2", right: ["0.5"], others: ["1/2"]) { true } else { false } }())
        var d = Document(); let c = d.addCourse("a")
        for (f, b) in [("cos 60°", "0.5"), ("chance of heads", "1/2"), ("a", "7"), ("b", "9"), ("c", "3")] { d.put(Card(course: c, front: f, back: b)) }
        for seed in 0..<200 {
            for i in Quiz.make(d, course: c, count: 5, kinds: [.choice, .match], seed: UInt64(seed)).items {
                if ["cos 60°", "chance of heads"].contains(i.prompt) { #expect(!(i.choices.contains("0.5") && i.choices.contains("1/2"))) }
                #expect(!(i.partners.contains("0.5") && i.partners.contains("1/2")))
            }
        }
    }
    @Test func oddMarkdownIsReadInTime() {
        let c = ContinuousClock()
        #expect(c.measure { _ = Text.typed(String(repeating: "**a ", count: 10_000)) } < .seconds(5))
    }
    @Test func theMarkForAWholeList() throws {
        var d = Document(); let c = d.addCourse("a")
        #expect(try Incoming(Data("#separator:tab\n#tags:written-by-model\nOne\t1\n".utf8)).outcome(course: c, in: d).cards.first?.origin == .model)
    }
    @Test func frontsThatOnlyLookTheSame() {
        var d = Document(); let c = d.addCourse("a")
        for (f, b) in [("schon", "already"), ("schön", "beautiful"), ("Co", "cobalt"), ("CO", "carbon monoxide"), ("Polish", "from Poland"), ("polish", "make shiny"), ("big ", "large"), ("big", "huge")] { d.put(Card(course: c, front: f, back: b)) }
        var seen = Set<String>()
        for seed in 0..<100 {
            for i in Quiz.make(d, course: c, count: 9, kinds: [.typed], seed: UInt64(seed)).items {
                func say(_ s: String) -> Quiz.Verdict { var q = Quiz([i]); q.reply(0, .text(s)); return q.judge(0) }
                seen.insert(i.prompt)
                switch i.prompt {
                case "schön": #expect(say("already") == .wrong && say("beautiful") == .right)
                case "schon": #expect(say("beautiful") == .wrong && say("already") == .right)
                case "Co": #expect(say("cobalt") == .right && say("carbon monoxide").isRight == nil)
                case "polish": #expect(say("make shiny") == .right && say("from Poland").isRight == nil)
                case "big": #expect(say("large") == .right && say("huge") == .right)
                default: break
                }
            }
            for i in Quiz.make(d, course: c, count: 9, kinds: [.choice], seed: UInt64(seed)).items where i.prompt == "schön" { #expect(!i.choices.contains("already")) }
        }
        #expect(seen.isSuperset(of: ["schön", "schon", "Co", "polish", "big"]))
    }
    @Test func aListKeepsWhoWroteIt() throws {
        var d = Document(); let a = d.addCourse("a"), b = d.addCourse("b")
        d.put(Card(course: a, front: "One", back: "1", origin: .model, tags: ["x"]))
        var changed = Card(course: a, front: "Two", back: "2", origin: .model); changed.isChanged = true; d.put(changed)
        d.put(Card(course: a, front: "Three", back: "3", tags: ["model railway"]))
        for file in [Exchange.table(d.cards.all, d), Exchange.anki(d.cards.all, d)] {
            let o = try Incoming(file).outcome(course: b, in: d).cards
            #expect(o.map(\.origin) == [.model, .model, .imported] && o.map(\.isChanged) == [false, true, false])
            #expect(o[0].tags == ["x"] && o[1].tags.isEmpty && o[2].tags.count == 1)
        }
    }
    @Test func onlyOtherWordsCountAsChanged() throws {
        var d = Document(); let c = d.addCourse("a")
        let id = d.put(Draft(course: c, passage: nil, origin: .model, thing: .card(Card(course: c, front: "Q", back: "A", origin: .model))))
        try d.take(id, as: .card(Card(course: c, front: "Q", back: "A", both: true, origin: .model, tags: ["exam"])))
        #expect(d.cards.last?.isChanged == false && d.cards.last?.origin == .model && d.cards.last?.memory.count == 2)
    }
    @Test func matchingFromAModelSaysSo() {
        var d = Document(); let c = d.addCourse("a")
        for (f, b) in [("red", "rot"), ("blue", "blau"), ("green", "grün"), ("yellow", "gelb")] { var x = Card(course: c, front: f, back: b, origin: .model); x.isChanged = true; d.put(x) }
        let i = Quiz.make(d, course: c, count: 1, kinds: [.match], seed: 1).items.first
        #expect(i?.kind == .match && i?.origin == .model && i?.isChanged == true)
    }
    @Test func aQuizThatEndsEarly() {
        var q = Quiz((0..<10).map { Quiz.Item(id: $0, kind: .typed, prompt: "?", right: ["yes"]) })
        for n in 0..<2 { q.reply(n, .text("yes")); q.judge(n) }
        let r = q.result(course: nil, at: 1, day: today, isTest: false, seconds: 3)
        #expect(r.count == 2 && r.right == 2)
    }
    @Test func knownFollowsTheAim() {
        var d = Document(); let c = d.addCourse("a")
        var x = Card(course: c, front: "Q", back: "A")
        x.memory[0] = Memory(); x.memory[0].phase = .known; (x.memory[0].stability, x.memory[0].difficulty, x.memory[0].last, x.memory[0].interval) = (22, 5, today, 22)
        d.put(x)
        #expect(Progress(d, day: today).known == 1)
        d.settings.wanted = 95
        #expect(Progress(d, day: today).known == 0)
    }
    @Test func theEndOfALongBook() throws {
        // Much markup and few words: nothing is left out
        let page = "<html><body>" + String(repeating: "<p class=\"\(String(repeating: "x", count: 900))\">Word.</p>", count: 2_200) + "</body></html>"
        func book(_ page: String, _ last: String) throws -> Text {
            let ids = 0..<4
            return try Text.read(ZipWriter.write([("mimetype", Data("application/epub+zip".utf8)), ("META-INF/container.xml", Data("<container><rootfiles><rootfile full-path=\"b.opf\"/></rootfiles></container>".utf8)),
                ("b.opf", Data("<package><manifest>\(ids.map { "<item id=\"i\($0)\" href=\"\($0).xhtml\"/>" }.joined())<item id=\"e\" href=\"e.xhtml\"/></manifest><spine>\(ids.map { "<itemref idref=\"i\($0)\"/>" }.joined())<itemref idref=\"e\"/></spine></package>".utf8))]
                + ids.map { ("\($0).xhtml", Data(page.utf8)) } + [("e.xhtml", Data("<html><body><p>\(last)</p></body></html>".utf8))]), name: "a.epub")
        }
        let t = try book(page, "The very end.")
        #expect(t.passages.last?.text.contains("The very end.") == true && t.note == nil)
        // Really too long: it is said
        let long = try book("<html><body>" + String(repeating: "<p>\(String(repeating: "word ", count: 200))</p>", count: 700) + "</body></html>", "The very end.")
        #expect(long.note != nil && long.passages.last?.text.contains("The very end.") != true)
    }
    @Test func wordsBeforeATextBox() throws {
        let x = "<w:document xmlns:w=\"x\"><w:body><w:p><w:r><w:t>Before the box.</w:t></w:r><w:r><w:txbxContent><w:p><w:r><w:t>In the box.</w:t></w:r></w:p></w:txbxContent></w:r><w:r><w:t>After the box.</w:t></w:r></w:p></w:body></w:document>"
        let t = try Text.read(ZipWriter.write([("[Content_Types].xml", Data("<Types/>".utf8)), ("word/document.xml", Data(x.utf8))]), name: "a.docx").passages.map(\.text).joined(separator: "\n")
        for s in ["Before the box.", "In the box.", "After the box."] { #expect(t.contains(s)) }
    }
    /// A small disk of its own that is full at the first save.
    @Test func aFullDiskAtTheFirstSave() throws {
        let place = FileManager.default.temporaryDirectory.appendingPathComponent("novrin-tutor-full-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: place.appendingPathComponent("disk"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: place) }
        @discardableResult func run(_ a: [String]) throws -> Int32 { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil"); p.arguments = a; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; try p.run(); ended(p); return p.terminationStatus }
        let image = place.appendingPathComponent("a.dmg").path, disk = place.appendingPathComponent("disk")
        try #require(try run(["create", "-quiet", "-size", "2m", "-fs", "HFS+", "-volname", "tutor-test", image]) == 0)
        try #require(try run(["attach", "-quiet", "-nobrowse", "-mountpoint", disk.path, image]) == 0)
        defer { _ = try? run(["detach", "-quiet", "-force", disk.path]) }
        let folder = disk.appendingPathComponent("data"), k = Keeper(folder: folder)
        #expect(try k.claim())
        _ = k.load()
        let filler = disk.appendingPathComponent("filler"), f = open(filler.path, O_WRONLY | O_CREAT, 0o600)
        let some = [UInt8](repeating: 1, count: 4_096)
        while write(f, some, some.count) == some.count {}
        // Room for the beginning of the file, not for all of it
        ftruncate(f, lseek(f, 0, SEEK_END) - 12_288); fsync(f)
        close(f)
        var d = Document(); _ = d.addCourse("Kept")
        #expect(throws: (any Error).self) { try k.save(d, revision: 1) }
        #expect(throws: (any Error).self) { try k.save(d, revision: 1) }
        try FileManager.default.removeItem(at: filler)
        // There is room again: the next try works
        #expect(throws: Never.self) { try k.save(d, revision: 1) }
        #expect(try Keeper.look(k.file) == d)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).allSatisfy { !$0.hasPrefix(".half-") })
    }
    @Test func anOldSaveNeverLandsOnACopy() throws {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("novrin-tutor-old-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: f) }
        let k = Keeper(folder: f); _ = k.load()
        var a = Document(); _ = a.addCourse("Copy")
        try k.save(a, revision: 1)
        let copy = f.appendingPathComponent("copy.novrintutor")
        try k.saveCopy(to: copy)
        var b = a; _ = b.addCourse("Later")
        try k.save(b, revision: 2)
        _ = try k.bringBack(copy)
        // The thread that saved the second state wakes up only now
        try k.save(b, revision: 2)
        #expect(try Keeper.look(k.file) == a)
    }
}
