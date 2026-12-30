import NovrinUI
import SwiftUI
import TutorCore

struct SettingsPage: View {
    let model: TutorModel, files: Files
    private var s: Settings { model.document.settings }
    private func set(_ title: String, _ body: (inout Settings) -> Void) { model.attempt(title) { body(&$0.settings) } }
    private func numbers(_ all: [Int], _ now: Int) -> [(Int, String)] { (all.contains(now) ? all : (all + [now]).sorted()).map { ($0, "\($0)") } }
    var body: some View {
        Scroll(title: "Settings") {
            Pane(title: "Each day") {
                SettingLine(title: "New cards", note: "Each new card comes back about ten times in the next months. 10 a day is a good beginning.") { Choice("New cards", numbers([0, 5, 10, 15, 20, 30, 50, 100], s.newPerDay), s.newPerDay) { x in set("Change New Cards") { $0.newPerDay = x } }.fixedSize() }
                SettingLine(title: "Cards to repeat, at most", note: "What is beyond waits for the next day.") { Choice("Cards to repeat, at most", numbers([20, 50, 100, 200, 500, 9_999], s.duePerDay), s.duePerDay) { x in set("Change Limit") { $0.duePerDay = x } }.fixedSize() }
                SettingLine(title: "How much you want to know", note: "A card comes back when this much would still be known. A higher number means more work. It counts from the next answer to each card.") { Choice("How much you want to know", [80, 85, 90, 95].map { ($0, "\($0) %") } + ([80, 85, 90, 95].contains(s.wanted) ? [] : [(s.wanted, "\(s.wanted) %")]), s.wanted) { x in set("Change Aim") { $0.wanted = x } }.fixedSize() }
                Note("A day begins at 4 in the morning. The method is FSRS-6, which is open and published.")
            }
            Pane(title: "Suggestions by Apple's model") {
                Hint(text: model.canWrite ? "Ready. The model works on this Mac; nothing is sent anywhere." : model.writerState.words ?? "", isBad: false)
                Note("What it writes can be wrong, also when it sounds right. The app does not check it: it only warns when a number or most words do not stand in the passage. No warning does not mean that it is right.")
            }
            Pane(title: "Safe copy") {
                Note("Everything is on this Mac, in one file of this app. A safe copy is one file with all of it: cards, pictures, and what you have learned. Keep one on another disk. It is not encrypted.")
                Flow { Button("Save a Safe Copy…") { files.saveCopy() }; Button("Bring Back…") { files.pickCopy() }; Button("Show the File in Finder") { files.show(model.keeper.file) } }.modifier(PaneButton()).disabled(model.isBusy)
            }
            Pane(title: "Earlier versions") {
                Note(model.copies.isEmpty ? "None yet. The app makes them by itself while you work." : "The app makes them by itself, at most one an hour, and keeps the newest and one for each of the latest days.")
                CopyList(model: model, button: "Bring Back…") { c in Task { do { try await model.ask(toRestore: c.url, name: "the version of \(CopyList.words(c))") } catch { model.messages.append("This version cannot be opened: \(error.localizedDescription)") } } }
            }
            Pane(title: "What this app does not do") { Note("It has no internet connection, no account and no reminders. It does not read scanned pages yet. Lists for other programs do not hold pictures or what you have learned; the safe copy does.") }
        }
        .onAppear { model.lookForCopies(); model.lookForWriter() }
    }
}
