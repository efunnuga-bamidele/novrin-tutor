import NovrinUI
import SwiftUI
import TutorCore

struct SheetView: View {
    let model: TutorModel, sheet: TutorModel.Sheet, files: Files
    var body: some View {
        Group {
            switch sheet {
            case .course(let c): CourseForm(model: model, old: c)
            case .typed: TypedForm(model: model)
            case .card(let c, let d): CardForm(model: model, files: files, old: c, draft: d)
            case .lesson(let l, let d): LessonForm(model: model, old: l, draft: d)
            case .question(let q, let d): QuestionForm(model: model, old: q, draft: d)
            case .list(let j): ListForm(model: model, job: j)
            case .ask(let a): AskForm(model: model, ask: a)
            case .read(let id): ReadView(model: model, id: id)
            case .source(let p): Frame(model: model, title: "Where it comes from", button: nil, go: {}) { SourceBox(model: model, passage: p) }
            }
        }
        .environment(model).environment(\.skin, model.isLight ? .light : .dark).environment(\.palette, model.section.palette)
    }
}
/// A form: its title, what is in it, and its buttons. A refusal stands in it.
private struct Frame<Content: View>: View {
    let model: TutorModel, title: String, button: String?
    var width: CGFloat = 560, isGrave = false
    /// True when it is done.
    let go: () throws -> Void
    @ViewBuilder let content: Content
    @State private var problem: String?
    @State private var height = 200.0
    @State private var isLeaving = false
    @Environment(\.skin) private var skin
    @Environment(\.palette) private var palette
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(verbatim: title).font(.system(size: 19)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            ScrollView { VStack(alignment: .leading, spacing: 12) { content }.frame(width: width - 44, alignment: .leading).padding(.horizontal, 2).onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 } }
                .frame(height: min(height + 2, 430)).scrollBounceBehavior(.basedOnSize)
            if let problem { Hint(text: problem) }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button(button == nil ? "Close" : "Cancel") { if model.sheet?.isForm == true, model.isTouched { isLeaving = true } else { model.sheet = nil } }.modifier(PaneButton()).keyboardShortcut(.cancelAction)
                    .alert("Throw away what you have changed?", isPresented: $isLeaving) { Button("Throw Away", role: .destructive) { model.sheet = nil }; Button("Go On", role: .cancel) {} } message: { Text("It is not saved yet.") }
                if let button { Button(button) { do { let s = model.sheet?.id; try go(); if model.sheet?.id == s { model.sheet = nil } } catch { problem = error.localizedDescription } }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(!model.unread.isEmpty) }
            }
        }
        .padding(20).frame(width: width).foregroundStyle(skin.ink).background { if skin.isLight { Tone.paper } else { palette.dark } }
        .environment(\.colorScheme, skin.isLight ? .light : .dark).tint(skin.accent(palette))
    }
}
private struct AskForm: View {
    let model: TutorModel, ask: TutorModel.Ask
    var body: some View { Frame(model: model, title: ask.title, button: ask.button, width: 460, go: ask.go) { Note(ask.text) } }
}
private struct CourseForm: View {
    let model: TutorModel, old: Course
    @State private var name: String
    init(model: TutorModel, old: Course) { (self.model, self.old) = (model, old); _name = State(initialValue: old.name) }
    var body: some View {
        Frame(model: model, title: old.id == 0 ? "New Course" : "Rename the Course", button: old.id == 0 ? "Make Course" : "Rename", width: 420) {
            if old.id == 0 { model.courseID = try model.edit("New Course") { $0.addCourse(name) }; model.section = .courses; model.tab = .material } else { try model.edit("Rename Course") { d in guard var c = d.courses[id: old.id] else { throw Refusal("This course is not there any more.") }; c.name = Words.clean(name, most: Limits.name, lines: false); d.courses.put(c) } }
        } content: { Labelled("Name") { TextLine("Name", $name, example: "Biology", most: Limits.name) } }
    }
}
private struct TypedForm: View {
    let model: TutorModel
    @State private var name = ""
    @State private var text = ""
    var body: some View {
        Frame(model: model, title: "Type or Paste Material", button: "Add", width: 640) {
            guard let c = model.course else { return }
            guard !text.allSatisfy(\.isWhitespace) else { throw Refusal("There is no text yet.") }
            model.materialID = try model.edit("Add Material") { try $0.add(TutorCore.Text.typed(text), name: name.isEmpty ? String(Words.clean(text, most: 40, lines: false)) : name, course: c.id, at: model.moment) }
        } content: {
            Labelled("Name") { TextLine("Name", $name, example: "Chapter 3", most: Limits.name) }
            Labelled("Text") { TextLine("Text", $text, most: Limits.letters, lines: 10...16) }
            Note("A line such as “# Title” begins a new part. “Term: meaning”, lists and tables can be found by the patterns.")
        }
    }
}

private struct CardForm: View {
    let model: TutorModel, files: Files, old: Card, draft: ID?
    @State private var card: Card
    @State private var tags: String
    @State private var pictures: [Data?] = [nil, nil]
    @State private var isSure = false
    init(model: TutorModel, files: Files, old: Card, draft: ID?) { (self.model, self.files, self.old, self.draft) = (model, files, old, draft); _card = State(initialValue: old); _tags = State(initialValue: old.tags.joined(separator: ", ")) }
    private func save() throws {
        var c = card
        c.front = Words.clean(c.front, most: .max); c.back = Words.clean(c.back, most: .max)
        c.tags = Array(Set(tags.split(separator: ",").map { Words.clean(String($0), most: Limits.name, lines: false) }.filter { !$0.isEmpty })).sorted()
        let new = pictures, k = model.keeper
        try model.edit(old.id == 0 && draft == nil ? "New Card" : "Change Card") { d in
            for (n, p) in new.enumerated() { if let p { let id = d.number(); try k.addPicture(p, id: id); if n == 0 { c.frontPicture = id } else { c.backPicture = id } } }
            if let draft { try d.take(draft, as: .card(c)); return }
            if old.id != 0 {
                // What was learned meanwhile stays; only what is in this form changes
                guard let now = d.cards[id: old.id] else { throw Refusal("This card is not there any more.") }
                let wanted = c.kind == .gap || !card.both ? 1 : 2
                c.memory = wanted <= now.memory.count ? Array(now.memory.prefix(wanted)) : now.memory + [Memory()]
                c.isPaused = now.isPaused
                if c.front != now.front || c.back != now.back { c.isChanged = now.isChanged || now.origin != .own }
            }
            d.put(c)
        }
        if draft != nil { model.say("Taken as you changed it") }
    }
    var body: some View {
        Frame(model: model, title: draft != nil ? "Change the Draft" : old.id == 0 ? "New Card" : "Change the Card", button: draft != nil ? "Take It Like This" : old.id == 0 ? "Add Card" : "Save", width: 600, go: save) {
            OriginLine(origin: old.origin, isChanged: old.isChanged, isDraft: draft != nil)
            if old.id == 0 { Picker("Kind of card", selection: Binding { card.kind } set: { k in card.kind = k; if k == .gap { card.memory = [Memory()] } }) { Text("Front and back").tag(Card.Kind.basic); Text("Sentence with a gap").tag(Card.Kind.gap) }.pickerStyle(.segmented).labelsHidden() }
            if card.kind == .gap {
                Labelled("Sentence") { TextLine("Sentence", $card.front, example: "Water boils at {{100}} degrees.", lines: 2...6) }
                Note("Put the words that are to be hidden in double curly brackets.")
                Labelled("To add after the answer (may be empty)") { TextLine("To add after the answer", $card.back, lines: 1...5) }
            } else {
                Labelled("Front") { TextLine("Front", $card.front, example: "One clear question", lines: 2...6) }
                picture(0)
                Labelled("Back") { TextLine("Back", $card.back, example: "A short answer", lines: 2...6) }
                picture(1)
                Toggle("Ask in both directions", isOn: Binding { card.both } set: { on in model.isTouched = true; if on { if !card.both { card.memory.append(Memory()) } } else if card.both { card.memory.removeLast() } }).toggleStyle(.checkbox).font(.system(size: 13))
                if old.both, !card.both { Hint(text: "What is known about the other direction is lost with this. ⌘Z brings it back.") }
            }
            Labelled("Tags, with commas between") { TextLine("Tags", $tags, example: "chapter 3, exam", most: 2_000) }
            if old.id != 0, draft == nil, card.memory.contains(where: { $0.phase != .new }) {
                Button("Begin Again With This Card…") { isSure = true }.modifier(PaneButton())
                    .alert("Begin again with this card?", isPresented: $isSure) { Button("Begin Again", role: .destructive) { if model.attempt("Begin Again", { $0.forget(old.id) }) { model.sheet = nil; model.sayRemoved("The card is new again") } }; Button("Cancel", role: .cancel) {} } message: { Text("It is asked like a new one. Your earlier answers stay in the record.") }
            }
            SourceBox(model: model, passage: old.passage)
        }
    }
    @ViewBuilder private func picture(_ n: Int) -> some View {
        let id = n == 0 ? card.frontPicture : card.backPicture, side = n == 0 ? "front" : "back"
        HStack(spacing: 10) {
            if let p = pictures[n], let i = NSImage(data: p) { Image(nsImage: i).resizable().scaledToFit().frame(maxWidth: 160, maxHeight: 90).accessibilityLabel("New picture for the \(side)") } else if id != nil { CardPicture(model: model, id: id, most: 90, name: "Picture of the \(side)").frame(maxWidth: 160, alignment: .leading) }
            Button(pictures[n] == nil && id == nil ? "Add a Picture…" : "Another Picture…") { files.pickPicture { pictures[n] = $0; model.isTouched = true } }.modifier(PaneButton()).accessibilityLabel("Picture for the \(side)")
            if pictures[n] != nil || id != nil { Button("Remove Picture") { model.isTouched = true; pictures[n] = nil; if n == 0 { card.frontPicture = nil } else { card.backPicture = nil } }.modifier(PaneButton()).accessibilityLabel("Remove the picture of the \(side)") }
        }
    }
}
private struct LessonForm: View {
    let model: TutorModel, old: Lesson, draft: ID?
    @State private var lesson: Lesson
    init(model: TutorModel, old: Lesson, draft: ID?) { (self.model, self.old, self.draft) = (model, old, draft); _lesson = State(initialValue: old) }
    var body: some View {
        Frame(model: model, title: draft != nil ? "Change the Draft" : old.id == 0 ? "New Lesson" : "Change the Lesson", button: draft != nil ? "Take It Like This" : old.id == 0 ? "Add Lesson" : "Save", width: 640) {
            var l = lesson
            l.title = Words.clean(l.title, most: .max, lines: false); l.text = Words.clean(l.text, most: .max)
            try model.edit(draft != nil ? "Take Draft" : old.id == 0 ? "New Lesson" : "Change Lesson") { d in
                if let draft { return try d.take(draft, as: .lesson(l)) }
                if old.id != 0 { guard d.lessons[id: old.id] != nil else { throw Refusal("This lesson is not there any more.") }; if l.title != old.title || l.text != old.text { l.isChanged = old.isChanged || old.origin != .own } }
                d.put(l)
            }
        } content: {
            OriginLine(origin: old.origin, isChanged: old.isChanged, isDraft: draft != nil)
            Labelled("Title") { TextLine("Title", $lesson.title, most: Limits.name) }
            Labelled("Text") { TextLine("Text", $lesson.text, most: Limits.lesson, lines: 8...16) }
            SourceBox(model: model, passage: old.passage)
        }
    }
}
private struct ReadView: View {
    let model: TutorModel, id: ID
    var body: some View {
        if let l = model.document.lessons[id: id] {
            Frame(model: model, title: l.title, button: nil, width: 680, go: {}) {
                OriginLine(origin: l.origin, isChanged: l.isChanged)
                Text(verbatim: l.text).font(.system(size: 15)).lineSpacing(5).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                SourceBox(model: model, passage: l.passage)
            }
        } else { Frame(model: model, title: "This lesson is not there any more.", button: nil, go: {}) { EmptyView() } }
    }
}
private struct QuestionForm: View {
    let model: TutorModel, old: Question, draft: ID?
    @State private var q: Question
    /// Lines that are being written; empty ones do not count.
    @State private var right: String
    @State private var wrong: [String]
    @State private var left: [String]
    @State private var partners: [String]
    @State private var steps: [String]
    init(model: TutorModel, old: Question, draft: ID?) {
        (self.model, self.old, self.draft) = (model, old, draft)
        func fill(_ s: [String], _ n: Int) -> [String] { s + [String](repeating: "", count: max(0, n - s.count)) }
        _q = State(initialValue: old); _right = State(initialValue: old.right.joined(separator: "\n")); _wrong = State(initialValue: fill(old.wrong, 3))
        _left = State(initialValue: fill(old.pairs.map(\.left), 4)); _partners = State(initialValue: fill(old.pairs.map(\.right), 4)); _steps = State(initialValue: fill(old.steps, 4))
    }
    private func save() throws {
        var x = q
        func c(_ s: String) -> String { Words.clean(s, most: .max, lines: false) }
        x.prompt = Words.clean(x.prompt, most: .max); x.explanation = Words.clean(x.explanation, most: .max)
        (x.right, x.wrong, x.pairs, x.steps) = ([], [], [], [])
        let lines = right.components(separatedBy: "\n").map(c).filter { !$0.isEmpty }
        switch x.kind {
        case .choice: x.right = lines.isEmpty ? [] : [lines.joined(separator: " ")]; x.wrong = wrong.map(c).filter { !$0.isEmpty }
        case .typed, .gap: x.right = lines
        case .match:
            for (a, b) in zip(left.map(c), partners.map(c)) where !a.isEmpty || !b.isEmpty { guard !a.isEmpty, !b.isEmpty else { throw Refusal("One of the pairs has only one half.") }; x.pairs.append(Pair(a, b)) }
        case .order: x.steps = steps.map(c).filter { !$0.isEmpty }
        }
        try model.edit(draft != nil ? "Take Draft" : old.id == 0 ? "New Question" : "Change Question") { d in
            if let draft { return try d.take(draft, as: .question(x)) }
            if old.id != 0 { guard d.questions[id: old.id] != nil else { throw Refusal("This question is not there any more.") }; if x != old { x.isChanged = old.isChanged || old.origin != .own } }
            d.put(x)
        }
    }
    var body: some View {
        Frame(model: model, title: draft != nil ? "Change the Draft" : old.id == 0 ? "New Question" : "Change the Question", button: draft != nil ? "Take It Like This" : old.id == 0 ? "Add Question" : "Save", width: 620, go: save) {
            OriginLine(origin: old.origin, isChanged: old.isChanged, isDraft: draft != nil)
            if old.id == 0, draft == nil { Labelled("Kind") { Choice("Kind of question", [(.choice, "Choice"), (.typed, "Typed answer"), (.gap, "Sentence with a gap"), (.match, "Matching"), (.order, "Right order")], q.kind) { q.kind = $0 }.fixedSize() } }
            Labelled(q.kind == .gap ? "Sentence" : "Question") { TextLine(q.kind == .gap ? "Sentence" : "Question", $q.prompt, example: q.kind == .gap ? "Water boils at {{100}} degrees." : "", lines: 1...5) }
            switch q.kind {
            case .choice:
                Labelled("Right answer") { TextLine("Right answer", $right, most: 1_000, lines: 1...3) }
                Labelled("Wrong answers") { lines($wrong, "Wrong answer", most: Limits.choices - 1) }
            case .typed: Labelled("Right answers, one in each line") { TextLine("Right answers", $right, most: 10_000, lines: 2...6) }
            case .gap: Labelled("Other right answers, one in each line (may be empty)") { TextLine("Other right answers", $right, most: 10_000, lines: 1...4) }
            case .match:
                ForEach(left.indices, id: \.self) { n in HStack { TextLine("Left \(n + 1)", $left[n], most: 1_000); TextLine("Right \(n + 1)", $partners[n], most: 1_000) } }
                if left.count < Limits.choices { Button("One More Pair") { left.append(""); partners.append("") }.modifier(PaneButton()) }
            case .order: Labelled("Steps in the right order") { lines($steps, "Step", most: Limits.steps) }
            }
            Labelled("Explanation, shown after the answer (may be empty)") { TextLine("Explanation", $q.explanation, lines: 1...4) }
            SourceBox(model: model, passage: old.passage)
        }
    }
    @ViewBuilder private func lines(_ b: Binding<[String]>, _ name: String, most: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(b.wrappedValue.indices, id: \.self) { n in TextLine("\(name) \(n + 1)", b[n], most: 1_000) }
            if b.wrappedValue.count < most { Button("One More") { b.wrappedValue.append("") }.modifier(PaneButton()) }
        }
    }
}
private struct ListForm: View {
    let model: TutorModel
    @Bindable var job: ListJob
    @Environment(\.skin) private var skin
    var body: some View {
        let o = job.outcome, l = job.list
        Frame(model: model, title: "Read “\(job.file)”", button: job.isLooking ? "One Moment…" : "Add \(Words.count(o.cards.count, "Card"))", width: 720) {
            guard !job.isLooking else { throw Refusal("One moment, the list is still being read.") }
            guard !o.cards.isEmpty else { throw Refusal("There is nothing to add. Look which column is the front and which the back.") }
            try model.edit("Read List") { d in for c in o.cards { d.put(c) } }
            model.section = .courses; model.tab = .cards
            model.say("\(Words.count(o.cards.count, "card")) added")
        } content: {
            Note("What does each column hold?")
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                    GridRow { ForEach(l.roles.indices, id: \.self) { n in Choice("Column \(n + 1)", Incoming.Role.allCases.map { ($0, $0.title) }, l.roles[n]) { job.list.roles[n] = $0 }.frame(width: 150) } }
                    if let h = l.head { GridRow { ForEach(h.indices, id: \.self) { Text(verbatim: h[$0]).fontWeight(.semibold).lineLimit(1).frame(width: 150, alignment: .leading) } } }
                    ForEach(Array(l.rows.prefix(6).enumerated()), id: \.offset) { _, r in GridRow { ForEach(r.indices, id: \.self) { Text(verbatim: String(r[$0].prefix(120)).replacingOccurrences(of: "\n", with: " ")).lineLimit(1).frame(width: 150, alignment: .leading) } } }
                }
                .font(.system(size: 12.5)).padding(.bottom, 8)
            }
            HStack(spacing: 18) {
                Toggle("The first line names the columns", isOn: $job.list.hasHead)
                Toggle("The text is written as HTML", isOn: $job.list.isHTML)
            }
            .toggleStyle(.checkbox).font(.system(size: 13))
            if let n = l.note { Hint(text: n) }
            if let c = o.cards.first { TextBlock(name: "The first card will be", text: "\(c.front)\n→ \(c.kind == .gap ? Gap.answer(c.front) : c.back)") }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "\(Words.count(o.cards.count, "new card")) for “\(model.course?.name ?? "")”").font(.system(size: 14, weight: .medium))
                if o.same > 0 { Note("\(Words.count(o.same, "card is", "cards are")) there already and left out.") }
                if o.bad > 0 { Hint(text: "\(Words.count(o.bad, "line has", "lines have")) no front or no back and cannot become a card.") }
                if o.cut > 0 { Hint(text: "\(Words.count(o.cut, "card is", "cards are")) longer than 4,000 letters and would be cut.") }
                if o.media > 0 { Hint(text: "\(Words.count(o.media, "picture or sound", "pictures or sounds")) cannot come with such a file.") }
                if l.isAnki { Note("Anki's text files do not say what you have learned. The cards begin as new ones.") }
            }
        }
    }
}
