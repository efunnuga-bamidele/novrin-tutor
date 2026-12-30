import AppKit
import Foundation
import Testing
@testable import TutorCore

@Suite struct JudgeTests {
    enum Kind { case right, slip, close, wrong }
    func kind(_ g: String, _ r: String..., others: [String] = [], words: Set<String> = []) -> Kind { switch Judge.typed(g, right: r, others: others, isWord: { words.contains($0) }) { case .right: .right; case .slip: .slip; case .close: .close; case .wrong: .wrong } }
    @Test func right() {
        for (a, b) in [("paris", "Paris"), (" Paris. ", "Paris"), ("the heart", "heart"), ("“Yes”", "yes"), ("don’t", "don't"), ("well known", "well-known"), ("5kg", "5 kg"), ("1,000", "1000"), ("1 000 000", "1000000"), ("0,5", "0.5"), ("1.50", "1.5"), ("five", "5"), ("USA", "U.S.A."), ("H2O", "H₂O"), ("Muenchen", "München"), ("strasse", "Straße"), ("x²", "x²"), ("red, green", "red green"), ("字", "字"), ("cat", "Cat"), ("−5", "-5"), ("1.234,5", "1234.5")] { #expect(kind(a, b) == .right, "\(a) = \(b)") }
        #expect(kind("car", "automobile", "car") == .right)
    }
    @Test func slips() { for (a, b) in [("photosythesis", "photosynthesis"), ("cafe", "café"), ("Austrlaia", "Australia"), ("chlorophil", "chlorophyll"), ("Napolean Bonaparte", "Napoleon Bonaparte"), ("photo synthesis", "photosynthesis")] { #expect(kind(a, b) == .slip, "\(a) ~ \(b)") } }
    @Test func close() {
        for (a, b) in [("nitrite", "nitrate"), ("hypotension", "hypertension"), ("lactase", "lactose"), ("sulfide", "sulfite"), ("methanal", "methanol"), ("adduction", "abduction"), ("intracellular", "intercellular"), ("Treaty", "Treaty of Versailles"), ("it is not possible", "it is possible"), ("1.000", "1000"), ("mg", "Mg"), ("CO", "Co"), ("102", "10²"), ("propene", "propane")] { #expect(kind(a, b) == .close, "\(a) ? \(b)") }
        #expect(kind("ileum", "ilium", words: ["ileum"]) == .close); #expect(kind("schon", "schön", words: ["schon"]) == .close)
    }
    @Test func wrong() {
        for (a, b) in [("1915", "1914"), ("London", "Paris"), ("cut", "cat"), ("-5", "5"), ("3.15", "3.14"), ("", "x"), ("left ventricle", "right ventricle"), ("of", "Treaty of Versailles"), ("天", "字"), ("5", "6 kg"), ("a", "b"), ("12", "1.2"), ("aldosterone", "testosterone")] { #expect(kind(a, b) == .wrong, "\(a) ≠ \(b)") }
        #expect(kind("mitose", "mitosis", others: ["mitose"]) == .wrong); #expect(kind("Slovenia", "Slovakia", others: ["Slovenia"]) == .wrong)
    }
    @Test func neverCrashes() { var dice = Dice(2); let c = Array("ab1.,- ²ä'\"字{}\n’½٣"); for _ in 0..<20_000 { func s() -> String { String((0..<Int(dice.next() % 9)).map { _ in c[Int(dice.next() % UInt64(c.count))] }) }; let a = s(), b = s(); _ = kind(a, b); if b.contains(where: { $0.isLetter }) { #expect(kind(b, b) == .right) } } }
}

@Suite struct QuizTests {
    let d = Sample.document(day: today, at: noon)
    @Test func theRightAnswerIsRightForEveryItem() {
        for seed in 0..<60 {
            var q = Quiz.make(d, course: seed % 3 == 0 ? nil : d.courses[seed % 2].id, count: 20, seed: UInt64(seed)), w = q
            #expect(!q.items.isEmpty)
            for (n, i) in q.items.enumerated() {
                switch i.kind {
                case .choice: q.reply(n, .choice(i.choice)); w.reply(n, .choice((i.choice + 1) % i.choices.count)); #expect(Set(i.choices.map(Words.fold)).count == i.choices.count)
                case .typed, .gap: q.reply(n, .text(i.right[0])); w.reply(n, .text("zzzzz"))
                case .match: q.reply(n, .match(i.matching)); w.reply(n, .match(Array(i.matching.dropFirst()) + [i.matching[0]]))
                case .order: q.reply(n, .order(i.order)); w.reply(n, .order(i.order.reversed()))
                }
            }
            q.judgeAll(); w.judgeAll()
            #expect(q.rightCount == q.items.count); #expect(w.rightCount == 0)
        }
    }
    @Test func aWrongChoiceIsNeverAlsoRight() {
        var d = Document(); let c = d.addCourse("a")
        for (f, b) in [("big", "groß"), ("big", "dick"), ("small", "klein"), ("large", "groß"), ("capital of France", "Paris"), ("seat of its government", "Paris, France"), ("red", "rot"), ("blue", "blau")] { d.put(Card(course: c, front: f, back: b)) }
        for seed in 0..<200 {
            for i in Quiz.make(d, course: c, count: 9, seed: UInt64(seed)).items {
                if i.kind == .choice {
                    if i.prompt == "big" { #expect(i.choices.filter { ["groß", "dick"].contains($0) }.count == 1) }
                    if i.prompt == "capital of France" { #expect(!i.choices.contains("Paris, France")) }
                }
                if i.kind == .typed, i.prompt == "big" { #expect(Judge.typed("dick", right: i.right, others: i.others) == .right) }
                if i.kind == .match { #expect(!(i.partners.contains("groß") && i.partners.contains("dick"))); #expect(!(i.left.contains("big") && i.left.contains("large"))) }
            }
        }
    }
    @Test func draftsAreNeverAsked() { var e = d; e.cards.removeAll { _ in true }; e.questions.removeAll { _ in true }; #expect(!e.drafts.isEmpty); #expect(Quiz.make(e, course: nil, count: 20, seed: 1).items.isEmpty) }
    @Test func openAnswersAreNotWrong() {
        var q = Quiz([Quiz.Item(id: 0, kind: .typed, prompt: "?", right: ["nitrate"]), Quiz.Item(id: 1, kind: .typed, prompt: "?", right: ["x"])])
        q.reply(0, .text("nitrite")); q.judgeAll()
        #expect(q.openCount == 1); #expect(q.missedCount == 1); #expect(q.rightCount == 0)
        q.reply(0, .text("later")); #expect(q.replies[0] == .text("nitrite"))
        q.decide(0, true); #expect(q.rightCount == 1); #expect(q.openCount == 0)
        var r = q.result(course: nil, at: noon, day: today, isTest: true, seconds: 9); r.id = 1; #expect((try? Check.result(r)) != nil)
    }
    @Test func timeCannotBeStretched() { let a = ContinuousClock.now, w = Stopwatch(limit: 60, now: a); #expect(w.left(a.advanced(by: .seconds(45))) == 15); #expect(w.left(a.advanced(by: .seconds(4_000))) == 0) }
    @Test func large() { let d = Sample.large(20_000, day: today, at: noon), c = ContinuousClock(); var q = Quiz([]); let t = c.measure { q = Quiz.make(d, course: nil, count: 30, seed: 4) }; for n in q.items.indices { q.reply(n, .text("The meanin 77 of the word, with some more words to read")) }; let j = c.measure { q.judgeAll() }; print("measured: quiz \(t), judging 30 \(j)"); #expect(q.items.count == 30) }
}

@Suite struct ExchangeTests {
    func course(_ d: inout Document) -> ID { d.addCourse("In") }
    @Test func ownTableComesBack() throws {
        var d = Sample.document(day: today, at: noon); let c = course(&d)
        d.put(Card(course: d.courses[0].id, front: "=1+1 \"x\", y\nz", back: "-5\n+3", tags: ["a b"]))
        let all = Array(d.cards), i = try Incoming(Exchange.table(all, d)), o = i.outcome(course: c, in: d)
        #expect(o.cards.count == all.count); #expect(o.bad == 0)
        #expect(zip(all, o.cards).allSatisfy { $0.front == $1.front && $0.back == $1.back && $0.kind == $1.kind && $0.both == $1.both })
        #expect(!String(decoding: Exchange.table(all, d), as: UTF8.self).contains("\"=1"))
    }
    @Test func ankiTextComesBack() throws {
        var d = Sample.document(day: today, at: noon); let c = course(&d)
        d.put(Card(course: d.courses[0].id, front: "a < b & c\nd \"q\"", back: "#x\ty", both: true))
        d.put(Card(course: d.courses[0].id, kind: .gap, front: "One {{two}} three", back: "more"))
        let all = Array(d.cards), o = try Incoming(Exchange.anki(all, d)).outcome(course: c, in: d)
        #expect(o.cards.count == all.count)
        #expect(zip(all, o.cards).allSatisfy { $0.front == $1.front && $0.back.replacingOccurrences(of: "\t", with: " ") == $1.back && $0.kind == $1.kind && $0.both == $1.both })
    }
    @Test func fromAnki() throws {
        let s = "#separator:tab\n#html:true\n#notetype column:1\n#deck column:2\n#tags column:5\nBasic\tMy deck\tWhat<br>is&nbsp;it?<img src=\"a.png\">\t<b>That</b> [sound:x.mp3]\tone two\nCloze\tMy deck\t{{c1::Rome::city}} lies on the {{c2::Tiber}}\t\t\n"
        var d = Document(); let c = course(&d), i = try Incoming(Data(s.utf8)), o = i.outcome(course: c, in: d)
        #expect(i.isAnki); #expect(o.media == 2); #expect(o.cards.count == 3)
        #expect(o.cards[0].front == "What\nis it?"); #expect(o.cards[0].back == "That"); #expect(o.cards[0].tags == ["one", "two"])
        #expect(o.cards[1].front == "{{Rome}} (city) lies on the Tiber"); #expect(o.cards[2].front == "Rome lies on the {{Tiber}}")
        for x in o.cards { d.put(x) }; try Check.document(d)
        #expect(i.outcome(course: c, in: d).same == 3)
    }
    @Test func simpleLists() throws {
        var d = Document(); let c = course(&d)
        var i = try Incoming(Data("Frage;Antwort\n1;eins\n2;zwei\n;leer\n".utf8))
        #expect(i.hasHead); #expect(i.outcome(course: c, in: d).cards.count == 2); #expect(i.outcome(course: c, in: d).bad == 1)
        i.hasHead = false; #expect(i.rows.count == 4); i.hasHead = true; #expect(i.rows.count == 3)
        #expect(try Incoming(Data("cat\tKatze\ndog\tHund\n".utf8)).outcome(course: c, in: d).cards.map(\.back) == ["Katze", "Hund"])
        #expect(throws: (any Error).self) { try Incoming(Data()) }; #expect(throws: (any Error).self) { try Incoming(Data([0, 1, 2])) }; #expect(throws: (any Error).self) { try Incoming(Data("#separator:tab\n".utf8)) }
    }
    @Test func pictureLosesItsPlace() throws {
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 3_000, pixelsHigh: 1_500, bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let out = NSMutableData(), to = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(to, r.cgImage!, [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 12.5, kCGImagePropertyGPSLatitudeRef: "N"]] as CFDictionary); CGImageDestinationFinalize(to)
        let s = try Picture.small(out as Data), src = CGImageSourceCreateWithData(s as CFData, nil)!, p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as! [CFString: Any]
        #expect(p[kCGImagePropertyPixelWidth] as? Int == 1_600); #expect(p[kCGImagePropertyGPSDictionary] == nil); #expect(s.count <= Limits.picture)
        #expect(throws: (any Error).self) { try Picture.small(Data("<svg/>".utf8)) }
    }
}
