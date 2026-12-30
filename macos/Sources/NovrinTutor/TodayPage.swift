import NovrinUI
import SwiftUI
import TutorCore

struct TodayPage: View {
    let model: TutorModel, files: Files
    var body: some View { if model.isLearning { LearnView(model: model) } else if model.document.courses.isEmpty { BeginPage(model: model) } else { Overview(model: model) } }
}
/// Nothing is there yet.
private struct BeginPage: View {
    let model: TutorModel
    var body: some View {
        Scroll(title: "Tutor", note: "Lessons, flashcards and quizzes from your own material, on this Mac.") {
            Pane(title: "To begin") {
                SettingLine(title: "1. Make a course", note: "One for each subject. It holds the material and the cards.") { Button("New Course…") { model.sheet = .course(Course(name: "")) }.buttonStyle(MainButton()) }
                SettingLine(title: "2. Put material in", note: "Text, Markdown, Word, PDF or EPUB, or type it. The files are only read.") { EmptyView() }
                SettingLine(title: "3. Make cards", note: "By hand, by simple patterns, or as suggestions of Apple's model. You look at every suggestion first.") { EmptyView() }
                SettingLine(title: "4. Learn a little every day", note: "Each card comes back when you are about to forget it.") { EmptyView() }
            }
            Pane { Note("Everything stays on this Mac. The app has no internet connection and sends nothing.") }
        }
    }
}
private struct Overview: View {
    let model: TutorModel
    @Environment(\.skin) private var skin
    var body: some View {
        let p = model.plan, d = model.document
        Scroll(title: "Today", note: model.today.withWeekday) {
            Pane {
                HStack(alignment: .center, spacing: 24) {
                    Figure(n: p.due.count, name: "to repeat"); Figure(n: p.fresh.count, name: "new"); Figure(n: p.steps.count + p.waiting.count, name: "being learned")
                    Spacer(minLength: 0)
                    if d.courses.count > 1 { Choice("Course", [(0, "All courses")] + d.courses.map { ($0.id, $0.name) }, model.learnCourse ?? 0) { model.learnCourse = $0 == 0 ? nil : $0 }.frame(maxWidth: 220) }
                    Button("Learn") { model.learn(model.learnCourse) }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(p.left == 0 && p.waiting.isEmpty)
                }
                if p.isDone { Note(d.cards.isEmpty ? "There are no cards yet. Make some under Courses." : p.waiting.isEmpty ? (p.answered > 0 ? "All done for today: \(Words.count(p.answered, "answer")). The next cards come on another day." : "Nothing is due today.") : "\(Words.count(p.waiting.count, "card")) will come back in a few minutes.") } else if p.answered > 0 { Note("\(Words.count(p.answered, "answer")) so far today.") }
                if p.dueBeyond > 0 { SettingLine(title: "\(Words.count(p.dueBeyond, "more card is due", "more cards are due"))", note: "Beyond your limit for a day. They wait, the ones you would forget first come first, and nothing is lost.") { Button("Add Them") { model.moreDue() }.modifier(PaneButton()) } }
                if p.freshBeyond > 0 { SettingLine(title: "\(Words.count(p.freshBeyond, "more new card"))", note: "They come on the next days. New cards of today come back often in the next weeks.") { Button(p.freshBeyond > 10 ? "Add 10" : "Add Them") { model.moreNew() }.modifier(PaneButton()) } }
            }
            if !d.drafts.isEmpty {
                Pane(title: "Suggestions wait for you") {
                    ForEach(d.courses.filter { c in d.drafts.contains { $0.course == c.id } }) { c in
                        SettingLine(title: c.name, note: "\(Words.count(d.drafts.count { $0.course == c.id }, "draft")), not asked before you have taken them") { Button("Look at Them") { model.courseID = c.id; model.tab = .drafts; model.section = .courses }.modifier(PaneButton()).accessibilityLabel("Look at the drafts of \(c.name)") }
                    }
                }
            }
            HardCards(model: model, course: model.learnCourse)
        }
    }
}
struct Figure: View {
    let n: Int, name: String
    @Environment(\.skin) private var skin
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { Text(verbatim: n.formatted(.number.locale(Locale(identifier: "en_US")))).font(.system(size: 34, weight: .light)).monospacedDigit(); Text(name).font(.system(size: 12.5)).foregroundStyle(skin.soft) }.fixedSize().accessibilityElement(children: .combine)
    }
}
/// Often forgotten: advice, not a punishment.
struct HardCards: View {
    let model: TutorModel, course: ID?
    var body: some View {
        let hard = model.document.cards.filter { $0.isHard && !$0.isPaused && (course == nil || $0.course == course) }
        if !hard.isEmpty {
            Pane(title: "Hard cards") {
                Note("Forgotten \(Card.hardAfter) times or more. Often the card is the problem: ask for less, split it in two, or add an example or a picture.")
                Longer(all: hard, step: 5) { c in Row(name: "“\(c.title.prefix(40))”", edit: { model.sheet = .card(c, draft: nil) }) { Text(verbatim: c.title).lineLimit(1); Spacer(minLength: 8); Note("forgotten \(Words.count(c.lapses, "time"))").fixedSize() } }
            }
        }
    }
}

// MARK: Learning

private struct LearnView: View {
    let model: TutorModel
    var body: some View {
        GeometryReader { g in
            let width = max(200, min(760, g.size.width - 56))
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 12) {
                        Text(verbatim: "\(Words.count(model.plan.left, "card")) left" + (model.plan.waiting.isEmpty ? "" : ", \(model.plan.waiting.count) coming back")).font(.system(size: 14, weight: .medium)).monospacedDigit()
                        Spacer(minLength: 0)
                        Button("End") { model.stopLearning() }.buttonStyle(.chip).keyboardShortcut(.cancelAction)
                    }
                    .foregroundStyle(.white).padding(.top, 6)
                    if let s = model.side, let c = model.card { Asked(model: model, card: c, side: s.side) } else { Rest(model: model) }
                }
                .frame(width: width).padding(.bottom, 28).padding(.leading, max(28, (g.size.width - width) / 2)).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
/// Nothing to ask just now.
private struct Rest: View {
    let model: TutorModel
    var body: some View {
        Pane {
            if let w = model.plan.waiting.first {
                Text("A short rest").font(.system(size: 20)).accessibilityAddTraits(.isHeader)
                Note("\(Words.count(model.plan.waiting.count, "card comes", "cards come")) back soon, the next one in about \(Words.count(max(1, (w.at - model.moment + 59) / 60), "minute")). It appears here by itself.")
                Button("Show Now") { model.showWaiting() }.modifier(PaneButton())
            } else {
                Text("Done for today").font(.system(size: 20)).accessibilityAddTraits(.isHeader)
                Note("\(Words.count(model.plan.answered, "answer")) today. The cards come back when it is time.")
                Button("Close") { model.stopLearning() }.buttonStyle(MainButton())
            }
        }
    }
}
private struct Asked: View {
    let model: TutorModel, card: Card, side: Int
    @Environment(\.skin) private var skin
    var body: some View {
        let ask = card.ask(side), reply = card.reply(side)
        Pane(title: model.document.courses[id: card.course]?.name) {
            CardPicture(model: model, id: ask.picture, name: "Picture of the question")
            if !ask.text.isEmpty { Text(verbatim: model.isShown && card.kind == .gap ? Gap.filled(card.front) : ask.text).font(.system(size: 22)).lineSpacing(4).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            if model.isShown {
                Rectangle().fill(skin.faint).frame(height: 1)
                CardPicture(model: model, id: reply.picture, name: "Picture of the answer")
                if !reply.text.isEmpty { Text(verbatim: reply.text).font(.system(size: 20, weight: .medium)).lineSpacing(4).foregroundStyle(skin.isLight ? Color(hex: 0x4A22B8) : Color(hex: 0xE3D6FF)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).accessibilityLabel("Answer: \(reply.text)") }
                if card.kind == .gap, !card.back.isEmpty { Text(verbatim: card.back).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true) }
                OriginLine(origin: card.origin, isChanged: card.isChanged)
                Grades(model: model)
            } else {
                Button("Show the Answer") { model.show() }.buttonStyle(MainButton()).padding(.top, 6).help("Space")
                Note("Say it to yourself first. Then press space.")
            }
        }
        if model.isShown {
            if card.passage != nil || model.canWrite {
                Pane(title: "Where it comes from") {
                    SourceBox(model: model, passage: card.passage)
                    ExplainBox(model: model, passage: card.passage, asked: ask.text, right: reply.text)
                }
            }
        }
        HStack(spacing: 8) {
            Button("Until Tomorrow") { model.putAway() }.help("Put this card away until tomorrow (B)")
            Button("Pause") { model.pauseCard() }.help("Do not ask it until you say so (P)")
            Button("Change…") { model.sheet = .card(card, draft: nil) }.help("Change this card (E)")
            Spacer(minLength: 0)
        }
        .buttonStyle(.chip)
    }
}
private struct Grades: View {
    let model: TutorModel
    @Environment(\.skin) private var skin
    private static let names: [(Grade, String)] = [(.again, "Forgot"), (.hard, "Hard"), (.good, "Good"), (.easy, "Easy")]
    var body: some View {
        HStack(spacing: 8) {
            ForEach(Self.names, id: \.0) { g, name in
                Button { model.answer(g) } label: {
                    VStack(spacing: 2) { Text(name).font(.system(size: 14, weight: .semibold)); Text(verbatim: model.outcome(g)).font(.system(size: 11.5)).foregroundStyle(skin.soft) }
                        .frame(maxWidth: .infinity, minHeight: 46).contentShape(.rect)
                        .background(skin.ink.opacity(g == .good ? 0.12 : 0.05), in: .rect(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(skin.ink.opacity(g == .good ? 0.45 : 0.2)))
                }
                .buttonStyle(.plain).help("Key \(g.rawValue)" + (g == .good ? " or space" : "")).accessibilityLabel("\(name), comes back in \(model.outcome(g))")
            }
        }
        .padding(.top, 4)
    }
}
