import AppKit
import NovrinKit
import NovrinUI
import SwiftUI
import TutorCore

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private static let call = Notification.Name("org.novrin.tutor.show")
    let model: TutorModel, files: Files
    private var appearance: NSKeyValueObservation?, keys: Any?
    private(set) lazy var window: NSWindow = {
        let w = AppWindow.make(title: "Novrin Tutor", minimum: NSSize(width: 940, height: 620), content: RootView(model: model, files: files))
        w.isRestorable = false
        w.delegate = self
        return w
    }()

    override init() {
        var folder = AppFolder(app: "Novrin Tutor"), world = World(), writer: any Writer = Writers.system()
        #if DEBUG
        // A debug build without a folder of its own never opens the real data
        if let own = Demo.folder { (folder, world, writer) = (own, Demo.world, Demo.writer); Demo.fill(own) } else if ProcessInfo.processInfo.environment["NOVRIN_DATA"]?.isEmpty != false { print("A debug build needs NOVRIN_DATA, NOVRIN_DEMO, NOVRIN_SNAPSHOT or NOVRIN_SELFTEST."); exit(2) }
        #endif
        // First the claim, then the file: another running app may still be saving
        let keeper = Keeper(folder: folder.url)
        var problem: String?
        do {
            if try !keeper.claim() {
                DistributedNotificationCenter.default().postNotificationName(Self.call, object: folder.url.path, userInfo: nil, deliverImmediately: true)
                exit(0)
            }
        } catch { problem = "The folder of the app cannot be used: \(error.localizedDescription)" }
        model = TutorModel(keeper: keeper, world: world, writer: writer)
        if let problem { model.messages.append(problem) }
        files = Files(model)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.mainMenu = menu()
        #if DEBUG
        if let look = ProcessInfo.processInfo.environment["NOVRIN_LOOK"] { NSApp.appearance = NSAppearance(named: look == "dark" ? .darkAqua : .aqua) }
        #endif
        appearance = NSApp.observe(\.effectiveAppearance, options: [.initial, .new]) { [model] app, _ in
            MainActor.assumeIsolated { model.isLight = app.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua }
        }
        let m = model
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let isUsed = MainActor.assumeIsolated { self?.take(e) ?? false }
            return isUsed ? nil : e
        }
        // Only the change of the day; what comes back in minutes has its own time
        let t = Timer(timeInterval: 30, repeats: true) { _ in MainActor.assumeIsolated { m.tick() } }
        t.tolerance = 10
        RunLoop.main.add(t, forMode: .common)
        for (c, n) in [(NotificationCenter.default, NSNotification.Name.NSSystemClockDidChange), (NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification)] { c.addObserver(forName: n, object: nil, queue: .main) { _ in MainActor.assumeIsolated { m.tick() } } }
        #if DEBUG
        if Snapshot.runIfAsked(self) || SelfTest.runIfAsked(self) { return }
        #endif
        DistributedNotificationCenter.default().addObserver(forName: Self.call, object: model.keeper.folder.path, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.window.makeKeyAndOrderFront(nil); self?.window.orderFrontRegardless(); NSApp.activate() } }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
    /// Keys of a card and of a quiz. Not while something is typed, but Return belongs to the question also then.
    func take(_ e: NSEvent) -> Bool {
        guard e.window === window, window.attachedSheet == nil, e.modifierFlags.intersection([.command, .control, .option]).isEmpty, let c = e.charactersIgnoringModifiers?.lowercased() else { return false }
        if let t = window.firstResponder as? NSTextView, t.isEditable, c != "\r" || t.hasMarkedText() { return false }
        return model.key(c, isRepeat: e.isARepeat)
    }
    func applicationDidBecomeActive(_ notification: Notification) { model.tick(); model.lookForWriter() }
    /// Quitting works while a question is open; nothing in it is done then.
    func windowWillBeginSheet(_ n: Notification) { Task { window.attachedSheet?.preventsApplicationTerminationWhenModal = false } }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if model.sheet?.isForm == true, model.isTouched {
            let a = NSAlert()
            (a.messageText, a.informativeText) = ("The form is not saved yet", "If you quit now, what you typed in it is lost.")
            for t in ["Do Not Quit", "Quit Without It"] { a.addButton(withTitle: t) }
            if a.runModal() == .alertFirstButtonReturn { window.makeKeyAndOrderFront(nil); return .terminateCancel }
        }
        if let r = model.run, !r.isDone, r.answered > 0 {
            let a = NSAlert()
            (a.messageText, a.informativeText) = (r.isTest ? "Your test is not handed in yet" : "Your quiz is not finished", "If you quit now, it is lost. Your cards stay as they are.")
            for t in ["Do Not Quit", "Quit Without It"] { a.addButton(withTitle: t) }
            if a.runModal() == .alertFirstButtonReturn { window.makeKeyAndOrderFront(nil); return .terminateCancel }
        }
        model.stopWriting()
        while !model.saveNow() {
            let a = NSAlert()
            (a.messageText, a.informativeText) = ("Your last changes are not saved", (model.saveProblem ?? "") + " If you quit now, they are lost.")
            for t in ["Try Again", "Do Not Quit", "Quit Anyway"] { a.addButton(withTitle: t) }
            switch a.runModal() {
            case .alertFirstButtonReturn: continue
            case .alertSecondButtonReturn: window.makeKeyAndOrderFront(nil); return .terminateCancel
            default: return .terminateNow
            }
        }
        return .terminateNow
    }
    func applicationWillTerminate(_ notification: Notification) {
        #if DEBUG
        Demo.cleanUp()
        #endif
    }

    private func menu() -> NSMenu {
        func holder(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let h = NSMenuItem(), m = NSMenu(title: title)
            items.forEach(m.addItem)
            h.submenu = m
            return h
        }
        let m = model, f = files
        /// Not behind a question, and not while nothing can be opened.
        func when(_ go: @escaping @MainActor () -> Void) -> @MainActor () -> Void { { if m.isOpen, m.sheet == nil { go() } } }
        /// Needs a course.
        func with(_ tab: TutorModel.Tab, _ go: @escaping @MainActor (ID) -> Void) -> @MainActor () -> Void { when { m.section = .courses; if let c = m.course { m.tab = tab; go(c.id) } else { m.say("Make a course first.") } } }
        let file = holder("File", [
            ActionItem("New Course…", key: "n", [.command, .shift], run: when { m.sheet = .course(Course(name: "")) }),
            ActionItem("Add Material…", key: "o", run: when { f.pickMaterial() }),
            ActionItem("Type Material…", key: "t", run: with(.material) { _ in m.sheet = .typed }), .separator(),
            ActionItem("Read a List of Cards…", key: "l", run: when { f.pickList() }),
            ActionItem("Save the Cards as CSV…", key: "e", run: with(.cards) { _ in f.saveCards(anki: false) }),
            ActionItem("Save the Cards for Anki…", key: "e", [.command, .shift], run: with(.cards) { _ in f.saveCards(anki: true) }), .separator(),
            ActionItem("Save a Safe Copy…", key: "s", run: when { f.saveCopy() }),
        ])
        let new = holder("New", [
            ActionItem("Card…", key: "n", run: with(.cards) { m.sheet = .card(Card(course: $0, front: "", back: ""), draft: nil) }),
            ActionItem("Lesson…", run: with(.lessons) { m.sheet = .lesson(Lesson(course: $0, title: "", text: ""), draft: nil) }),
            ActionItem("Question…", run: with(.questions) { m.sheet = .question(Question(course: $0, kind: .choice, prompt: ""), draft: nil) }),
        ])
        let learn = holder("Learn", [
            ActionItem("Learn Today’s Cards", key: "d", run: when { m.learn(m.learnCourse) }),
            ActionItem("Put Away Until Tomorrow", run: when { m.putAway() }),
            ActionItem("Pause This Card", run: when { m.pauseCard() }),
        ])
        let view = holder("View", Section.allCases.enumerated().map { n, s in ActionItem(s.title, key: s == .settings ? "," : "\(n + 1)") { if m.isOpen, m.sheet == nil { m.section = s } } })
        let main = MainMenu.make(app: "Novrin Tutor", extra: [file, new, learn, view])
        if let edit = main.items.compactMap(\.submenu).first(where: { $0.title == "Edit" }) { for i in edit.items.prefix(2) { (i.target, i.action) = (self, i.title == "Undo" ? #selector(undo) : #selector(redo)) } }
        return main
    }
    /// While something is typed the field takes back its own typing first.
    private var typing: UndoManager? { (NSApp.keyWindow?.firstResponder as? NSTextView)?.undoManager }
    @objc private func undo() { if let t = typing, t.canUndo { t.undo() } else if model.sheet == nil { model.undo() } }
    @objc private func redo() { if let t = typing, t.canRedo { t.redo() } else if model.sheet == nil { model.redo() } }
}

IconExport.runIfAsked(emblem: .app, palette: .violet)
let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApp.setActivationPolicy(.regular)
NSApp.run()
