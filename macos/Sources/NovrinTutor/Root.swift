import NovrinUI
import SwiftUI
import TutorCore

struct RootView: View {
    @Bindable var model: TutorModel
    let files: Files
    @State private var width = 1200.0
    private static let sections = Section.allCases.map { AppSection($0.rawValue, $0.title, emblem: $0.emblem, palette: $0.palette, atBottom: $0 == .settings) }
    var body: some View {
        Shell(Self.sections, current: Binding { model.section.rawValue } set: { model.section = Section(rawValue: $0) ?? .today }, compact: width < 1100) { id in
            VStack(spacing: 10) {
                if let p = model.saveProblem { Banner(text: p) }
                ForEach(Array(model.messages.suffix(3).enumerated()), id: \.offset) { _, text in Banner(text: text) { model.messages.removeAll { $0 == text } } }
                if let j = model.job { JobLine(model: model, job: j) }
                Group {
                    if let f = model.fault { FaultPage(model: model, fault: f, files: files) } else {
                        switch Section(rawValue: id) ?? .today {
                        case .today: TodayPage(model: model, files: files)
                        case .courses: CoursesPage(model: model, files: files)
                        case .quiz: QuizPage(model: model)
                        case .progress: ProgressPage(model: model)
                        case .settings: SettingsPage(model: model, files: files)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .overlay(alignment: .bottom) { ToastView(model: model) }
        .environment(model).environment(\.skin, model.isLight ? .light : .dark)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .dropDestination(for: URL.self) { urls, _ in model.isOpen && model.sheet == nil && files.take(urls.filter(\.isFileURL)) }
        .sheet(item: $model.sheet) { SheetView(model: model, sheet: $0, files: files) }
    }
}
private struct JobLine: View {
    let model: TutorModel, job: TutorModel.Job
    var body: some View {
        HStack(spacing: 12) {
            ProgressView().controlSize(.small).environment(\.colorScheme, .dark)
            Text(verbatim: job.count == 1 ? "Apple's model is writing…" : "Apple's model is writing, \(job.done) of \(job.count) done…").font(.system(size: 13, weight: .medium))
            Spacer(minLength: 0)
            Button("Stop") { model.stopWriting() }.buttonStyle(.chip)
        }
        .foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 6).background(.black.opacity(0.25), in: .rect(cornerRadius: 12)).padding(.horizontal, 24)
    }
}
private struct ToastView: View {
    let model: TutorModel
    var body: some View {
        if let t = model.toast {
            HStack(spacing: 14) {
                Text(verbatim: t.text).font(.system(size: 13, weight: .medium)).lineLimit(4)
                if let b = t.button { Button(b) { model.hideToast(); t.run?() }.buttonStyle(.plain).font(.system(size: 13, weight: .bold)).foregroundStyle(Color(hex: 0x9FDCFF)) }
            }
            .foregroundStyle(.white).padding(.horizontal, 18).padding(.vertical, 8).frame(minHeight: 38).background(Color(hex: 0x1A1730), in: .rect(cornerRadius: 19)).overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(0.25)))
            .shadow(color: .black.opacity(0.35), radius: 14, y: 5).padding(.bottom, 18).padding(.horizontal, 40)
        }
    }
}
/// The file cannot be used. It stays, and the user decides.
private struct FaultPage: View {
    let model: TutorModel, fault: TutorModel.Fault, files: Files
    @State private var isSure = false
    var body: some View {
        Scroll(title: fault.title) {
            Pane {
                Hint(text: fault.text)
                HStack(spacing: 8) { Button("Try Again") { model.load() }; Button("Show in Finder") { files.show(model.keeper.file) } }.modifier(PaneButton())
            }
            if fault.mayReplace {
                Pane(title: "Go on with an earlier version") {
                    if model.copies.isEmpty { Note("There is no earlier version.") }
                    CopyList(model: model, button: "Use") { model.goOn(with: $0) }
                    if !fault.isGone { Note("The damaged file is kept beside it, under another name.") }
                }
                Pane(title: "Or begin again") { Button("Start Empty…") { isSure = true }.modifier(PaneButton()) }
            }
        }
        .alert("Start with nothing?", isPresented: $isSure) {
            Button("Start Empty", role: .destructive) { model.goOn(with: nil) }
            Button("Cancel", role: .cancel) {}
        } message: { Text(fault.isGone ? "Earlier versions stay." : "The damaged file is kept beside it, under another name.") }
    }
}

// MARK: What several pages show

/// Who wrote it. Never leaves out that a model did.
struct OriginLine: View {
    let origin: Origin
    var isChanged = false, isDraft = false
    @Environment(\.skin) private var skin
    var body: some View {
        if origin == .model {
            Label(isDraft ? "Written by Apple's model. It can be wrong." : isChanged ? "Written by Apple's model, then changed by you. It can still be wrong." : "Written by Apple's model, taken by you. It can be wrong.", systemImage: "sparkles").font(.system(size: 12, weight: .medium)).foregroundStyle(skin.alarm)
        } else if origin == .pattern { Label("Found by a pattern in the text" + (isChanged ? ", then changed by you" : ""), systemImage: "text.magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(skin.soft) } else if origin == .imported { Label("From a list", systemImage: "tray.and.arrow.down").font(.system(size: 12, weight: .medium)).foregroundStyle(skin.soft) }
    }
}
/// Where it comes from, with the words themselves.
struct SourceBox: View {
    let model: TutorModel, passage: ID?
    var isOpen = true
    @Environment(\.skin) private var skin
    var body: some View {
        if let p = passage.flatMap({ model.document.passages[id: $0] }), let place = model.document.place(p.id) {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: "From “\(place)”").font(.system(size: 12, weight: .medium)).foregroundStyle(skin.soft).fixedSize(horizontal: false, vertical: true)
                if isOpen { Text(verbatim: p.text).font(.system(size: 13)).lineSpacing(2.5).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading).background(skin.ink.opacity(0.05), in: .rect(cornerRadius: 10))
            .overlay(alignment: .leading) { Capsule().fill(skin.ink.opacity(0.25)).frame(width: 3).padding(.vertical, 8) }
        }
    }
}
/// The three other ways to say it. In a frame of its own, and never kept.
struct ExplainBox: View {
    let model: TutorModel, passage: ID?, asked: String, right: String
    @Environment(\.skin) private var skin
    var body: some View {
        if model.canWrite {
            VStack(alignment: .leading, spacing: 8) {
                Flow {
                    ForEach(Explain.allCases, id: \.self) { k in Button(k.title) { model.explain(k, passage: passage, asked: asked, right: right) }.modifier(PaneButton()).accessibilityLabel("Explain it differently: \(k.title)") }
                }
                if let e = model.explanation {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("\(e.kind.title). Written by Apple's model. It can be wrong, and it is not kept.", systemImage: "sparkles").font(.system(size: 12, weight: .medium)).foregroundStyle(skin.alarm).fixedSize(horizontal: false, vertical: true)
                        if !e.text.isEmpty { Text(verbatim: e.text).font(.system(size: 13.5)).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                        if let p = e.problem { Hint(text: p) } else if !e.isDone { ProgressView().controlSize(.small) }
                    }
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(skin.alarm.opacity(0.6), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
                }
            }
        }
    }
}
/// A picture of a card, from the file.
struct CardPicture: View {
    let model: TutorModel, id: ID?
    var most: CGFloat = 260, name = "Picture"
    @State private var image: NSImage?
    var body: some View {
        if let id {
            Group { if let image { Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 420, maxHeight: most).clipShape(.rect(cornerRadius: 8)).accessibilityLabel(name) } else { ProgressView().controlSize(.small).frame(height: 60) } }
                .task(id: id) { let k = model.keeper; image = (try? await apart { k.picture(id) }).flatMap { $0 }.flatMap(NSImage.init(data:)) }
        }
    }
}
/// The older copies with their day.
struct CopyList: View {
    let model: TutorModel, button: String
    let use: (Keeper.Copy) -> Void
    var body: some View {
        ForEach(model.copies) { c in
            HStack { Text(verbatim: Self.words(c)).font(.system(size: 13)).monospacedDigit(); Spacer(); Button(button) { use(c) }.modifier(PaneButton()).accessibilityLabel("\(button) \(Self.words(c))") }
        }
    }
    static func words(_ c: Keeper.Copy) -> String { Day(text: String(c.stamp.prefix(10))).map { "\($0.short), \(c.stamp.dropFirst(11).prefix(5).replacingOccurrences(of: ".", with: ":"))" } ?? c.stamp }
}
