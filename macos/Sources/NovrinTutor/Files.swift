import AppKit
import TutorCore
import UniformTypeIdentifiers

/// Everything that leaves or enters the app: only files the user chooses.
@MainActor final class Files {
    let model: TutorModel
    init(_ m: TutorModel) { model = m }

    func show(_ u: URL) { NSWorkspace.shared.activateFileViewerSelecting([u]) }
    private func fail(_ s: String, _ e: any Error) { model.messages.append("\(s): \(e.localizedDescription)") }
    /// Never a folder, a pipe or something larger than allowed.
    private nonisolated static func read(_ u: URL, most: Int) throws -> Data {
        let v = try u.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard v.isRegularFile == true else { throw Refusal("This is not a file.") }
        guard (v.fileSize ?? 0) <= most else { throw Refusal("It is larger than \(most / 1_000_000) MB.") }
        return try Data(contentsOf: u)
    }

    // MARK: In

    /// Any file may be chosen: what cannot be read is explained, instead of being grey.
    private func pick(_ message: String, _ prompt: String, several: Bool = false, _ go: ([URL]) -> Void) {
        let p = NSOpenPanel()
        (p.message, p.prompt, p.allowsMultipleSelection) = (message, prompt, several)
        guard p.runModal() == .OK, !p.urls.isEmpty else { return }
        go(p.urls)
    }
    private func needsCourse() -> Bool { if model.course == nil { model.say("Make a course first."); model.section = .courses; return true }; return false }
    func pickMaterial() { if needsCourse() { return }; pick("Text, Markdown, Word, PDF or EPUB. The files are only read.", "Read", several: true) { readMaterial($0) } }
    func pickList() { if needsCourse() { return }; pick("A list of cards: CSV, text with tabs, or Anki's plain text. The file is only read.", "Read") { readList($0[0]) } }
    func pickCopy() { pick("A safe copy of Novrin Tutor", "Open") { openCopy($0[0]) } }
    func pickPicture(_ go: @escaping (Data) -> Void) {
        pick("A picture for the card. A small copy of it is kept in the app.", "Use") { u in
            Task { do { let u = u[0]; go(try await apart { try Picture.small(Self.read(u, most: Limits.file)) }) } catch { fail("“\(u[0].lastPathComponent)” cannot be used", error) } }
        }
    }
    /// Files that were dropped on the window.
    func take(_ all: [URL]) -> Bool {
        guard let u = all.first else { return false }
        switch u.pathExtension.lowercased() {
        case Keeper.ending: openCopy(u)
        case "csv", "tsv": if needsCourse() { return false }; readList(u)
        default: if needsCourse() { return false }; readMaterial(all)
        }
        return true
    }
    func readMaterial(_ all: [URL]) {
        guard let c = model.course else { return }
        Task {
            await model.busy {
                var last: ID = 0, count = 0
                for u in all.prefix(50) {
                    do {
                        let t = try await apart { try TutorCore.Text.read(u) }
                        last = try model.edit("Add Material") { try $0.add(t, name: u.deletingPathExtension().lastPathComponent, course: c.id, at: model.moment) }
                        count += 1
                    } catch { fail("“\(u.lastPathComponent)” cannot be read", error) }
                }
                guard count > 0 else { return }
                (model.section, model.courseID, model.tab, model.materialID) = (.courses, c.id, .material, last)
                model.say(count == 1 ? "The material is in the course" : "\(count) pieces of material are in the course")
            }
        }
    }
    func readList(_ u: URL) {
        guard let c = model.course else { return }
        let d = model.document
        Task {
            await model.busy {
                do {
                    let l = try await apart { try Incoming(Self.read(u, most: Limits.list)) }
                    guard model.sheet == nil else { return }
                    model.sheet = .list(ListJob(file: u.lastPathComponent, list: l, document: d, course: c.id))
                } catch { fail("“\(u.lastPathComponent)” cannot be read", error) }
            }
        }
    }
    func openCopy(_ u: URL) { Task { await model.busy { do { try await model.ask(toRestore: u, name: "“\(u.lastPathComponent)”") } catch { fail("“\(u.lastPathComponent)” cannot be brought back", error) } } } }

    // MARK: Out

    private func save(_ name: String, _ type: UTType, _ go: (URL) -> Void) {
        let p = NSSavePanel()
        (p.allowedContentTypes, p.nameFieldStringValue) = ([type], name)
        guard p.runModal() == .OK, let u = p.url else { return }
        go(u)
    }
    private func isOwn(_ u: URL) -> Bool {
        let own = model.keeper.folder.resolvingSymlinksInPath().path, there = u.deletingLastPathComponent().resolvingSymlinksInPath().path
        guard there == own || there.hasPrefix(own + "/") else { return false }
        model.messages.append("That folder belongs to the app itself. Choose another place.")
        return true
    }
    private func plain(_ s: String) -> String { String(s.map { "/:\\".contains($0) ? "-" : $0 }.prefix(100)) }
    func saveCopy() { save("Novrin Tutor \(model.today.text)", UTType(filenameExtension: Keeper.ending) ?? .data) { saveCopy(to: $0) } }
    func saveCopy(to u: URL) {
        if isOwn(u) { return }
        guard model.saveNow() else { return model.messages.append(model.saveProblem ?? "The safe copy could not be saved.") }
        let k = model.keeper
        Task { await model.busy { do { try await apart { try k.saveCopy(to: u) }; model.say("Safe copy saved", button: "Show in Finder") { [self] in show(u) } } catch { fail("The safe copy could not be saved", error) } } }
    }
    func saveCards(anki: Bool) {
        guard let c = model.course else { return }
        save("\(plain(c.name)) cards\(anki ? " for Anki" : "")", anki ? .plainText : .commaSeparatedText) { saveCards(anki: anki, to: $0) }
    }
    func saveCards(anki: Bool, to u: URL) {
        guard let c = model.course, !isOwn(u) else { return }
        let d = model.document
        Task {
            await model.busy {
                do {
                    let (n, p) = try await apart { () -> (Int, Int) in
                        let cards = d.cards.filter { $0.course == c.id }
                        try (anki ? Exchange.anki(cards, d) : Exchange.table(cards, d)).write(to: u, options: .atomic)
                        return (cards.count, cards.filter { $0.frontPicture != nil || $0.backPicture != nil }.count)
                    }
                    model.say("\(Words.count(n, "card")) saved, without what you have learned." + (p > 0 ? " \(Words.count(p, "card has a picture", "cards have pictures")) that such a file cannot hold." : ""), button: "Show in Finder") { [self] in show(u) }
                } catch { fail("The cards could not be saved", error) }
            }
        }
    }
}
