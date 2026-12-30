import Foundation
import Testing
@testable import TutorCore

/// `waitUntilExit` can miss the end of a program on a thread without a run loop, and then waits for ever.
func ended(_ p: Process) { while p.isRunning { usleep(5_000) } }

@Suite struct KeeperTests {
    func opened(_ f: URL) -> Document? { if case .document(let d) = Keeper(folder: f).load() { d } else { nil } }

    @Test func everythingComesBack() throws {
        let f = folder(); defer { drop(f) }
        let k = Keeper(folder: f); guard case .fresh = k.load() else { Issue.record(); return }
        var d = Sample.document(day: today, at: noon)
        try Check.document(d)
        try k.save(d, revision: 1)
        #expect(opened(f) == d)
        let id = d.cards[0].id
        try d.answer(Side(id, 0), .good, day: today, at: noon, seconds: 3); d.removeCards([d.cards[3].id]); d.settings.newPerDay = 3
        try k.save(d, revision: 2)
        #expect(opened(f) == d)
    }
    @Test func undoneAnswersAreGoneFromTheFileToo() throws {
        let f = folder(); defer { drop(f) }
        let k = Keeper(folder: f); _ = k.load()
        var e = Editor(Sample.document(day: today, at: noon))
        try k.save(e.document, revision: 0)
        let count = e.document.log.count
        for _ in 0..<3 { try e.change("Answer") { try $0.answer(Side($0.cards[0].id, 0), .good, day: today, at: noon, seconds: 3) } }
        try k.save(e.document, revision: e.revision)
        for _ in 0..<3 { #expect(e.undo() == "Answer") }
        try e.change("Answer") { try $0.answer(Side($0.cards[1].id, 0), .again, day: today, at: noon, seconds: 3) }
        try k.save(e.document, revision: e.revision)
        #expect(opened(f) == e.document); #expect(e.document.log.count == count + 1)
    }
    @Test func aSlowSaveNeverLandsAfterANewerOne() throws {
        let f = folder(); defer { drop(f) }
        let k = Keeper(folder: f); _ = k.load()
        var d = Document(); _ = d.addCourse("one"); let old = d; _ = d.addCourse("two")
        try k.save(d, revision: 2); try k.save(old, revision: 1)
        #expect(opened(f)?.courses.count == 2)
    }
    @Test func damageIsFoundAndNothingIsWritten() throws {
        let f = folder(); defer { drop(f) }
        let k = Keeper(folder: f); _ = k.load(); let d = Sample.document(day: today, at: noon); try k.save(d, revision: 1)
        let whole = try Data(contentsOf: k.file)
        var dice = Dice(11), quiet = 0
        for _ in 0..<120 {
            var bad = whole
            let n = Int(dice.next() % UInt64(bad.count)); bad[n] ^= UInt8(1 << (dice.next() % 8))
            try bad.write(to: k.file)
            let x = Keeper(folder: f)
            switch x.load() {
            case .document(let g): quiet += 1; #expect(g == d)
            case .trouble: #expect(throws: (any Error).self) { try x.save(d, revision: 9) }; #expect(try Data(contentsOf: k.file) == bad)
            default: Issue.record("lost")
            }
        }
        #expect(quiet < 100)
        for part in [0, 10, 100, whole.count / 2, whole.count - 1] {
            try whole.prefix(part).write(to: k.file)
            if case .document(let g) = Keeper(folder: f).load() { #expect(g == d) }
        }
    }
    @Test func aDamagedFileIsKeptAndAnEarlierCopyComesBack() throws {
        let f = folder(); defer { drop(f) }
        let k = Keeper(folder: f); _ = k.load(); var d = Sample.document(day: today, at: noon); try k.save(d, revision: 1)
        let first = d
        _ = Keeper(folder: f)
        let k2 = Keeper(folder: f); _ = k2.load(); d.settings.newPerDay = 1; try k2.save(d, revision: 1)
        #expect(k2.copies().count == 1)
        try Data("rubbish".utf8).write(to: k.file)
        let k3 = Keeper(folder: f)
        guard case .trouble(_, false) = k3.load() else { Issue.record(); return }
        #expect(try k3.bringBack(k3.copies()[0].url) == first)
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.path).contains { $0.hasPrefix("tutor damaged") })
        try k3.save(d, revision: 1); #expect(opened(f) == d)
    }
    @Test func aMissingFileIsSaid() throws {
        let f = folder(); defer { drop(f) }
        let k = Keeper(folder: f); _ = k.load(); try k.save(Sample.document(day: today, at: noon), revision: 1)
        try FileManager.default.removeItem(at: k.file)
        #expect(throws: (any Error).self) { try k.save(Document(), revision: 2) }
        guard case .missing = Keeper(folder: f).load() else { Issue.record(); return }
    }
    @Test func aNewerFileIsLeftAlone() throws {
        let f = folder(); defer { drop(f) }
        let k = Keeper(folder: f); _ = k.load(); try k.save(Sample.document(day: today, at: noon), revision: 1)
        do { let b = try Database(k.file); try b.run("update info set value = '2' where name = 'version'"); b.close() }
        let x = Keeper(folder: f)
        guard case .trouble(_, true) = x.load() else { Issue.record(); return }
        #expect(throws: (any Error).self) { try x.setAside() }
    }
    @Test func anotherProgramInBetween() throws {
        let f = folder(); defer { drop(f) }
        let a = Keeper(folder: f); _ = a.load(); var d = Document(); _ = d.addCourse("a"); try a.save(d, revision: 1)
        let b = Keeper(folder: f); _ = b.load(); var e = d; _ = e.addCourse("b"); try b.save(e, revision: 1)
        _ = d.addCourse("c")
        #expect(throws: (any Error).self) { try a.save(d, revision: 2) }
        #expect(opened(f) == e)
    }
    @Test func onlyOneAppAtATime() throws {
        let f = folder(); defer { drop(f) }
        let a = Keeper(folder: f), b = Keeper(folder: f)
        #expect(try a.claim()); #expect(try !b.claim())
    }
    @Test func copiesAreFewAndTheNewestIsFirst() throws {
        let f = folder(); defer { drop(f) }
        let time = Box(Date(timeIntervalSince1970: Double(noon)))
        let k = Keeper(folder: f, now: { time.value }, zone: { zone }); _ = k.load()
        var d = Document(); _ = d.addCourse("x")
        for n in 1...200 { d.settings.newPerDay = n; try k.save(d, revision: n); time.value += 3 * 3600 }
        let c = k.copies()
        #expect((10...16).contains(c.count)); #expect(try Keeper.look(c[0].url).settings.newPerDay == 199)
    }
    @Test func pictures() throws {
        let f = folder(); defer { drop(f) }
        let k = Keeper(folder: f); _ = k.load(); var d = Document(); let c = d.addCourse("a"); try k.save(d, revision: 1)
        let id = d.number(); try k.addPicture(Data([1, 2, 3]), id: id)
        var card = Card(course: c, front: "", back: "x"); card.frontPicture = id; d.put(card); try k.save(d, revision: 2)
        let lost = d.number(); try k.addPicture(Data([4]), id: lost)
        let k2 = Keeper(folder: f); guard case .document(let e) = k2.load() else { Issue.record(); return }
        #expect(e.next > lost); #expect(k2.picture(id) == Data([1, 2, 3]))
        try k2.sweepPictures(e); #expect(k2.picture(lost) == nil); #expect(k2.picture(id) != nil)
        // Without its picture the file is damaged
        do { let b = try Database(k.file); try b.run("delete from picture"); b.close() }
        guard case .trouble = Keeper(folder: f).load() else { Issue.record(); return }
    }
    /// Another process writes answer after answer and is killed at any moment.
    @Test func killedWhileSaving() async throws {
        let f = folder(); defer { drop(f) }
        guard let tool = Self.tool else { Issue.record("the writing program was not built"); return }
        var before = 0
        for n in 0..<12 {
            let p = Process(), pipe = Pipe()
            p.executableURL = tool; p.arguments = [f.path]; p.standardOutput = pipe
            try p.run()
            // It says a line for every answer that is on the disk
            var said = 0
            for try await line in pipe.fileHandleForReading.bytes.lines { said = Int(line) ?? said; if said >= before + 3 + n * 2 { break } }
            kill(p.processIdentifier, SIGKILL); ended(p)
            guard let d = opened(f) else { Issue.record("cannot be opened after round \(n)"); return }
            #expect(d.log.count >= said)
            before = d.log.count
        }
    }
    static var tool: URL? {
        var u = Bundle(for: Mark.self).bundleURL
        for _ in 0..<6 { u.deleteLastPathComponent(); let t = u.appendingPathComponent("TutorKill"); if FileManager.default.isExecutableFile(atPath: t.path) { return t } }
        return nil
    }
    final class Mark {}
    @Test func twentyThousandCards() throws {
        let f = folder(); defer { drop(f) }
        var d = Sample.large(20_000, day: today, at: noon)
        let k = Keeper(folder: f), c = ContinuousClock(); _ = k.load()
        let a = try c.measure { try k.save(d, revision: 1) }
        try d.answer(Side(d.cards[0].id, 0), .good, day: today, at: noon, seconds: 1)
        let b = try c.measure { try k.save(d, revision: 2) }
        try d.answer(Side(d.cards[1].id, 0), .good, day: today, at: noon, seconds: 1)
        let b2 = try c.measure { try k.save(d, revision: 3) }
        var g: Document?
        let l = c.measure { g = opened(f) }
        print("measured: first save \(a), one answer with copy \(b), one answer \(b2), load \(l)")
        #expect(g == d)
    }
}

@Suite struct EditorTests {
    @Test func undoAndRedo() throws {
        var e = Editor()
        let c = try e.change("Add") { $0.addCourse("A") }
        try e.change("Card") { $0.put(Card(course: c, front: "a", back: "b")) }
        #expect(e.undo() == "Card"); #expect(e.document.cards.isEmpty)
        let next = e.document.next
        #expect(e.redo() == "Card"); #expect(e.document.cards.count == 1); #expect(e.document.next >= next)
    }
    @Test func whatIsWrongIsRefused() throws {
        var e = Editor(); let c = try e.change("Add") { $0.addCourse("A") }, old = e.document
        #expect(throws: Refusal.self) { try e.change("x") { $0.put(Card(course: 99, front: "a", back: "b")) } }
        #expect(throws: Refusal.self) { try e.change("x") { $0.put(Card(course: c, front: " ", back: "b")) } }
        #expect(throws: Refusal.self) { try e.change("x") { $0.put(Card(course: c, kind: .gap, front: "no gap here", back: "")) } }
        #expect(throws: Refusal.self) { try e.change("x") { $0.put(Question(course: c, kind: .choice, prompt: "a?", right: ["x"], wrong: ["X "])) } }
        #expect(throws: Refusal.self) { try e.change("x") { _ = $0.addCourse("  ") } }
        #expect(e.document == old)
    }
    @Test func aCardKeepsItsPassage() throws {
        var e = Editor(Sample.document(day: today, at: noon))
        let m = e.document.materials[0], used = Set(e.document.cards.compactMap(\.passage))
        try e.change("Remove") { $0.removeMaterial(m.id) }
        #expect(e.document.drafts.isEmpty); #expect(used.allSatisfy { e.document.passages[id: $0] != nil }); #expect(e.document.place(used.first)?.hasPrefix(m.name) == true)
        try e.change("Cards") { d in d.removeCards(Set(d.cards.map(\.id))); d.lessons.forEach { d.removeLesson($0.id) }; d.questions.forEach { d.removeQuestion($0.id) } }
        #expect(e.document.passages.isEmpty); #expect(e.document.materials.isEmpty)
        _ = e.undo(); _ = e.undo(); #expect(e.document.materials[0].isRemoved == false)
    }
    @Test func removingACourseLeavesNothingLoose() throws { var e = Editor(Sample.document(day: today, at: noon)); try e.change("x") { $0.removeCourse($0.courses[0].id) }; try Check.document(e.document); #expect(e.document.courses.count == 1) }
    @Test func aTakenDraftStillSaysWhoWroteIt() throws {
        var d = Sample.document(day: today, at: noon)
        let x = d.drafts.first { if case .card = $0.thing { $0.origin == .model } else { false } }!
        guard case .card(var c) = x.thing else { return }
        var e = d; try e.take(x.id); #expect(e.cards.last?.origin == .model); #expect(e.cards.last?.isChanged == false)
        c.back = "Something else"; c.origin = .own; c.passage = nil
        try d.take(x.id, as: .card(c)); #expect(d.cards.last?.origin == .model); #expect(d.cards.last?.isChanged == true); #expect(d.cards.last?.passage == x.passage)
        #expect(throws: Refusal.self) { try d.take(x.id) }
    }
}
