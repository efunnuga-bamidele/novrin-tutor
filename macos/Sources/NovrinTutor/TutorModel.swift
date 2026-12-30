import AppKit
import Observation
import TutorCore

enum Section: String, CaseIterable, Sendable {
    case today, courses, quiz, progress, settings
    var title: String { rawValue.capitalized }
}
/// The clock and the place. Tests bring their own.
struct World {
    var now: () -> Date = { Date() }
    var zone: () -> TimeZone = { TimeZone.autoupdatingCurrent }
}

@MainActor @Observable final class TutorModel {
    /// Why there is nothing to work with. The file stays as it is.
    struct Fault: Equatable { var title, text: String, mayReplace: Bool, isGone = false }
    struct Toast: Identifiable { let id = UUID(); var text: String, button: String?; var isUndo = false; var run: (@MainActor () -> Void)? }
    /// A question with one button that does it.
    struct Ask: Identifiable { let id = UUID(); var title: String, text: String, button: String; var isGrave = true; var go: @MainActor () throws -> Void }
    enum Tab: String, CaseIterable { case material, drafts, cards, lessons, questions }
    /// A form. What is typed goes into the document with its button, as one step.
    indirect enum Sheet: Identifiable {
        case course(Course), typed, card(Card, draft: ID?), lesson(Lesson, draft: ID?), question(Question, draft: ID?), list(ListJob), ask(Ask), read(ID), source(ID)
        var id: String {
            switch self {
            case .course(let c): "course \(c.id)"; case .typed: "typed"; case .card(let c, let d): "card \(c.id) \(d ?? 0)"; case .lesson(let c, let d): "lesson \(c.id) \(d ?? 0)"; case .question(let c, let d): "question \(c.id) \(d ?? 0)"
            case .list(let j): "list \(j.id)"; case .ask(let a): "ask \(a.id)"; case .read(let l): "read \(l)"; case .source(let p): "source \(p)"
            }
        }
        /// What is typed here would be lost.
        var isForm: Bool { switch self { case .ask, .read, .source, .list: false; default: true } }
    }
    /// The model is writing drafts.
    struct Job: Equatable { var done = 0; var count: Int }
    /// Another explanation. It is not kept.
    struct Explanation: Equatable {
        let id = UUID(), kind: Explain
        var text = ""
        var isDone = false
        var problem: String?
        init(kind: Explain) { self.kind = kind }
    }

    let keeper: Keeper
    @ObservationIgnored let world: World
    @ObservationIgnored let writer: any Writer
    private(set) var editor = Editor()
    private(set) var fault: Fault?
    private(set) var copies: [Keeper.Copy] = []
    private(set) var writerState = ModelState.notReady

    var section = Section.today { didSet { if section != oldValue { stopExplaining() } } }
    var courseID: ID = 0
    var tab = Tab.material
    var materialID: ID = 0
    var sheet: Sheet? { didSet { if oldValue == nil { unreadBehind = unread }; unread = sheet == nil ? unreadBehind : [:]; isTouched = false } }
    @ObservationIgnored private var unreadBehind: [UUID: String] = [:]
    /// Something was typed in the open form.
    @ObservationIgnored var isTouched = false
    var isLight = false
    var messages: [String] = []
    private(set) var saveProblem: String?
    private(set) var toast: Toast?
    var unread: [UUID: String] = [:]
    private(set) var isBusy = false
    private(set) var job: Job?
    private(set) var explanation: Explanation?

    // Learning
    private(set) var today: Day
    private(set) var plan = Plan(Document(), day: Day(1970, 1, 1)!, now: 0)
    /// Of the plan: nil is all courses.
    var learnCourse: ID? { didSet { if learnCourse != oldValue { ahead = false; replan() } } }
    private(set) var more = Plan.More()
    private(set) var isLearning = false
    private(set) var side: Side?
    private(set) var isShown = false
    /// The waiting ones are shown before their time.
    private var ahead = false
    @ObservationIgnored private var asked = ContinuousClock.now

    // Quiz
    var run: QuizRun?

    @ObservationIgnored private var savedRevision = 0
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var fading: Task<Void, Never>?
    @ObservationIgnored private var writing: Task<Void, Never>?
    @ObservationIgnored private var written: [Draft] = []
    @ObservationIgnored private var explaining: Task<Void, Never>?
    @ObservationIgnored private var coming: Task<Void, Never>?

    init(keeper: Keeper, world: World = World(), writer: any Writer = Writers.system()) {
        (self.keeper, self.world, self.writer) = (keeper, world, writer)
        today = Day(learning: world.now(), in: world.zone())
        load()
        lookForWriter()
    }
    var document: Document { editor.document }
    var moment: Int { Int(world.now().timeIntervalSince1970) }
    var course: Course? { document.courses[id: courseID] ?? document.courses.first }
    var isOpen: Bool { fault == nil }
    var isSaved: Bool { fault != nil || savedRevision == editor.revision }

    // MARK: The file

    func load() { take(keeper.load()) }
    private func take(_ l: Keeper.Loaded) {
        fault = nil
        let r = editor.revision + 1
        switch l {
        case .fresh: editor = Editor(revision: r)
        case .document(let d): editor = Editor(d, revision: r)
        case .missing: fault = Fault(title: "The file with your data is gone", text: "Novrin Tutor has kept your data here before, but “\(keeper.file.lastPathComponent)” is not there any more. Perhaps it was moved or removed. Put it back and try again, or go on with an earlier version.", mayReplace: true, isGone: true)
        case .trouble(let t, let isNewer): fault = Fault(title: "Your data could not be opened", text: t + " The file was not touched.", mayReplace: !isNewer)
        }
        savedRevision = editor.revision
        copies = keeper.copies()
        (isLearning, side, isShown, run, more, ahead) = (false, nil, false, nil, Plan.More(), false)
        replan()
        if case .document(let d) = l {
            Task { [keeper] in try? await apart { try keeper.sweepPictures(d) } }
            lookAtClock()
        }
    }
    /// After a damaged file: with an earlier version, or with nothing.
    func goOn(with copy: Keeper.Copy?) {
        do {
            if let copy { take(.document(try keeper.bringBack(copy.url))); say("The earlier version is open") } else if let kept = try keeper.setAside() { startEmpty(); messages.append("The damaged file is kept as “\(kept.lastPathComponent)”.") } else { startEmpty() }
        } catch { messages.append("That did not work: \(error.localizedDescription)") }
    }
    private func startEmpty() { take(.fresh) }
    /// Everything is replaced. What is here now stays as an earlier version.
    func restore(_ u: URL) throws {
        stopWriting()
        guard saveNow() else { throw Refusal("Nothing was brought back, because the present state could not be saved first. \(saveProblem ?? "")") }
        // Not read once more: the keeper would forget that a save of the state before may still be on its way
        take(.document(try keeper.bringBack(u)))
        say("The copy is back. What was here before is under Earlier versions.")
    }
    func ask(toRestore u: URL, name: String) async throws {
        let d = try await apart { try Keeper.look(u) }
        guard sheet == nil else { return }
        sheet = .ask(Ask(title: "Bring back \(name)?", text: "It has \(Words.count(d.courses.count, "course")), \(Words.count(d.cards.count, "card")) and \(Words.count(d.log.count, "answer")). It takes the place of everything that is here now. What is here now is kept under Earlier versions.", button: "Bring Back") { [weak self] in try self?.restore(u) })
    }
    func lookForCopies() { copies = keeper.copies() }

    /// An answer is on its way to the disk at once.
    private func save() {
        guard saving == nil, !isSaved else { return }
        waiting?.cancel()
        let d = document, revision = editor.revision
        saving = Task {
            let result: Swift.Result<String?, any Error>
            do { result = .success(try await apart { [keeper] in try keeper.save(d, revision: revision) }) } catch { result = .failure(error) }
            saving = nil
            done(result, revision)
        }
    }
    private func done(_ r: Swift.Result<String?, any Error>, _ revision: Int) {
        switch r {
        case .success(let warning):
            savedRevision = max(savedRevision, revision)
            saveProblem = nil
            if let w = warning, !messages.contains(w) { messages.append(w) }
            save()
        case .failure(let e):
            saveProblem = "Your last changes are not saved: \(e.localizedDescription) Novrin Tutor goes on trying."
            waiting?.cancel()
            waiting = Task { [weak self] in
                guard (try? await Task.sleep(for: .seconds(20))) != nil else { return }
                self?.save()
            }
        }
    }
    /// For quitting: waits until it is on the disk.
    @discardableResult func saveNow() -> Bool {
        guard !isSaved else { keeper.finishWriting(); return true }
        let r = editor.revision
        do { if let w = try keeper.save(document, revision: r) { messages.append(w) }; savedRevision = r; saveProblem = nil; return true } catch { saveProblem = "Your last changes are not saved: \(error.localizedDescription)"; return false }
    }

    // MARK: Changing

    private func changed() {
        // Its “Undo” would mean another step now
        if toast?.isUndo == true { toast = nil }
        replan(); save()
    }
    /// One step that can be undone.
    func edit<T>(_ title: String, _ body: (inout Document) throws -> T) throws -> T {
        guard isOpen else { throw Refusal("There is nothing open.") }
        let x = try editor.change(title, body)
        changed()
        return x
    }
    /// For a button outside of a form: a refusal becomes a message.
    @discardableResult func attempt(_ title: String, _ body: (inout Document) throws -> Void) -> Bool {
        do { try edit(title, body); return true } catch { messages.append(error.localizedDescription); return false }
    }
    func undo() {
        guard isOpen, let t = editor.undo() else { return }
        changed()
        stopExplaining()
        if isLearning { next() }
        say("Undone: \(t)")
    }
    func redo() {
        guard isOpen, let t = editor.redo() else { return }
        changed()
        if isLearning { next() }
        say("Done again: \(t)")
    }
    func say(_ s: String, button: String? = nil, run: (@MainActor () -> Void)? = nil) {
        toast = Toast(text: s, button: button, run: run)
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: s])
        fading?.cancel()
        fading = Task { [weak self] in
            guard (try? await Task.sleep(for: .seconds(button == nil ? 4 : 8))) != nil else { return }
            self?.toast = nil
        }
    }
    func hideToast() { toast = nil }
    func sayRemoved(_ s: String) { say(s, button: "Undo") { [weak self] in self?.undo() }; toast?.isUndo = true }
    func busy(_ body: () async -> Void) async {
        guard !isBusy else { return say("One moment, something else is still being done.") }
        isBusy = true
        defer { isBusy = false }
        await body()
    }

    // MARK: The day

    /// A new day, waiting cards, and a clock that was set.
    func tick() {
        let d = Day(learning: world.now(), in: world.zone())
        if d != today { today = d; more = Plan.More(); ahead = false; replan(); lookAtClock() } else if plan.waiting.contains(where: { $0.at <= moment }) { replan() }
    }
    private func lookAtClock() {
        guard isOpen, sheet == nil else { return }
        var d = document
        let n = d.mendClock(today: today)
        guard n > 0 else { return }
        sheet = .ask(Ask(title: "Was the clock of this Mac wrong?", text: "\(Words.count(n, "card was", "cards were")) answered on a day that has not come yet. By the clock, today is \(today.withWeekday). If that is right, the app can put these answers on today; otherwise the cards would sleep too long. If it is wrong, set the clock first.", button: "Today Is Right", isGrave: false) { [weak self] in
            guard let self else { return }
            try edit("Put Days Right") { _ = $0.mendClock(today: self.today) }
            say("\(Words.count(n, "card")) put right")
        })
    }
    private func replan() {
        plan = Plan(document, day: today, now: moment, course: learnCourse, more: more)
        // The card that is being looked at stays, unless it is gone
        if isLearning, !(side.map(plan.holds) ?? false) { next() }
        coming?.cancel()
        // Exactly when the next one comes back; nothing runs until then
        if let w = plan.waiting.first {
            let s = max(1, w.at - moment)
            coming = Task { [weak self] in
                guard (try? await Task.sleep(for: .seconds(s), clock: .continuous)) != nil else { return }
                self?.tick()
            }
        }
    }
    func moreDue() { more.due += plan.dueBeyond; replan() }
    func moreNew() { more.fresh += min(10, plan.freshBeyond); replan() }

    // MARK: Learning

    var card: Card? { side.flatMap { document.cards[id: $0.card] } }
    func learn(_ course: ID?) { learnCourse = course; section = .today; ahead = false; isLearning = true; isShown = false; replan() }
    func stopLearning() { isLearning = false; side = nil; isShown = false; stopExplaining() }
    func showWaiting() { ahead = true; next() }
    private func next() {
        let old = side
        side = plan.next ?? (ahead ? plan.waiting.first?.side : nil)
        isShown = false
        if side != old { stopExplaining() }
        asked = .now
    }
    func show() { if side != nil, !isShown { isShown = true } }
    /// What each button would do.
    func outcome(_ g: Grade) -> String {
        guard let s = side, let c = card else { return "" }
        let m = Method(wanted: document.settings.wanted).after(c.memory[s.side], g, day: today, at: moment, seed: Method.seed(s.card, s.side))
        return m.phase == .known ? Self.span(m.interval) : "\((m.wait ?? 60) / 60) min"
    }
    static func span(_ days: Int) -> String { days < 31 ? Words.count(days, "day") : days < 365 ? "\((Double(days) / 30.4).formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "en_US")))) months" : "\((Double(days) / 365.25).formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "en_US")))) years" }
    func answer(_ g: Grade) {
        guard isLearning, isShown, let s = side else { return }
        let seconds = Int(min(asked.duration(to: .now), .seconds(600)).components.seconds)
        // First: with the day of now, also in the night at 4
        let now = Day(learning: world.now(), in: world.zone())
        isShown = false
        attempt("Answer") { try $0.answer(s, g, day: max(now, today), at: moment, seconds: seconds) }
        next()
        if now != today { tick() }
    }
    func putAway() { guard isLearning, let s = side else { return }; isShown = false; if attempt("Put Away", { $0.putAway(s.card, until: today.adding(days: 1)) }) { sayRemoved("Put away until tomorrow") }; next() }
    func pauseCard() { guard isLearning, let s = side else { return }; isShown = false; if attempt("Pause Card", { $0.pause([s.card], true) }) { sayRemoved("Paused. You find it under Courses, Cards.") }; next() }
    /// Keys while learning and in a quiz. True when it was used.
    func key(_ c: String, isRepeat: Bool) -> Bool {
        guard isOpen, sheet == nil else { return false }
        if section == .today, isLearning, side != nil {
            if isRepeat { return [" ", "\r", "1", "2", "3", "4"].contains(c) }
            switch c {
            case " ", "\r": if isShown { answer(.good) } else { show() }
            case "1", "2", "3", "4": if isShown { answer(Grade(rawValue: Int(c)!)!) } else { return false }
            case "b": putAway()
            case "p": pauseCard()
            case "e": if let k = card { sheet = .card(k, draft: nil) }
            default: return false
            }
            return true
        }
        if section == .quiz, let r = run { return isRepeat ? false : r.key(c) }
        return false
    }

    // MARK: The writing model

    func lookForWriter() {
        let w = writer
        Task { if let s = try? await apart({ w.state }), s != writerState { writerState = s } }
    }
    var canWrite: Bool { writerState == .ready }
    func findPatterns(_ passages: [Passage]) {
        guard let c = course else { return }
        let d = document
        Task {
            await busy {
                let all = (try? await apart { d.fresh(passages.flatMap { Patterns.drafts($0, course: c.id) }) }) ?? []
                guard !all.isEmpty else { return say("No new cards were found by patterns. Lines such as “Term: meaning” work best.") }
                if attempt("Find Cards", { x in for a in x.fresh(all) where a.passage.map({ x.passages[id: $0] != nil }) ?? false { x.put(a) } }) { say("\(Words.count(all.count, "draft")) found. Look at them first.", button: "Show Drafts") { [self] in tab = .drafts } }
            }
        }
    }
    func suggest(_ what: [Suggest.What], _ passages: [Passage]) {
        guard job == nil, let c = course, canWrite else { return }
        job = Job(count: what.count * passages.count)
        written = []
        let w = writer
        writing = Task {
            var useless: String?
            outer: for p in passages {
                for k in what {
                    do {
                        let found = try await Suggest.drafts(k, p, course: c.id, by: w)
                        if Task.isCancelled { break outer }
                        guard document.passages[id: p.id] != nil, document.courses[id: c.id] != nil else { break outer }
                        written += found
                    } catch let e as WriterError {
                        useless = e.localizedDescription
                        // The others would fail in the same way
                        if case .unavailable = e { break outer }
                        if e == .silent { break outer }
                    } catch { break outer }
                    job?.done += 1
                }
            }
            // One step at the end: ⌘Z while learning takes back the last answer, not a draft
            let made = Task.isCancelled ? 0 : putDrafts()
            if !Task.isCancelled { job = nil }
            if let useless, !Task.isCancelled { messages.append(useless) }
            if made > 0 { say("\(Words.count(made, "draft")) written by Apple's model. They can be wrong: compare them with the passage.", button: "Show Drafts") { [self] in section = .courses; courseID = c.id; tab = .drafts } } else if useless == nil, !Task.isCancelled { say("Nothing new was written.") }
            lookForWriter()
        }
    }
    /// What the model has written so far becomes drafts, in one step.
    private func putDrafts() -> Int {
        let all = written
        written = []
        var n = 0
        if !all.isEmpty { attempt("Suggest") { d in for x in d.fresh(all) where d.courses[id: x.course] != nil && x.passage.map({ d.passages[id: $0] != nil }) ?? false { d.put(x); n += 1 } } }
        return n
    }
    func stopWriting() {
        guard job != nil else { return }
        writing?.cancel()
        job = nil
        let n = putDrafts()
        if n > 0 { say("Stopped. \(Words.count(n, "draft")) written before that.") }
    }
    func explain(_ kind: Explain, passage: ID?, asked: String, right: String) {
        stopExplaining()
        let mine = Explanation(kind: kind), id = mine.id
        explanation = mine
        let p = passage.flatMap { document.passages[id: $0] }, w = writer
        explaining = Task {
            do {
                let sofar: @Sendable (String) -> Void = { s in Task { @MainActor in if self.explanation?.id == id, self.explanation?.isDone == false { self.explanation?.text = Explain.clean(s) } } }
                var s: String
                do { s = try await Suggest.ask(w, kind.request(p, asked: asked, right: right), sofar: sofar) } catch WriterError.tooLong { s = try await Suggest.ask(w, kind.request(p, asked: asked, right: right, room: Suggest.room / 2), sofar: sofar) }
                guard !Task.isCancelled else { return }
                s = Explain.clean(s)
                explanation?.text = s; explanation?.isDone = true
                if s.isEmpty { explanation?.problem = "The model wrote nothing." }
            } catch { if !Task.isCancelled { explanation?.isDone = true; explanation?.problem = error.localizedDescription } }
        }
    }
    func stopExplaining() { explaining?.cancel(); explaining = nil; if explanation != nil { explanation = nil } }
}

/// A quiz that is going on.
@MainActor @Observable final class QuizRun {
    private(set) var quiz: Quiz
    let course: ID?, isTest: Bool, watch: Stopwatch
    private(set) var at = 0
    private(set) var isDone = false
    private(set) var seconds = 0
    /// What is being typed or put together, for each question.
    var text = ""
    var match: [Int?] = []
    var order: [Int] = []
    @ObservationIgnored private weak var model: TutorModel?
    @ObservationIgnored private var ending: Task<Void, Never>?

    init(_ q: Quiz, course: ID?, minutes: Int?, model: TutorModel) {
        (quiz, self.course, isTest, self.model) = (q, course, minutes != nil, model)
        watch = Stopwatch(limit: minutes.map { $0 * 60 })
        begin()
        if let m = minutes {
            ending = Task { [weak self] in
                guard (try? await Task.sleep(for: .seconds(m * 60), clock: .continuous)) != nil else { return }
                self?.finish()
            }
        }
    }
    var item: Quiz.Item { quiz.items[at] }
    var verdict: Quiz.Verdict? { quiz.verdicts[at] }
    static func isWord(_ w: String) -> Bool { NSSpellChecker.shared.checkSpelling(of: w, startingAt: 0, language: nil, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound }
    /// The fields show what was answered before.
    private func begin() {
        text = ""; match = item.left.map { _ in nil }; order = Array(item.mixed.indices)
        switch quiz.replies[at] { case .text(let s): text = s; case .match(let m): match = m; case .order(let o): order = o; default: break }
        model?.stopExplaining()
    }
    /// What stands in the fields becomes the answer.
    private func take() {
        guard verdict == nil else { return }
        switch item.kind {
        case .typed, .gap: quiz.reply(at, text.allSatisfy(\.isWhitespace) ? nil : .text(text))
        case .match: quiz.reply(at, match.allSatisfy { $0 == nil } ? nil : .match(match))
        // Untouched is no answer, unless the user says it with the button
        case .order: if order != Array(item.mixed.indices) || quiz.replies[at] != nil || !isTest { quiz.reply(at, .order(order)) }
        case .choice: break
        }
    }
    var canAnswer: Bool { switch item.kind { case .typed, .gap: !text.allSatisfy(\.isWhitespace); case .match: match.allSatisfy { $0 != nil }; case .order: true; case .choice: quiz.replies[at] != nil } }
    func choose(_ n: Int) {
        guard !isDone, verdict == nil, item.kind == .choice, item.choices.indices.contains(n) else { return }
        quiz.reply(at, .choice(n))
        if !isTest { quiz.judge(at, isWord: Self.isWord) }
    }
    func move(_ n: Int, by: Int) { let k = n + by; if order.indices.contains(n), order.indices.contains(k), verdict == nil, !isDone { order.swapAt(n, k); if isTest { quiz.reply(at, .order(order)) } } }
    /// Judges, or in a test only keeps the answer and goes on.
    func answer() {
        guard !isDone, verdict == nil, canAnswer else { return }
        if item.kind == .order { quiz.reply(at, .order(order)) } else { take() }
        if isTest { step(1) } else { quiz.judge(at, isWord: Self.isWord) }
    }
    /// The user does not know it.
    func giveUp() { guard !isDone, !isTest, verdict == nil else { return }; quiz.reply(at, nil); quiz.judge(at) }
    func step(_ by: Int) {
        guard !isDone else { return }
        if isTest { take() }
        let n = at + by
        if n >= quiz.items.count { if !isTest { finish() }; return }
        guard n >= 0 else { return }
        at = n
        begin()
    }
    func decide(_ n: Int, _ isRight: Bool) { quiz.decide(n, isRight); if isDone { keep() } }
    func finish() {
        guard !isDone else { return }
        take()
        if isTest { quiz.judgeAll(isWord: Self.isWord) }
        ending?.cancel()
        seconds = watch.limit.map { min($0, watch.passed()) } ?? watch.passed()
        isDone = true
        model?.stopExplaining()
        keep()
    }
    @ObservationIgnored private var kept: ID?
    /// The result goes into the list, and follows when the user decides a close answer.
    private func keep() {
        guard let m = model, quiz.judged > 0 else { return }
        var r = quiz.result(course: course, at: m.moment, day: m.today, isTest: isTest, seconds: seconds)
        if let k = kept, let old = m.document.results[id: k] { (r.id, r.at, r.day) = (k, old.at, old.day) }
        m.attempt("Quiz") { d in if r.id == 0 { r.id = d.number() }; d.results.put(r) }
        kept = r.id
    }
    func stop() { ending?.cancel() }
    var answered: Int { quiz.replies.count { $0 != nil } }
    func key(_ c: String) -> Bool {
        guard !isDone else { return false }
        if c == "\r" { if verdict != nil { step(1) } else if canAnswer { answer() } else { return false }; return true }
        if item.kind == .choice, verdict == nil, let n = Int(c), item.choices.indices.contains(n - 1) { choose(n - 1); return true }
        return false
    }
}
/// A list that waits for a yes.
@MainActor @Observable final class ListJob: Identifiable {
    let id = UUID(), file: String
    var list: Incoming { didSet { look() } }
    private(set) var outcome = Incoming.Outcome()
    /// A long list takes a moment.
    private(set) var isLooking = false
    @ObservationIgnored private var turn = 0
    private let document: Document, course: ID
    init(file: String, list: Incoming, document: Document, course: ID) { (self.file, self.list, self.document, self.course) = (file, list, document, course); look() }
    private func look() {
        turn += 1
        let mine = turn, (l, c, d) = (list, course, document)
        isLooking = true
        Task {
            let o = try? await apart { l.outcome(course: c, in: d) }
            guard mine == turn, let o else { return }
            (outcome, isLooking) = (o, false)
        }
    }
}
