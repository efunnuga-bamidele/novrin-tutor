import NovrinUI
import SwiftUI
import TutorCore

struct ProgressPage: View {
    let model: TutorModel
    @State private var course: ID = 0
    @Environment(\.skin) private var skin
    var body: some View {
        let d = model.document, p = Progress(d, day: model.today, course: d.courses[id: course]?.id), results = d.results.filter { course == 0 || $0.course == course }.suffix(8).reversed()
        Scroll(title: "Progress", note: "What is known and what is coming. There is no score, and a day off costs nothing.") {
            Pane {
                HStack(spacing: 28) {
                    Figure(n: p.known, name: "known"); Figure(n: p.learning, name: "being learned"); Figure(n: p.fresh, name: "new"); if p.paused > 0 { Figure(n: p.paused, name: "paused") }
                    Spacer(minLength: 0)
                    if d.courses.count > 1 { Choice("Course", [(0, "All courses")] + d.courses.map { ($0.id, $0.name) }, d.courses[id: course]?.id ?? 0) { course = $0 }.frame(maxWidth: 220) }
                }
                Note("Counted are directions of cards: a card that is asked in both directions counts twice. “Known” means that you would probably still know it after three weeks without a look.")
            }
            Pane(title: "If you were asked now") {
                Note(p.seen == 0 ? "Nothing has been learned yet." : "You would know about \(Int(p.expected.rounded())) of the \(p.seen) that you have seen. This is an estimate of the method, not a measurement.")
                Note(p.asked < 20 ? "How it really went is shown here after 20 answers to cards that were due." : "What really happened: of \(p.asked) due cards in the last 30 days you knew \(p.remembered), \(p.remembered * 100 / p.asked) %. The aim you have set is \(d.settings.wanted) %.")
            }
            Pane(title: "What comes in the next 14 days") {
                let most = max(1, p.coming.max() ?? 1)
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(p.coming.indices, id: \.self) { n in
                        let day = model.today.adding(days: n)
                        VStack(spacing: 4) {
                            Text(verbatim: "\(p.coming[n])").font(.system(size: 11)).monospacedDigit().foregroundStyle(skin.soft)
                            RoundedRectangle(cornerRadius: 3).fill(skin.isLight ? Color(hex: 0x2E7D3E) : Color(hex: 0x8FDC7E)).frame(height: max(2, 90 * CGFloat(p.coming[n]) / CGFloat(most)))
                            Text(verbatim: n == 0 ? "today" : String(Day.weekdays[day.weekday - 1].prefix(3))).font(.system(size: 11)).foregroundStyle(skin.soft).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity).accessibilityElement(children: .ignore).accessibilityLabel("\(n == 0 ? "Today" : day.withWeekday): \(Words.count(p.coming[n], "card"))")
                    }
                }
                .frame(height: 130, alignment: .bottom)
                Note("With what is late counted on today. New cards are not in it.")
            }
            HardCards(model: model, course: d.courses[id: course]?.id)
            if !results.isEmpty {
                Pane(title: "Last quizzes") {
                    ForEach(Array(results)) { r in
                        HStack { Text(verbatim: r.day.short).monospacedDigit(); Text(verbatim: (r.isTest ? "Practice test" : "Quiz") + (r.course.flatMap { d.courses[id: $0]?.name }.map { ", \($0)" } ?? "")).foregroundStyle(skin.soft).lineLimit(1); Spacer(minLength: 8); Text(verbatim: "\(r.right) of \(r.count) right" + (r.open > 0 ? ", \(r.open) undecided" : "")).monospacedDigit() }.font(.system(size: 13)).accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}
