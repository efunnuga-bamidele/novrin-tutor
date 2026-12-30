#if DEBUG
import AppKit
import NovrinKit
import TutorCore

/// `NOVRIN_DEMO=1`, a picture or the self-test: invented data in a folder of its own. Nothing real is shown or touched.
@MainActor enum Demo {
    private static let e = ProcessInfo.processInfo.environment
    static let folder: AppFolder? = {
        if let own = SelfTest.folder { return AppFolder(url: own.appendingPathComponent("data", isDirectory: true)) }
        guard e["NOVRIN_DEMO"] != nil || e["NOVRIN_SNAPSHOT"] != nil else { return nil }
        return AppFolder(url: FileManager.default.temporaryDirectory.appendingPathComponent("novrin-tutor-demo-\(getpid())", isDirectory: true))
    }()
    /// Only ever the folder made above.
    static func cleanUp() { if SelfTest.folder == nil, let f = folder?.url, f.lastPathComponent.hasPrefix("novrin-tutor-demo-") { try? FileManager.default.removeItem(at: f) } }
    static let today = Day(2026, 12, 30)!, noon = 1_798_628_400
    /// Seconds that have passed for the app, on top of the real ones.
    static var later = 0
    private static let began = Date()
    static let world = World(now: { Date(timeIntervalSince1970: Double(noon + later) + Date().timeIntervalSince(began)) }, zone: { .gmt })
    static let writer: any Writer = DemoWriter(state: e["NOVRIN_SCENE"] == "nomodel" ? .switchedOff : .ready)
    static func fill(_ own: AppFolder) {
        let scene = e["NOVRIN_SCENE"] ?? "", k = Keeper(folder: own.url)
        try! own.create()
        guard !FileManager.default.fileExists(atPath: k.file.path), scene != "first" else { return }
        _ = k.load()
        let d = e["NOVRIN_BIG"] != nil ? Sample.large(20_000, day: today, at: noon) : Sample.document(day: today, at: noon)
        try! k.save(d, revision: 1)
        if ["damaged", "settings"].contains(scene) { try! k.keep(); try! k.keep() }
        if scene == "damaged" { try! Data("rubbish".utf8).write(to: k.file) }
    }
}

/// `NOVRIN_SNAPSHOT=out.png` draws the window with invented data into a file and quits, without showing it.
/// `NOVRIN_SCENE` names the page, `NOVRIN_SIZE` is `1200x740` or `smallest`, `NOVRIN_LOOK` is `light` or `dark`, `NOVRIN_SCROLL` how far down.
@MainActor enum Snapshot {
    static func runIfAsked(_ app: AppDelegate) -> Bool {
        let e = ProcessInfo.processInfo.environment
        guard let path = e["NOVRIN_SNAPSHOT"] else { return false }
        Task {
            let m = app.model, w = app.window
            w.setFrameAutosaveName("")
            let size: [Double] = e["NOVRIN_SIZE"] == "smallest" ? [940, 620] : (e["NOVRIN_SIZE"] ?? "1200x780").split(separator: "x").compactMap { Double($0) }
            w.setContentSize(NSSize(width: size[0], height: size[1]))
            w.alphaValue = 0
            w.ignoresMouseEvents = true
            w.orderFrontRegardless()
            try? await Task.sleep(for: .seconds(0.4))
            let scene = e["NOVRIN_SCENE"] ?? "today", d = m.document
            if let s = Section(rawValue: scene) { m.section = s }
            @MainActor func tab(_ t: TutorModel.Tab, _ x: TutorModel.Sheet? = nil) { m.section = .courses; m.tab = t; m.sheet = x }
            @MainActor func quiz(_ k: Question.Kind, minutes: Int? = nil) -> QuizRun { m.section = .quiz; let r = QuizRun(Quiz.make(d, course: d.courses[0].id, count: 6, kinds: minutes == nil ? [k] : Set(Question.Kind.allCases), seed: 5), course: d.courses[0].id, minutes: minutes, model: m); m.run = r; return r }
            switch scene {
            case "learn": m.learn(d.courses[0].id)
            case "answer", "explain": m.learn(d.courses[0].id); m.show(); if scene == "explain", let c = m.card { m.explain(.example, passage: c.passage, asked: c.front, right: c.back); try? await Task.sleep(for: .seconds(0.5)) }
            case "rest": m.learn(d.courses[0].id); while m.side != nil { m.show(); m.answer(m.plan.fresh.isEmpty ? .good : .again) }
            case "material", "nomodel": tab(.material)
            case "drafts": tab(.drafts)
            case "cards": tab(.cards)
            case "lessons": tab(.lessons)
            case "questions": tab(.questions)
            case "card": tab(.cards, .card(d.cards[1], draft: nil))
            case "newcard": tab(.cards, .card(Card(course: d.courses[0].id, front: "", back: ""), draft: nil))
            case "draftcard": tab(.drafts, d.drafts.compactMap { if case .card(let c) = $0.thing, $0.origin == .model { TutorModel.Sheet.card(c, draft: $0.id) } else { nil } }.first)
            case "typed": tab(.material, .typed)
            case "read": tab(.lessons, .read(d.lessons[0].id))
            case "question": tab(.questions, .question(d.questions[0], draft: nil))
            case "matchform": tab(.questions, .question(d.questions[3], draft: nil))
            case "list": m.section = .courses; m.sheet = .list(ListJob(file: "words.txt", list: try! Incoming(Data("Front;Back;Note\nel mercado;the market;a place\nla bolsa;the bag;\n;nothing;\n".utf8)), document: d, course: d.courses[1].id))
            case "remove": m.section = .courses; m.sheet = .ask(.init(title: "Remove “Plants”?", text: "Its material, 8 cards, lessons and questions go with it, and what is known about them. Your files are not touched. ⌘Z brings it back.", button: "Remove") {})
            case "choice": let r = quiz(.choice); r.choose((r.item.choice + 1) % r.item.choices.count)
            case "choiceopen": _ = quiz(.choice)
            case "typedquiz": let r = quiz(.typed); r.text = String(r.item.right[0].dropLast()) + "e"; r.answer()
            case "match": _ = quiz(.match)
            case "order": _ = quiz(.order)
            case "test": _ = quiz(.choice, minutes: 10)
            case "result": let r = quiz(.choice, minutes: 10); for _ in 0..<6 { if r.item.kind == .choice { r.choose(0) } else if r.item.kind == .typed { r.text = String(r.item.right[0].dropLast()) }; r.step(1) }; r.finish()
            case "job": tab(.material); m.suggest([.cards, .lesson], m.document.passages(of: m.document.materials[0].id)); try? await Task.sleep(for: .seconds(0.2))
            default: break
            }
            try? await Task.sleep(for: .seconds(scene == "job" ? 0.2 : 0.8))
            if let y = e["NOVRIN_SCROLL"].flatMap(Double.init) {
                @MainActor func all(_ v: NSView) -> [NSScrollView] { ((v as? NSScrollView).map { [$0] } ?? []) + v.subviews.flatMap(all) }
                if let s = all((w.attachedSheet ?? w).contentView!).last(where: { ($0.documentView?.frame.height ?? 0) > $0.frame.height + 40 }) { s.contentView.scroll(to: NSPoint(x: 0, y: y)); s.reflectScrolledClipView(s.contentView) }
                try? await Task.sleep(for: .seconds(0.4))
            }
            write(w.attachedSheet ?? w, to: path)
            Demo.cleanUp()
            exit(0)
        }
        return true
    }
    static func write(_ window: NSWindow, to path: String) {
        guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
#endif
