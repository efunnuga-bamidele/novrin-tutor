import NovrinUI
import SwiftUI
import TutorCore

struct QuizPage: View {
    let model: TutorModel
    var body: some View { if let r = model.run { if r.isDone { DoneView(model: model, run: r) } else { ItemView(model: model, run: r) } } else { SetupView(model: model) } }
}
private struct SetupView: View {
    let model: TutorModel
    @State private var course: ID = 0
    @State private var count = 10
    @State private var minutes = 10
    @State private var kinds = Set(Question.Kind.allCases)
    private static let names: [(Question.Kind, String)] = [(.choice, "Choice"), (.typed, "Typed answers"), (.gap, "Gaps"), (.match, "Matching"), (.order, "Right order")]
    private func start(_ minutes: Int?) {
        let d = model.document, c = course == 0 ? nil : course, n = count, k = kinds, seed = UInt64.random(in: .min ... .max)
        Task {
            await model.busy {
                guard let q = try? await apart({ Quiz.make(d, course: c, count: n, kinds: k, seed: seed) }) else { return }
                guard !q.items.isEmpty else { return model.say("There is nothing to ask yet. Make some cards or questions first.") }
                model.run = QuizRun(q, course: c, minutes: minutes, model: model)
            }
        }
    }
    var body: some View {
        let d = model.document
        Scroll(title: "Quiz", note: "From your own questions, and from your cards. A quiz does not change when a card comes back.") {
            Pane {
                SettingLine(title: "Course") { Choice("Course", [(0, "All courses")] + d.courses.map { ($0.id, $0.name) }, course) { course = $0 }.frame(maxWidth: 260) }
                SettingLine(title: "Questions") { Choice("Questions", [5, 10, 20, 30, 50].map { ($0, "\($0)") }, count) { count = $0 }.fixedSize() }
                Flow(gap: 16) { ForEach(Self.names, id: \.0) { k, n in Toggle(n, isOn: Binding { kinds.contains(k) } set: { if $0 { kinds.insert(k) } else if kinds.count > 1 { kinds.remove(k) } }).toggleStyle(.checkbox).font(.system(size: 13)) } }
            }
            Pane(title: "Quiz") { SettingLine(title: "One after the other", note: "After each answer you see what is right, why, and where it stands.") { Button("Start the Quiz") { start(nil) }.buttonStyle(MainButton()).disabled(model.isBusy) } }
            Pane(title: "Practice test") {
                SettingLine(title: "With a time limit", note: "Go back and forth as you like. Everything is judged at the end.") { HStack(spacing: 10) { Choice("Minutes", [5, 10, 15, 20, 30, 45, 60, 90].map { ($0, "\($0) minutes") }, minutes) { minutes = $0 }.fixedSize(); Button("Start the Test") { start(minutes) }.buttonStyle(MainButton()).disabled(model.isBusy) } }
            }
        }
        .onAppear { if d.courses[id: course] == nil { course = 0 } }
    }
}
private struct ItemView: View {
    let model: TutorModel
    @Bindable var run: QuizRun
    @State private var isSure = false
    @FocusState private var isTyping: Bool
    @Environment(\.skin) private var skin
    var body: some View {
        let i = run.item
        GeometryReader { g in
            let width = max(200, min(760, g.size.width - 56))
            ScrollView {
                VStack(spacing: 14) {
                    HStack(spacing: 12) {
                        Text(verbatim: "Question \(run.at + 1) of \(run.quiz.items.count)").font(.system(size: 14, weight: .medium)).monospacedDigit()
                        if run.isTest { TimeLeft(watch: run.watch) }
                        Spacer(minLength: 0)
                        if run.isTest { Button("Hand In…") { isSure = true }.buttonStyle(.chip) } else { Button("End") { if run.quiz.judged > 0 { run.finish() } else { run.stop(); model.run = nil } }.buttonStyle(.chip) }
                    }
                    .foregroundStyle(.white).padding(.top, 6)
                    Pane {
                        CardPicture(model: model, id: i.picture, name: "Picture of the question")
                        Text(verbatim: i.prompt).font(.system(size: 20)).lineSpacing(4).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        Reply(run: run, isTyping: $isTyping)
                        if let v = run.verdict {
                            VerdictLine(model: model, run: run, n: run.at, verdict: v)
                            Button(run.at + 1 == run.quiz.items.count ? "See the Result" : "Next") { run.step(1) }.buttonStyle(MainButton())
                        } else if run.isTest {
                            HStack(spacing: 8) { Button("Back") { run.step(-1) }.disabled(run.at == 0); Button("Next") { run.step(1) }.disabled(run.at + 1 == run.quiz.items.count); Spacer(minLength: 0); Note("\(run.answered) answered") }.modifier(PaneButton())
                        } else { HStack(spacing: 8) { if i.kind != .choice { Button("Check") { run.answer() }.buttonStyle(MainButton()).disabled(!run.canAnswer) }; Button("I Do Not Know") { run.giveUp() }.modifier(PaneButton()) } }
                    }
                    if run.verdict != nil { Why(model: model, item: i) }
                }
                .frame(width: width).padding(.bottom, 28).padding(.leading, max(28, (g.size.width - width) / 2)).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onChange(of: run.at, initial: true) { isTyping = i.kind == .typed || i.kind == .gap }
        .alert("Hand in the test?", isPresented: $isSure) { Button("Hand In") { run.finish() }; Button("Go On", role: .cancel) {} } message: { Text(verbatim: "\(run.answered) of \(run.quiz.items.count) questions are answered.") }
    }
}
/// Its own view, so that only it is drawn anew each second.
private struct TimeLeft: View {
    let watch: Stopwatch
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let s = watch.left() ?? 0
            Text(verbatim: s >= 60 ? "\((s + 59) / 60) min left" : "\(s) s left").font(.system(size: 13)).monospacedDigit().opacity(0.85)
        }
    }
}
private struct Reply: View {
    @Bindable var run: QuizRun
    var isTyping: FocusState<Bool>.Binding
    @Environment(\.skin) private var skin
    var body: some View {
        let i = run.item, isJudged = run.verdict != nil
        switch i.kind {
        case .choice:
            let chosen: Int? = if case .choice(let n) = run.quiz.replies[run.at] { n } else { nil }
            VStack(spacing: 8) {
                ForEach(i.choices.indices, id: \.self) { n in
                    let isRight = isJudged && n == i.choice, isBad = isJudged && n == chosen && n != i.choice
                    Button { run.choose(n) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(verbatim: "\(n + 1)").font(.system(size: 12, weight: .semibold)).foregroundStyle(skin.soft).monospacedDigit()
                            Text(verbatim: i.choices[n]).font(.system(size: 15)).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            if isRight { Image(systemName: "checkmark").foregroundStyle(skin.good) } else if isBad { Image(systemName: "xmark").foregroundStyle(skin.alarm) }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading).background(skin.ink.opacity(n == chosen ? 0.13 : 0.05), in: .rect(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isRight ? skin.good : isBad ? skin.alarm : skin.ink.opacity(n == chosen ? 0.5 : 0.18), lineWidth: isRight || isBad ? 1.6 : 1)).contentShape(.rect)
                    }
                    .buttonStyle(.plain).allowsHitTesting(!isJudged).accessibilityLabel(i.choices[n] + (isRight ? ", right" : isBad ? ", your answer, wrong" : "")).accessibilityAddTraits(n == chosen ? .isSelected : [])
                }
            }
        case .typed, .gap:
            TextField("Your answer", text: $run.text, prompt: Text(i.kind == .gap ? "What is missing?" : "Your answer")).focused(isTyping).modifier(FieldBox(isFocused: isTyping.wrappedValue)).accessibilityLabel("Your answer").disabled(isJudged).frame(maxWidth: 480)
        case .match:
            VStack(alignment: .leading, spacing: 8) {
                ForEach(i.left.indices, id: \.self) { n in
                    HStack(spacing: 12) {
                        Text(verbatim: i.left[n]).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        Choice("Partner of \(i.left[n])", [(-1, "Choose…")] + i.partners.enumerated().map { ($0, String($1.prefix(90))) }, run.match.indices.contains(n) ? run.match[n] ?? -1 : -1) { v in
                            // Each partner only once
                            for k in run.match.indices where run.match[k] == v { run.match[k] = nil }
                            run.match[n] = v < 0 ? nil : v
                        }
                        .frame(width: 300).disabled(isJudged)
                        if isJudged, run.match.indices.contains(n) { Image(systemName: run.match[n] == i.matching[n] ? "checkmark" : "xmark").foregroundStyle(run.match[n] == i.matching[n] ? skin.good : skin.alarm).accessibilityLabel(run.match[n] == i.matching[n] ? "right" : "wrong") }
                    }
                }
            }
        case .order:
            VStack(spacing: 6) {
                ForEach(Array(run.order.enumerated()), id: \.element) { place, k in
                    HStack(spacing: 8) {
                        Text(verbatim: "\(place + 1).").font(.system(size: 13, weight: .semibold)).foregroundStyle(skin.soft).monospacedDigit().frame(width: 24, alignment: .trailing)
                        Text(verbatim: i.mixed[k]).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        if !isJudged {
                            IconButton("Move “\(i.mixed[k].prefix(40))” up", "chevron.up") { run.move(place, by: -1) }.disabled(place == 0)
                            IconButton("Move “\(i.mixed[k].prefix(40))” down", "chevron.down") { run.move(place, by: 1) }.disabled(place + 1 == run.order.count)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5).background(skin.ink.opacity(0.05), in: .rect(cornerRadius: 8))
                }
            }
        }
    }
}
/// What the app thinks, and the user's right to know better.
private struct VerdictLine: View {
    let model: TutorModel, run: QuizRun, n: Int, verdict: Quiz.Verdict
    @Environment(\.skin) private var skin
    var body: some View {
        let i = run.quiz.items[n], isRight = verdict.isRight
        VStack(alignment: .leading, spacing: 6) {
            switch verdict {
            case .right: head("Right", "checkmark.circle.fill", skin.good)
            case .slip(let s): head("Right, with a slip", "checkmark.circle", skin.good); Note(s)
            case .close(let s): head("Close: you decide", "questionmark.circle.fill", skin.alarm); Note(s)
            case .wrong: head("Not right", "xmark.circle.fill", skin.alarm)
            case .missed: head("No answer", "circle.dashed", skin.soft)
            case .decided(let r): head(r ? "Right, as you decided" : "Not right, as you decided", r ? "checkmark.circle" : "xmark.circle", r ? skin.good : skin.alarm)
            }
            if isRight != true || (i.kind != .choice && verdict != .right) { TextBlock(name: "Right answer", text: i.solution) }
            HStack(spacing: 8) {
                if verdict != .missed, isRight != true { Button("Count as Right") { run.decide(n, true) }.accessibilityLabel("Count question \(n + 1) as right") }
                if isRight != false { Button("Count as Wrong") { run.decide(n, false) }.accessibilityLabel("Count question \(n + 1) as wrong") }
            }
            .modifier(PaneButton())
        }
    }
    private func head(_ s: String, _ icon: String, _ c: Color) -> some View { Label(s, systemImage: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(c) }
}
private struct Why: View {
    let model: TutorModel, item: Quiz.Item
    var body: some View {
        if !item.explanation.isEmpty || item.passage != nil || item.origin == .model || model.canWrite {
            Pane(title: "Why") {
                if !item.explanation.isEmpty { Text(verbatim: item.explanation).font(.system(size: 14)).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                OriginLine(origin: item.origin, isChanged: item.isChanged)
                SourceBox(model: model, passage: item.passage)
                ExplainBox(model: model, passage: item.passage, asked: item.prompt, right: item.solution)
            }
        }
    }
}
private struct DoneView: View {
    let model: TutorModel, run: QuizRun
    @Environment(\.skin) private var skin
    private func reply(_ n: Int) -> String {
        let i = run.quiz.items[n]
        switch run.quiz.replies[n] {
        case .choice(let k): return i.choices[k]
        case .text(let s): return s
        case .match(let m): return i.left.indices.map { "\(i.left[$0]) – \(m[$0].map { i.partners[$0] } ?? "…")" }.joined(separator: "\n")
        case .order(let o): return o.enumerated().map { "\($0 + 1). \(i.mixed[$1])" }.joined(separator: "\n")
        case nil: return "–"
        }
    }
    var body: some View {
        let q = run.quiz, asked = q.items.indices.filter { q.verdicts[$0] != nil }
        Scroll(title: run.isTest ? "Your Test" : "Your Quiz") {
            Pane {
                HStack(spacing: 28) { Figure(n: q.rightCount, name: "right"); Figure(n: asked.count - q.rightCount - q.openCount - q.missedCount, name: "not right"); if q.openCount > 0 { Figure(n: q.openCount, name: "for you to decide") }; if q.missedCount > 0 { Figure(n: q.missedCount, name: "without an answer") }; Spacer(minLength: 0); Button("Close") { model.run = nil }.buttonStyle(MainButton()) }
                Note("\(Words.count(asked.count, "question")) in \(run.seconds < 60 ? Words.count(run.seconds, "second") : Words.count((run.seconds + 30) / 60, "minute"))." + (q.openCount > 0 ? " Close answers count when you have decided them below." : ""))
            }
            ForEach(asked, id: \.self) { n in
                Pane(title: "Question \(n + 1)") {
                    Text(verbatim: q.items[n].prompt).font(.system(size: 15, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                    if q.verdicts[n] != .missed { TextBlock(name: "Your answer", text: reply(n)) }
                    VerdictLine(model: model, run: run, n: n, verdict: q.verdicts[n]!)
                    if !q.items[n].explanation.isEmpty { Note(q.items[n].explanation) }
                    OriginLine(origin: q.items[n].origin, isChanged: q.items[n].isChanged)
                    SourceBox(model: model, passage: q.items[n].passage, isOpen: q.verdicts[n]?.isRight != true)
                }
            }
        }
    }
}
