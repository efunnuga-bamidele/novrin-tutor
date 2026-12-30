import AppKit
import Testing
@testable import TutorCore
@testable import NovrinTutor

/// A model that says what it is told, or nothing for a long time.
private struct Slow: Writer {
    var state = ModelState.ready
    var text = "", wait = 0.0
    func write(_ request: Request) -> AsyncThrowingStream<String, any Error> {
        let (text, wait) = (text, wait)
        return AsyncThrowingStream { out in
            let t = Task { try? await Task.sleep(for: .seconds(wait)); if !Task.isCancelled { out.yield(text) }; out.finish() }
            out.onTermination = { _ in t.cancel() }
        }
    }
}
@MainActor private final class Clock { var now = Date(timeIntervalSince1970: 1_798_628_400) }

/// The app's side of the promises: nothing is lost on the way, and a model's text is never more than a draft.
@MainActor @Suite(.serialized) struct ModelTests {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("novrin-tutor-model-\(UUID().uuidString)")
    private let clock = Clock()
    private func model(_ d: TutorCore.Document? = Sample.document(day: Day(2026, 12, 30)!, at: 1_798_628_400), writer: any Writer = DemoWriter(pause: 1)) throws -> TutorModel {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let k = Keeper(folder: folder)
        #expect(try k.claim())
        if let d { _ = k.load(); try k.save(d, revision: 1) }
        let c = clock
        return TutorModel(keeper: k, world: World(now: { MainActor.assumeIsolated { c.now } }, zone: { .gmt }), writer: writer)
    }
    private func disk(_ m: TutorModel) -> TutorCore.Document? { try? Keeper.look(m.keeper.file) }
    private func lock(_ on: Bool) { try? FileManager.default.setAttributes([.posixPermissions: on ? 0o500 : 0o700], ofItemAtPath: folder.path) }
    private func clean() { lock(false); try? FileManager.default.removeItem(at: folder) }
    private func wait(_ check: () -> Bool) async -> Bool { for _ in 0..<1_500 { if check() { return true }; try? await Task.sleep(for: .milliseconds(10)) }; return check() }

    @Test func everyAnswerIsSavedAndUndone() async throws {
        defer { clean() }
        let m = try model(), start = m.document
        m.learn(nil)
        var n = 0
        while m.side != nil, n < 6 { m.show(); m.answer(n % 2 == 0 ? .good : .again); n += 1 }
        #expect(m.document.log.count == start.log.count + n)
        #expect(await wait { m.isSaved })
        #expect(disk(m) == m.document)
        for _ in 0..<n { m.undo() }
        #expect(m.document.cards == start.cards && m.document.log == start.log)
        #expect(m.saveNow() && disk(m)?.log == start.log)
    }
    @Test func noAnswerWithoutLooking() throws {
        defer { clean() }
        let m = try model(), n = m.document.log.count
        m.learn(nil)
        m.answer(.easy)
        for k in ["1", "2", "3", "4"] { #expect(!m.key(k, isRepeat: false)) }
        #expect(m.document.log.count == n)
        // A key that is held down answers nothing
        #expect(m.key(" ", isRepeat: false) && m.isShown)
        for _ in 0..<5 { #expect(m.key(" ", isRepeat: true)) }
        #expect(m.document.log.count == n && m.isShown)
    }
    /// The app stays open over the night: an answer after 4 counts for the new day.
    @Test func overNight() throws {
        defer { clean() }
        let m = try model(), day = m.today
        m.learn(nil); m.show()
        clock.now += 86_400
        m.answer(.good)
        #expect(m.document.log.last?.day == day.adding(days: 1) && m.today == day.adding(days: 1))
    }
    @Test func savingThatFailsIsSaidAndTriedAgain() async throws {
        defer { clean() }
        let m = try model(), k = m.keeper
        // Another program holds the file
        k.finishWriting()
        lock(true)
        try FileManager.default.setAttributes([.posixPermissions: 0o400], ofItemAtPath: k.file.path)
        m.attempt("x") { _ = $0.addCourse("While locked") }
        _ = await wait { m.saveProblem != nil || m.isSaved }
        lock(false)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: k.file.path)
        if m.saveProblem != nil { #expect(!m.isSaved) }
        #expect(m.saveNow() && m.saveProblem == nil)
        #expect(disk(m)?.courses.last?.name == "While locked")
    }
    @Test func aModelWritesOnlyDrafts() async throws {
        defer { clean() }
        let m = try model()
        #expect(await wait { m.canWrite })
        let c = m.document.courses.first!, p = m.document.passages(of: m.document.materials.first!.id)[1], cards = m.document.cards, questions = m.document.questions, lessons = m.document.lessons
        m.attempt("x") { $0.removeDrafts(Set($0.drafts.map(\.id))) }
        m.courseID = c.id
        m.suggest(Suggest.What.allCases, [p])
        #expect(await wait { m.job == nil })
        #expect(m.document.drafts.count >= 4 && m.document.drafts.allSatisfy { $0.origin == .model && $0.passage == p.id })
        #expect(m.document.cards == cards && m.document.questions == questions && m.document.lessons == lessons)
        // Taken unchanged or changed, it stays known who wrote it
        let d = m.document.drafts.first { if case .card = $0.thing { true } else { false } }!
        guard case .card(var x) = d.thing else { return }
        x.origin = .own; x.back = "something else"
        m.attempt("x") { try $0.take(d.id, as: .card(x)) }
        #expect(m.document.cards.last?.origin == .model && m.document.cards.last?.isChanged == true)
    }
    @Test func stoppingAModelThatHangs() async throws {
        defer { clean() }
        let m = try model(writer: Slow(text: "{}", wait: 60))
        #expect(await wait { m.canWrite })
        let d = m.document
        m.suggest([.cards], m.document.passages(of: m.document.materials.first!.id))
        try await Task.sleep(for: .milliseconds(100))
        #expect(m.job != nil)
        m.stopWriting()
        #expect(await wait { m.job == nil })
        #expect(m.document == d)
    }
    /// What was asked for one card never appears at another.
    @Test func lateExplanation() async throws {
        defer { clean() }
        let m = try model(writer: Slow(text: "Late words", wait: 0.3))
        m.learn(nil); m.show()
        m.explain(.simpler, passage: nil, asked: "a", right: "b")
        #expect(m.explanation != nil)
        m.answer(.good)
        #expect(m.explanation == nil)
        try await Task.sleep(for: .milliseconds(600))
        #expect(m.explanation == nil)
        m.show(); m.explain(.steps, passage: nil, asked: "a", right: "b")
        #expect(await wait { m.explanation?.isDone == true })
        #expect(m.explanation?.text == "Late words" && m.explanation?.kind == .steps)
    }
    /// While drafts are being written, everything is replaced by a copy.
    @Test func restoringWhileWriting() async throws {
        defer { clean() }
        let m = try model(writer: Slow(text: #"{"cards":[{"front":"A new one","back":"Yes"}]}"#, wait: 0.4))
        #expect(await wait { m.canWrite })
        let copy = folder.appendingPathComponent("copy.novrintutor"), was = m.document
        #expect(m.saveNow())
        try m.keeper.saveCopy(to: copy)
        m.attempt("x") { $0.removeCourse($0.courses.last!.id) }
        m.suggest([.cards], [m.document.passages.first!])
        try m.restore(copy)
        #expect(m.document == was)
        try await Task.sleep(for: .milliseconds(800))
        #expect(m.document == was && m.job == nil && !m.copies.isEmpty)
    }
    @Test func aWrongClockIsAskedAbout() throws {
        defer { clean() }
        var d = Sample.document(day: Day(2026, 12, 30)!, at: 1_798_628_400)
        let s = Side(d.cards.last!.id, 0)
        try d.answer(s, .easy, day: Day(2027, 3, 1)!, at: 1_803_900_000, seconds: 1)
        let m = try model(d)
        guard case .ask(let a) = m.sheet else { Issue.record("no question"); return }
        // Nothing before the yes
        #expect(m.document == d)
        try a.go()
        #expect(m.document.cards[id: s.card]!.memory[0].last! <= m.today)
        #expect(m.document.log.count == d.log.count)
        m.undo()
        #expect(m.document.cards == d.cards)
    }
    @Test func aTestKeepsOneResult() throws {
        defer { clean() }
        let m = try model(), c = m.document.courses.first!.id
        let q = Quiz([.init(id: 0, kind: .typed, prompt: "Water?", right: ["l'eau"]), .init(id: 1, kind: .typed, prompt: "Sky?", right: ["chlorophyll"])])
        let r = QuizRun(q, course: c, minutes: 1, model: m), n = m.document.results.count
        r.text = "nonsense"; r.step(1)
        r.text = "chlorophyll"
        // What stands in the field when the time is over counts
        r.finish(); r.finish()
        #expect(r.quiz.rightCount == 1 && m.document.results.count == n + 1)
        r.decide(0, true)
        #expect(m.document.results.count == n + 1 && m.document.results.last?.right == 2)
        r.text = "x"; r.step(-1); r.choose(0)
        #expect(r.quiz.rightCount == 2)
    }
    @Test func damagedFileIsNotTouched() throws {
        defer { clean() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let f = Keeper(folder: folder).file, junk = Data("rubbish".utf8)
        try junk.write(to: f)
        let m = try model(nil)
        #expect(m.fault != nil && !m.isOpen)
        #expect(!m.attempt("x") { _ = $0.addCourse("no") })
        #expect(m.saveNow() && (try? Data(contentsOf: f)) == junk)
    }
    /// The button names one step; after another it is gone, and the answer stays.
    @Test func undoButtonOfAnOlderStep() throws {
        defer { clean() }
        let m = try model()
        m.learn(nil)
        m.putAway()
        #expect(m.toast?.button == "Undo")
        m.show(); m.answer(.good)
        #expect(m.toast?.button != "Undo")
    }
    /// While the model writes, ⌘Z takes back the last answer and not a draft.
    @Test func undoWhileTheModelWrites() async throws {
        defer { clean() }
        let m = try model(writer: DemoWriter(pause: 1))
        #expect(await wait { m.canWrite })
        m.attempt("x") { $0.removeDrafts(Set($0.drafts.map(\.id))) }
        m.courseID = m.document.courses.first!.id
        m.suggest([.cards, .questions], m.document.passages(of: m.document.materials.first!.id))
        #expect(await wait { (m.job?.done ?? 9) >= 1 })
        let log = m.document.log
        m.learn(nil); m.show(); m.answer(.good)
        m.undo()
        #expect(m.document.log == log)
        // Stopping keeps what was written
        if m.job != nil { m.stopWriting() }
        #expect(m.job == nil && !m.document.drafts.isEmpty)
    }
    /// The drafts that were ready are on their way to the disk when the copy comes back. They must not land on it.
    @Test func aCopyStaysOnTheDisk() async throws {
        defer { clean() }
        let m = try model(writer: DemoWriter(pause: 1))
        #expect(await wait { m.canWrite })
        let copy = folder.appendingPathComponent("copy.novrintutor"), was = m.document
        #expect(m.saveNow())
        try m.keeper.saveCopy(to: copy)
        m.attempt("x") { $0.removeCourse($0.courses.last!.id); $0.removeDrafts(Set($0.drafts.map(\.id))) }
        #expect(await wait { m.isSaved })
        m.courseID = m.document.courses.first!.id
        m.suggest([.cards, .questions], m.document.passages(of: m.document.materials.first!.id))
        #expect(await wait { (m.job?.done ?? 9) >= 1 } && m.job != nil)
        try m.restore(copy)
        try await Task.sleep(for: .milliseconds(800))
        #expect(m.document == was && m.isSaved)
        #expect(try Keeper.look(m.keeper.file) == was)
        // And the next change is saved
        m.attempt("y") { _ = $0.addCourse("After") }
        #expect(await wait { m.isSaved })
        #expect(try Keeper.look(m.keeper.file) == m.document)
    }
}
