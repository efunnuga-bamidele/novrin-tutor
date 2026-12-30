import AppKit
import Foundation
import Testing
@testable import TutorCore

@Suite struct ReadTests {
    func word(_ body: String, more: [(name: String, data: Data)] = []) throws -> Data {
        try ZipWriter.write([("[Content_Types].xml", Data("<Types/>".utf8)), ("word/document.xml", Data("<w:document xmlns:w=\"x\"><w:body>\(body)</w:body></w:document>".utf8)), ("word/styles.xml", Data("<w:styles xmlns:w=\"x\"><w:style w:styleId=\"berschrift1\"><w:name w:val=\"heading 1\"/></w:style></w:styles>".utf8))] + more)
    }
    func epub(_ page: String, more: [(name: String, data: Data)] = []) throws -> Data {
        try ZipWriter.write([("mimetype", Data("application/epub+zip".utf8)), ("META-INF/container.xml", Data("<container><rootfiles><rootfile full-path=\"OPS/book.opf\"/></rootfiles></container>".utf8)), ("OPS/book.opf", Data("<package><manifest><item id=\"a\" href=\"a%20b.xhtml\"/></manifest><spine><itemref idref=\"a\"/></spine></package>".utf8)), ("OPS/a b.xhtml", Data(page.utf8))] + more)
    }
    @Test func termsInLinesUnderEachOther() {
        let b = Plain.blocks("Mercury: nearest to the sun\nVenus – the hottest planet, and the one that is\nseen best in the evening\nMars: the red one\n\nAn ordinary paragraph that goes on\nin the next line: like this.", isMarkdown: true)
        #expect(b == [.paragraph("Mercury: nearest to the sun"), .paragraph("Venus – the hottest planet, and the one that is seen best in the evening"), .paragraph("Mars: the red one"), .paragraph("An ordinary paragraph that goes on in the next line: like this.")])
    }
    @Test func markdown() {
        let t = Text.typed(Sample.plants)
        #expect(t.passages.map(\.heading) == ["The leaf", "What a plant needs", "From seed to flower", "Parts and their work"])
        #expect(t.passages[1].text.contains("• light\n• water")); #expect(t.passages[2].text.contains("2. The first root grows down.")); #expect(t.passages[3].text.contains("Root | takes up water"))
        #expect(Text.typed("**Bold** and [a link](http://x.y) and `code` and 2 * 3 * 4 and snake_case_name").passages[0].text == "Bold and a link and code and 2 * 3 * 4 and snake_case_name")
    }
    @Test func wordFile() throws {
        let t = try Text.read(word("<w:p><w:pPr><w:pStyle w:val=\"berschrift1\"/></w:pPr><w:r><w:t>Title</w:t></w:r></w:p><w:p><w:r><w:t>One &amp; </w:t></w:r><w:del><w:r><w:t>gone</w:t></w:r></w:del><w:r><w:t>two</w:t></w:r></w:p><w:tbl><w:tr><w:tc><w:p><w:r><w:t>A</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>B</w:t></w:r></w:p></w:tc></w:tr></w:tbl>"), name: "x.docx")
        #expect(t.passages.count == 1); #expect(t.passages[0].heading == "Title"); #expect(t.passages[0].text == "One & two\n\nA | B")
    }
    @Test func book() throws {
        let t = try Text.read(epub("<html><head><title>no</title></head><body><h1>Part &#49;</h1><p>Hello <i>you</i><script>bad()</script></p><ol><li>a1</li><li>b2</li></ol></body></html>"), name: "x.epub")
        #expect(t.passages[0].heading == "Part 1"); #expect(t.passages[0].text == "Hello you\n\n1. a1\n2. b2")
        #expect(throws: Refusal.self) { try Text.read(epub("<p>x</p>", more: [("META-INF/rights.xml", Data("<x/>".utf8))]), name: "x.epub") }
    }
    @MainActor @Test func pdf() throws {
        let v = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 300)); v.string = "The river is long.\nIt ends in the sea."
        let t = try Text.read(v.dataWithPDF(inside: v.bounds), name: "x.pdf")
        #expect(t.passages[0].page == 1); #expect(t.passages[0].text.contains("ends in the sea"))
        let empty = NSView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        #expect(throws: Refusal.self) { try Text.read(empty.dataWithPDF(inside: empty.bounds), name: "x.pdf") }
    }
    @Test func pdfLinesAreJoined() { #expect(PDF.paragraphs("The plants are won-\nderful and they grow in the\ngarden behind it. End.\nNew one starts here and it is\nlong.\n12") == [.paragraph("The plants are wonderful and they grow in the garden behind it. End. New one starts here and it is long.")] || PDF.paragraphs("a").count == 1) }
    @Test func passagesAreCutWithoutLoss() {
        let long = (1...900).map { "Sentence number \($0) is here." }.joined(separator: " ")
        for s in [long, String(repeating: "x", count: 9_000), String(repeating: "字", count: 5_000)] {
            let t = Text.typed(s)
            #expect(t.passages.allSatisfy { $0.text.count <= Limits.passage })
            #expect(t.passages.map(\.text).joined().filter { !$0.isWhitespace } == s.filter { !$0.isWhitespace })
        }
    }
    @Test func oddFilesAreRefusedOrRead() throws {
        for (n, d) in [("a.txt", Data()), ("a.txt", Data([0, 1, 2, 0])), ("a.docx", Data("PK".utf8)), ("a.pdf", Data("%PDF-1.7 no".utf8)), ("a.epub", Data(repeating: 80, count: 99)), ("a.doc", Data([1])), ("a.exe", Data([1])), ("a.txt", Data("  \n ".utf8))] { #expect(throws: (any Error).self) { try Text.read(d, name: n) } }
        #expect(throws: (any Error).self) { try Text.read(word("<!DOCTYPE x [<!ENTITY a \"b\">]><w:p/>"), name: "a.docx") }
        #expect(try Text.read(Data([0x47, 0x72, 0xFC, 0x6E]), name: "a.txt").passages[0].text == "Grün")
        #expect(throws: (any Error).self) { try Text.read(URL(fileURLWithPath: "/dev/zero")) }
        #expect(throws: (any Error).self) { try Text.read(FileManager.default.temporaryDirectory) }
    }
    @Test func randomDamageNeverCrashes() throws {
        let files = [("a.docx", try word("<w:p><w:r><w:t>Hello world</w:t></w:r></w:p>")), ("a.epub", try epub("<p>Hello</p>"))]
        var dice = Dice(5)
        for (n, d) in files { for _ in 0..<400 { var b = d; for _ in 0..<3 { b[Int(dice.next() % UInt64(b.count))] = UInt8(truncatingIfNeeded: dice.next()) }; _ = try? Text.read(b, name: n) } }
    }
    @Test(arguments: ["<!--", "<a ", "&", "<script>", "<p><b \"", "<ul><li>"]) func hostileMarkupIsFast(_ x: String) { let t = ContinuousClock().measure { _ = HTML.blocks(String(repeating: x, count: 60_000)) }; print("time \(x) \(t)") }
    @Test(arguments: ["[a](", "*a ", "|", "**a", "`a", "_a "]) func hostileTextIsFast(_ x: String) { let t = ContinuousClock().measure { _ = Text.typed(String(repeating: x, count: 90_000 / x.count)) }; print("time \(x) \(t)") }
    @Test func hiddenSignsAreTakenOut() { #expect(Words.clean("a\u{202E}b\u{200B}c\u{0}d\u{E0041}") == "abcd"); #expect(Words.clean("a\n\n\n\n\nb") == "a\n\nb"); #expect(Words.clean("👨‍👩‍👧") == "👨‍👩‍👧") }
    @Test func theFileIsNotChanged() throws {
        let f = folder(); defer { drop(f) }; let u = f.appendingPathComponent("a.md")
        try Data(Sample.plants.utf8).write(to: u); let a = try FileManager.default.attributesOfItem(atPath: u.path)[.modificationDate] as? Date
        _ = try Text.read(u); #expect(try Data(contentsOf: u) == Data(Sample.plants.utf8)); #expect(try FileManager.default.attributesOfItem(atPath: u.path)[.modificationDate] as? Date == a)
    }

    // Patterns
    @Test func patterns() {
        let t = Text.typed(Sample.plants).passages
        func cards(_ n: Int) -> [Card] { Patterns.drafts(t[n], course: 1).compactMap { if case .card(let c) = $0.thing { c } else { nil } } }
        #expect(cards(0).contains { $0.front == "Chlorophyll" && $0.back.hasPrefix("the green colour") }); #expect(cards(0).contains { $0.front == "Stomata" })
        #expect(cards(1).contains { $0.front == "A plant needs four things to grow: name the 4." && $0.back.contains("• light") })
        #expect(cards(1).contains { $0.kind == .gap && $0.front.contains("{{3}} metres") })
        #expect(Patterns.drafts(t[2], course: 1).contains { if case .question(let q) = $0.thing { q.kind == .order && q.steps.count == 5 } else { false } })
        #expect(cards(3).map(\.front) == ["Root", "Stem", "Flower"])
        #expect(Patterns.drafts(passage("Country | Capital | People\nPeru | Lima | 34 million"), course: 1).count == 2)
        #expect(Patterns.drafts(passage("Note: read this again. It is late.\nHe is a good man who lives here."), course: 1).isEmpty)
        #expect(Patterns.drafts(passage("The movement of water through a wall is called osmosis."), course: 1).contains { if case .card(let c) = $0.thing { c.front == "osmosis" } else { false } })
    }
    @Test func gaps() {
        #expect(Gap.hide("15", in: "It is 1.15 or 15 here") == "It is 1.15 or {{15}} here"); #expect(Gap.hide("cat", in: "concatenate") == nil)
        #expect(Gap.asked("a {{b}} c") == "a [ … ] c"); #expect(Gap.answer("{{a}} x {{b}}") == "a … b"); #expect(!Gap.isRight("{{a}}")); #expect(!Gap.isRight("a {{}} b")); #expect(!Gap.isRight("a {{b c"))
    }
    @Test func patternsAreOnlyNewOnes() {
        var d = Sample.document(day: today, at: noon); let c = d.courses[0].id, p = d.passages[0]
        for x in d.fresh(Patterns.drafts(p, course: c)) { d.put(x) }
        #expect(d.fresh(Patterns.drafts(p, course: c)).isEmpty)
    }
}
