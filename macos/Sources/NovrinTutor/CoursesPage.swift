import NovrinUI
import SwiftUI
import TutorCore

struct CoursesPage: View {
    @Bindable var model: TutorModel
    let files: Files
    var body: some View {
        let d = model.document
        if let c = model.course {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    if d.courses.count > 1 { Choice("Course", d.courses.map { ($0.id, $0.name) }, c.id) { model.courseID = $0 }.frame(maxWidth: 260).environment(\.colorScheme, .dark) } else { Text(verbatim: c.name).font(.system(size: 22)).lineLimit(1) }
                    IconButton("Rename the course", "pencil") { model.sheet = .course(c) }.environment(\.skin, .dark)
                    IconButton("Remove the course", "trash") { remove(c) }.environment(\.skin, .dark)
                    Spacer(minLength: 0)
                    Button("New Course…") { model.sheet = .course(Course(name: "")) }.buttonStyle(.chip)
                }
                .foregroundStyle(.white)
                HStack(spacing: 6) {
                    ForEach(TutorModel.Tab.allCases, id: \.self) { t in
                        let n = count(t, c.id, d), isOn = model.tab == t
                        Button { model.tab = t } label: { Text(verbatim: "\(t.rawValue.capitalized)  \(n)").font(.system(size: 13, weight: isOn ? .semibold : .medium)).monospacedDigit().padding(.horizontal, 12).frame(height: 30).background(.white.opacity(isOn ? 0.24 : 0.08), in: .rect(cornerRadius: 9)).contentShape(.rect) }
                            .buttonStyle(.plain).accessibilityLabel("\(t.rawValue.capitalized), \(n)").accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.white)
                switch model.tab {
                case .material: MaterialTab(model: model, files: files, course: c)
                case .drafts: DraftsTab(model: model, course: c)
                case .cards: CardsTab(model: model, files: files, course: c)
                case .lessons: LessonsTab(model: model, course: c)
                case .questions: QuestionsTab(model: model, course: c)
                }
            }
            .padding(.horizontal, 24).padding(.top, 2)
        } else {
            Scroll(title: "Courses") { Pane { Note("A course holds the material, the cards and the questions of one subject."); Button("New Course…") { model.sheet = .course(Course(name: "")) }.buttonStyle(MainButton()) } }
        }
    }
    private func count(_ t: TutorModel.Tab, _ c: ID, _ d: Document) -> Int {
        switch t { case .material: d.materials.count { $0.course == c && !$0.isRemoved }; case .drafts: d.drafts.count { $0.course == c }; case .cards: d.cards.count { $0.course == c }; case .lessons: d.lessons.count { $0.course == c }; case .questions: d.questions.count { $0.course == c } }
    }
    private func remove(_ c: Course) {
        let d = model.document, n = d.cards.count { $0.course == c.id }
        model.sheet = .ask(.init(title: "Remove “\(c.name)”?", text: "Its material, \(Words.count(n, "card")), lessons and questions go with it, and what is known about them. Your files are not touched. ⌘Z brings it back.", button: "Remove") { try model.edit("Remove Course") { $0.removeCourse(c.id) }; model.sayRemoved("“\(c.name)” removed") })
    }
}
/// A column that scrolls. Its width does not depend on the scroll bar.
struct Column<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder let content: Content
    var body: some View {
        GeometryReader { g in ScrollView { LazyVStack(spacing: spacing) { content }.frame(width: max(100, g.size.width - 16)).padding(.bottom, 24).frame(maxWidth: .infinity, alignment: .leading) } }
    }
}

// MARK: Material

private struct MaterialTab: View {
    let model: TutorModel, files: Files, course: Course
    @Environment(\.skin) private var skin
    var body: some View {
        let d = model.document, all = d.materials.filter { $0.course == course.id && !$0.isRemoved }, m = all.first { $0.id == model.materialID } ?? all.first
        HStack(alignment: .top, spacing: 14) {
            Column {
                Pane {
                    HStack(spacing: 8) { Button("Add Files…") { files.pickMaterial() }; Button("Type…") { model.sheet = .typed } }.modifier(PaneButton()).disabled(model.isBusy)
                    if model.isBusy { ProgressView().controlSize(.small) }
                    if all.isEmpty { Note("Text, Markdown, Word, PDF or EPUB. You can also drop files on the window. They are only read, and their words are kept in the app.") }
                    ForEach(all) { x in
                        Button { model.materialID = x.id } label: {
                            VStack(alignment: .leading, spacing: 1) { Text(verbatim: x.name).font(.system(size: 13.5, weight: x.id == m?.id ? .semibold : .regular)).lineLimit(2); Text(verbatim: kind(x.kind)).font(.system(size: 11.5)).foregroundStyle(skin.soft) }
                                .padding(.horizontal, 10).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading).background(skin.ink.opacity(x.id == m?.id ? 0.1 : 0.0), in: .rect(cornerRadius: 8)).contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(x.id == m?.id ? .isSelected : [])
                    }
                }
            }
            .frame(width: 236)
            if let m {
                let passages = d.passages(of: m.id)
                Column {
                    Pane {
                        HStack(spacing: 8) { Text(verbatim: m.name).font(.system(size: 17, weight: .medium)).lineLimit(2); Spacer(minLength: 0); IconButton("Remove this material", "trash") { remove(m) } }
                        if let n = m.note { Hint(text: n, isBad: false) }
                        Flow {
                            Button("Find Cards by Patterns") { model.findPatterns(passages) }.disabled(model.isBusy)
                            if model.canWrite, passages.count > 1, passages.count <= 40 { Button("Suggest Cards for All \(passages.count) Passages") { model.suggest([.cards], passages) }.disabled(model.job != nil) }
                        }
                        .modifier(PaneButton())
                        Note(model.canWrite ? "Suggestions become drafts. You take, change or throw away each one." : (model.writerState.words ?? ""))
                    }
                    ForEach(passages) { p in PassagePane(model: model, passage: p, course: course) }
                }
            } else { Spacer(minLength: 0) }
        }
    }
    private func kind(_ k: TutorCore.Material.Kind) -> String { switch k { case .typed: "Typed"; case .text: "Text"; case .markdown: "Markdown"; case .word: "Word"; case .pdf: "PDF"; case .epub: "EPUB book" } }
    private func remove(_ m: TutorCore.Material) { if model.attempt("Remove Material", { $0.removeMaterial(m.id) }) { model.sayRemoved("Removed. Passages that your cards use are kept.") } }
}
private struct PassagePane: View {
    let model: TutorModel, passage: Passage, course: Course
    var body: some View {
        let p = passage, used = model.document.cards.count { $0.passage == p.id }
        Pane(title: [p.heading.isEmpty ? "Passage \(p.number)" : p.heading, p.page.map { "page \($0)" }].compactMap(\.self).joined(separator: ", ")) {
            Text(verbatim: p.text).font(.system(size: 13.5)).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Flow {
                Button("New Card…") { model.sheet = .card(Card(course: course.id, front: "", back: "", passage: p.id), draft: nil) }.accessibilityLabel("New card from passage \(p.number)")
                if model.canWrite {
                    Button("Suggest Cards") { model.suggest([.cards], [p]) }.accessibilityLabel("Suggest cards from passage \(p.number)").disabled(model.job != nil)
                    Button("Suggest a Lesson") { model.suggest([.lesson], [p]) }.accessibilityLabel("Suggest a lesson from passage \(p.number)").disabled(model.job != nil)
                    Button("Suggest Questions") { model.suggest([.questions], [p]) }.accessibilityLabel("Suggest questions from passage \(p.number)").disabled(model.job != nil)
                }
            }
            .modifier(PaneButton())
            if used > 0 { Note("\(Words.count(used, "card")) from this passage") }
        }
    }
}

// MARK: Drafts

private struct DraftsTab: View {
    let model: TutorModel, course: Course
    var body: some View {
        let all = model.document.drafts.filter { $0.course == course.id }
        Column {
            Pane {
                Note(all.isEmpty ? "No drafts. Suggestions from your material come here first." : "Compare each draft with its passage. Nothing here is asked before you take it.")
                if all.count > 1 { Button("Throw All Away…") { model.sheet = .ask(.init(title: "Throw \(all.count) drafts away?", text: "⌘Z brings them back.", button: "Throw Away") { try model.edit("Throw Drafts Away") { $0.removeDrafts(Set(all.map(\.id))) } }) }.modifier(PaneButton()) }
            }
            ForEach(all.prefix(200)) { DraftPane(model: model, draft: $0) }
            if all.count > 200 { Pane { Note("The first 200 of \(all.count). The others follow when these are done.") } }
        }
    }
}
private struct DraftPane: View {
    let model: TutorModel, draft: Draft
    @Environment(\.skin) private var skin
    private var kind: String { switch draft.thing { case .card(let c): c.kind == .gap ? "Card with a gap" : "Card"; case .lesson: "Lesson"; case .question(let q): q.kind == .order ? "Question: the right order" : "Question" } }
    private var name: String { switch draft.thing { case .card(let c): c.title; case .lesson(let l): l.title; case .question(let q): q.prompt } }
    var body: some View {
        Pane(title: "Draft. " + kind) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    thing
                    OriginLine(origin: draft.origin, isDraft: true)
                    ForEach(draft.warnings, id: \.self) { Hint(text: $0) }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                SourceBox(model: model, passage: draft.passage).frame(maxWidth: .infinity)
            }
            HStack(spacing: 8) {
                Button("Take") { if model.attempt("Take Draft", { try $0.take(draft.id) }) { model.say("Taken") } }.buttonStyle(MainButton()).accessibilityLabel("Take “\(name.prefix(60))”")
                Button("Change…") { model.sheet = sheet }.modifier(PaneButton()).accessibilityLabel("Change “\(name.prefix(60))”")
                Button("Throw Away") { if model.attempt("Throw Draft Away", { $0.removeDrafts([draft.id]) }) { model.sayRemoved("Thrown away") } }.modifier(PaneButton()).accessibilityLabel("Throw away “\(name.prefix(60))”")
            }
        }
    }
    private var sheet: TutorModel.Sheet { switch draft.thing { case .card(let c): .card(c, draft: draft.id); case .lesson(let l): .lesson(l, draft: draft.id); case .question(let q): .question(q, draft: draft.id) } }
    @ViewBuilder private var thing: some View {
        switch draft.thing {
        case .card(let c):
            line(c.kind == .gap ? "Sentence" : "Front", c.front)
            if !c.back.isEmpty { line("Back", c.back) }
        case .lesson(let l): line("Title", l.title); line("Text", l.text)
        case .question(let q): QuestionLines(q: q)
        }
    }
    private func line(_ n: String, _ t: String) -> some View { TextBlock(name: n, text: t) }
}
struct TextBlock: View {
    let name: String, text: String
    @Environment(\.skin) private var skin
    var body: some View { VStack(alignment: .leading, spacing: 2) { Text(name).font(.system(size: 11.5, weight: .medium)).foregroundStyle(skin.soft); Text(verbatim: text).font(.system(size: 14)).lineSpacing(2).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) } }
}
/// A question with its answers, for looking at.
struct QuestionLines: View {
    let q: Question
    var body: some View {
        TextBlock(name: "Question", text: q.prompt)
        switch q.kind {
        case .choice: TextBlock(name: "Right", text: q.right.joined()); TextBlock(name: "Wrong", text: q.wrong.map { "• " + $0 }.joined(separator: "\n"))
        case .typed: TextBlock(name: "Right", text: q.right.joined(separator: "\n"))
        case .gap: EmptyView()
        case .match: TextBlock(name: "Pairs", text: q.pairs.map { "\($0.left) – \($0.right)" }.joined(separator: "\n"))
        case .order: TextBlock(name: "Right order", text: q.steps.enumerated().map { "\($0 + 1). \($1)" }.joined(separator: "\n"))
        }
        if !q.explanation.isEmpty { TextBlock(name: "Explanation", text: q.explanation) }
    }
}

// MARK: Cards, lessons, questions

private struct CardsTab: View {
    enum Which: String, CaseIterable { case all = "All cards", hard = "Hard ones", paused = "Paused", model = "Written by the model", pictures = "With a picture" }
    let model: TutorModel, files: Files, course: Course
    @State private var query = ""
    @State private var which = Which.all
    var body: some View {
        let words = Words.list(query), mine = model.document.cards.filter { c in
            guard c.course == course.id else { return false }
            switch which { case .all: break; case .hard: if !c.isHard { return false }; case .paused: if !c.isPaused { return false }; case .model: if c.origin != .model { return false }; case .pictures: if c.frontPicture == nil && c.backPicture == nil { return false } }
            guard !words.isEmpty else { return true }
            let t = Words.fold(c.front + " " + c.back + " " + c.tags.joined(separator: " "))
            return words.allSatisfy(t.contains)
        }
        Column {
            Pane {
                Flow {
                    Button("New Card…") { model.sheet = .card(Card(course: course.id, front: "", back: ""), draft: nil) }
                    Button("Read a List…") { files.pickList() }
                    Button("Save as CSV…") { files.saveCards(anki: false) }
                    Button("Save for Anki…") { files.saveCards(anki: true) }
                }
                .modifier(PaneButton()).disabled(model.isBusy)
                HStack(spacing: 10) {
                    TextField("Search cards", text: $query, prompt: Text("Search")).modifier(FieldBox()).accessibilityLabel("Search cards")
                    Choice("Which cards", Which.allCases.map { ($0, $0.rawValue) }, which) { which = $0 }.fixedSize()
                }
            }
            Pane {
                if mine.isEmpty { Note(query.isEmpty && which == .all ? "No cards yet. Write one, read a list, or let the app suggest some from your material." : "No card fits.") }
                Longer(all: Array(mine), step: 60) { c in
                    HStack(spacing: 6) {
                        CardLine(card: c, today: model.today)
                        IconButton(c.isPaused ? "Ask “\(c.title.prefix(40))” again" : "Pause “\(c.title.prefix(40))”", c.isPaused ? "play" : "pause") { model.attempt(c.isPaused ? "Ask Again" : "Pause Card") { $0.pause([c.id], !c.isPaused) } }
                        IconButton("Change “\(c.title.prefix(40))”", "pencil") { model.sheet = .card(c, draft: nil) }
                        IconButton("Remove “\(c.title.prefix(40))”", "trash") { if model.attempt("Remove Card", { $0.removeCards([c.id]) }) { model.sayRemoved("Card removed") } }
                    }
                }
            }
        }
    }
}
private struct CardLine: View {
    let card: Card, today: Day
    @Environment(\.skin) private var skin
    private var state: String {
        if card.isPaused { return "paused" }
        let m = card.memory
        if m.allSatisfy({ $0.phase == .new }) { return "new" }
        if m.contains(where: { $0.phase == .learning || $0.phase == .relearning }) { return "being learned" }
        guard let d = m.compactMap(\.due).min() else { return "new" }
        return d <= today ? "due" : d.number == today.number + 1 ? "tomorrow" : d.year == today.year ? "\(d.day) \(Day.months[d.month - 1].prefix(3))" : d.short
    }
    var body: some View {
        HStack(spacing: 12) {
            Text(verbatim: card.title.replacingOccurrences(of: "\n", with: " ")).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: (card.kind == .gap ? Gap.answer(card.front) : card.back.isEmpty ? "(a picture)" : card.back).replacingOccurrences(of: "\n", with: " ")).lineLimit(1).foregroundStyle(skin.soft).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
            ModelMark(origin: card.origin)
            if card.isHard { Image(systemName: "exclamationmark.circle").font(.system(size: 11)).foregroundStyle(skin.alarm).help("Hard card").accessibilityLabel("Hard card") }
            }
            .frame(width: 34, alignment: .trailing)
            Text(verbatim: state).font(.system(size: 12)).foregroundStyle(skin.soft).lineLimit(1).frame(width: 92, alignment: .trailing)
        }
        .font(.system(size: 13.5)).frame(minHeight: 26).accessibilityElement(children: .combine)
    }
}
private struct ModelMark: View {
    let origin: Origin
    @Environment(\.skin) private var skin
    var body: some View { if origin == .model { Image(systemName: "sparkles").font(.system(size: 11)).foregroundStyle(skin.alarm).help("Written by Apple's model").accessibilityLabel("Written by Apple's model") } }
}
private struct LessonsTab: View {
    let model: TutorModel, course: Course
    var body: some View {
        let all = model.document.lessons.filter { $0.course == course.id }
        Column {
            Pane {
                Button("New Lesson…") { model.sheet = .lesson(Lesson(course: course.id, title: "", text: ""), draft: nil) }.modifier(PaneButton())
                if all.isEmpty { Note("No lessons yet. A lesson is a short text of your own, or one that was suggested from a passage.") }
                ForEach(all) { l in
                    Row(name: "“\(l.title.prefix(40))”", edit: { model.sheet = .lesson(l, draft: nil) }, delete: { if model.attempt("Remove Lesson", { $0.removeLesson(l.id) }) { model.sayRemoved("Lesson removed") } }) {
                        Button { model.sheet = .read(l.id) } label: { HStack { Text(verbatim: l.title).lineLimit(1); ModelMark(origin: l.origin); Spacer(minLength: 8); Text("Read").fontWeight(.medium).underline() }.contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel("Read “\(l.title)”" + (l.origin == .model ? ", written by Apple's model" : ""))
                    }
                }
            }
        }
    }
}
private struct QuestionsTab: View {
    let model: TutorModel, course: Course
    static func name(_ k: Question.Kind) -> String { switch k { case .choice: "Choice"; case .gap: "Gap"; case .typed: "Typed answer"; case .match: "Matching"; case .order: "Right order" } }
    var body: some View {
        let all = model.document.questions.filter { $0.course == course.id }
        Column {
            Pane {
                Button("New Question…") { model.sheet = .question(Question(course: course.id, kind: .choice, prompt: ""), draft: nil) }.modifier(PaneButton())
                Note("Quizzes use these questions, and make others from your cards.")
                Longer(all: Array(all), step: 60) { q in
                    Row(name: "“\(q.prompt.prefix(40))”", edit: { model.sheet = .question(q, draft: nil) }, delete: { if model.attempt("Remove Question", { $0.removeQuestion(q.id) }) { model.sayRemoved("Question removed") } }) { Text(verbatim: q.prompt.replacingOccurrences(of: "\n", with: " ")).lineLimit(1); ModelMark(origin: q.origin); Spacer(minLength: 8); Note(Self.name(q.kind)).fixedSize() }
                }
            }
        }
    }
}
