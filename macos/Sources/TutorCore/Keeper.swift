import CryptoKit
import Foundation

/// The file on the disk. Every method may be called from any thread, one at a time.
public final class Keeper: @unchecked Sendable {
    public enum Loaded: Sendable {
        case fresh, document(Document)
        /// Data were saved here before, but the file is gone.
        case missing
        /// It stays as it is. A newer one must not be replaced.
        case trouble(String, isNewer: Bool)
    }
    public struct Copy: Equatable, Sendable, Identifiable { public let url: URL, stamp: String; public var id: String { stamp } }
    public static let ending = "novrintutor", format = "novrin-tutor", version = 1

    public let folder: URL
    public var file: URL { folder.appendingPathComponent("tutor.\(Self.ending)") }
    public var earlier: URL { folder.appendingPathComponent("Earlier versions", isDirectory: true) }
    private let now: @Sendable () -> Date, zone: @Sendable () -> TimeZone
    private let turn = NSRecursiveLock()
    private var claimed: Int32 = -1, db: Database?, known = Document(), mayWrite = false, lastCopy: Date?, stamp: Int64 = 0, lastRevision: Int?
    private static let mark = ".used"

    public init(folder: URL, now: @escaping @Sendable () -> Date = { Date() }, zone: @escaping @Sendable () -> TimeZone = { .current }) { (self.folder, self.now, self.zone) = (folder, now, zone) }
    deinit { db?.close(); if claimed >= 0 { Darwin.close(claimed) } }

    /// False when another running app has this folder.
    public func claim() throws -> Bool {
        try turn.withLock {
            guard claimed < 0 else { return true }
            try make(folder)
            let f = open(folder.appendingPathComponent(".lock").path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
            guard f >= 0 else { throw Self.fault() }
            guard flock(f, LOCK_EX | LOCK_NB) == 0 else {
                let code = errno
                Darwin.close(f)
                if code == EWOULDBLOCK { return false }
                throw Refusal(String(cString: strerror(code)))
            }
            claimed = f
            for n in (try? FileManager.default.contentsOfDirectory(atPath: earlier.path)) ?? [] where n.hasPrefix(".half-") { try? FileManager.default.removeItem(at: earlier.appendingPathComponent(n)) }
            return true
        }
    }

    // MARK: Reading

    public func load() -> Loaded {
        turn.withLock {
            db?.close()
            (db, known, mayWrite, lastCopy, lastRevision) = (nil, Document(), false, nil, nil)
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            guard Self.isThere(file) else {
                let wasUsed = names.contains(Self.mark) || names.contains { $0.hasPrefix("tutor damaged ") } || !copies().isEmpty
                mayWrite = !wasUsed
                return wasUsed ? .missing : .fresh
            }
            do {
                guard Self.isFile(file) else { throw Refusal("It is not a file.") }
                let b = try Database(file)
                let (d, s) = try Self.read(b)
                try Self.prepare(b)
                (db, known, stamp, mayWrite) = (b, d, s, true)
                return .document(d)
            } catch let n as Newer { return .trouble(n.text, isNewer: true) } catch { return .trouble(Self.words(error), isNewer: false) }
        }
    }
    private struct Newer: Error { let text: String }
    static func words(_ e: any Error) -> String {
        if let f = e as? Database.Fault { return f.isDamage ? "It is damaged." : "The file cannot be used: \(f.text)." }
        if e is DecodingError { return "It is damaged: something in it cannot be read." }
        return e.localizedDescription
    }
    /// Strict: the whole of it or an error.
    private static func read(_ b: Database) throws -> (Document, Int64) {
        guard try b.number("select count(*) from sqlite_master where type='table' and name in ('info','item','answer','picture')") == 4 else { throw Refusal("It is not a file of Novrin Tutor, or it is damaged.") }
        var info: [String: String] = [:]
        try b.query("select name, value from info") { info[$0.text(0)] = $0.text(1) }
        guard info["format"] == format, let v = info["version"].flatMap({ Int($0) }), v >= 1 else { throw Refusal("It is not a file of Novrin Tutor, or it is damaged.") }
        guard v <= version else { throw Newer(text: "It was made by a newer version of Novrin Tutor. Update the app to open it.") }
        guard try b.string("pragma quick_check(1)") == "ok" else { throw Refusal("It is damaged.") }
        guard let next = info["next"].flatMap({ Int($0) }), let stamp = info["stamp"].flatMap({ Int64($0) }) else { throw Refusal("It is damaged.") }
        let decoder = JSONDecoder()
        var d = Document()
        d.next = next
        var hasSettings = false
        func all<T: Codable & Identifiable & Equatable & Sendable>(_ kind: Kind, _ type: T.Type) throws -> Shelf<T> where T.ID == ID {
            var out: [T] = []
            try b.query("select id, data, sum from item where kind = ?", [.int(kind.rawValue)]) { r in
                let data = Data(r.blob(1))
                guard Int64(CRC.of(data)) == r.int(2) else { throw Refusal("It is damaged: a checksum is wrong.") }
                let x = try decoder.decode(T.self, from: data)
                guard Int64(x.id) == r.int(0) else { throw Refusal("It is damaged: a number is wrong.") }
                out.append(x)
            }
            guard let s = Shelf(out) else { throw Refusal("It is damaged: a number is there twice.") }
            return s
        }
        (d.courses, d.materials, d.passages, d.drafts) = (try all(.course, Course.self), try all(.material, Material.self), try all(.passage, Passage.self), try all(.draft, Draft.self))
        (d.cards, d.lessons, d.questions, d.results) = (try all(.card, Card.self), try all(.lesson, Lesson.self), try all(.question, Question.self), try all(.result, Result.self))
        try b.query("select data, sum from item where kind = 0") { r in
            let data = Data(r.blob(0))
            guard Int64(CRC.of(data)) == r.int(1) else { throw Refusal("It is damaged: a checksum is wrong.") }
            d.settings = try decoder.decode(Settings.self, from: data)
            hasSettings = true
        }
        try b.query("select id, card, side, at, day, grade, phase, chance, seconds, sum from answer order by id") { r in
            guard let g = Grade(rawValue: Int(r.int(5))), let p = phases[safe: Int(r.int(6))], let day = Day(number: Int(r.int(4))) else { throw Refusal("It is damaged: a record of learning cannot be read.") }
            let a = Answer(id: Int(r.int(0)), card: Int(r.int(1)), side: Int(r.int(2)), at: Int(r.int(3)), day: day, grade: g, phase: p, chance: r.isNull(7) ? nil : r.real(7), seconds: Int(r.int(8)))
            guard sum(a) == r.int(9) else { throw Refusal("It is damaged: a checksum is wrong.") }
            d.log.append(a)
        }
        // Whole things can go missing without a trace in what is left; the counts say it
        guard hasSettings, info["items"].flatMap({ Int64($0) }) == (try b.number("select count(*) from item")), info["answers"].flatMap({ Int64($0) }) == Int64(d.log.count) else { throw Refusal("It is damaged: something is missing in it.") }
        do { try Check.document(d) } catch { throw Refusal("It is damaged: \(error.text)") }
        var pictures = Set<ID>()
        try b.query("select id from picture") { pictures.insert(Int($0.int(0))) }
        guard d.pictures.isSubset(of: pictures) else { throw Refusal("It is damaged: a picture is missing in it.") }
        // One that was added just before a crash; its number is not used again
        d.next = max(d.next, (pictures.max() ?? 0) + 1)
        return (d, stamp)
    }

    private enum Kind: Int64 { case settings = 0, course, material, passage, draft, card, lesson, question, result }
    private static let phases: [Memory.Phase] = [.new, .learning, .known, .relearning]
    private static func sum(_ a: Answer) -> Int64 { Int64(CRC.of(Data("\(a.id) \(a.card) \(a.side) \(a.at) \(a.day.number) \(a.grade.rawValue) \(phases.firstIndex(of: a.phase)!) \(a.chance?.bitPattern ?? 0) \(a.seconds)".utf8))) }

    // MARK: Writing

    private static func prepare(_ b: Database) throws {
        for p in ["journal_mode=delete", "synchronous=extra", "fullfsync=1", "secure_delete=1"] { try b.run("pragma \(p)") }
    }
    private static func create(_ u: URL) throws -> Database {
        // Under another name until it is whole: half a file would stand in the way of every later try
        let half = u.deletingLastPathComponent().appendingPathComponent(".half-\(UUID().uuidString)")
        defer { for e in ["", "-journal"] { unlink(half.path + e) } }
        let f = open(half.path, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard f >= 0 else { throw fault() }
        Darwin.close(f)
        let b = try Database(half)
        defer { b.close() }
        try prepare(b)
        try b.whole {
            try b.run("create table info (name text primary key, value text not null) without rowid")
            try b.run("create table item (kind integer not null, id integer not null, data blob not null, sum integer not null, primary key (kind, id))")
            try b.run("create table answer (id integer primary key, card integer not null, side integer not null, at integer not null, day integer not null, grade integer not null, phase integer not null, chance real, seconds integer not null, sum integer not null)")
            try b.run("create table picture (id integer primary key, data blob not null, sum integer not null)")
            let s = try JSONEncoder().encode(Settings())
            try b.run("insert into item values (0, 0, ?, ?)", [.blob([UInt8](s)), .int(Int64(CRC.of(s)))])
            for (n, v) in [("format", format), ("version", String(version)), ("next", "1"), ("stamp", "0"), ("items", "1"), ("answers", "0")] { try b.run("insert into info values (?, ?)", [.text(n), .text(v)]) }
        }
        b.close()
        guard renamex_np(half.path, u.path, UInt32(RENAME_EXCL)) == 0 else { throw fault() }
        let whole = try Database(u)
        try prepare(whole)
        return whole
    }
    /// The database, made when there is none yet, and only when it is still the one that was read.
    private func ready() throws -> Database {
        guard mayWrite else { throw Refusal("The file on the disk could not be read, so nothing is written into it.") }
        if let b = db {
            guard Self.isThere(file) else { throw Refusal("The file with your data is gone from its folder.") }
            guard try b.string("select value from info where name = 'stamp'") == String(stamp) else { throw Refusal("Another program has changed the file with your data. It is left as it is.") }
            return b
        }
        try make(folder)
        guard !Self.isThere(file) else { throw Refusal("There is a file with data now that was not there before. It is left as it is.") }
        let b = try Self.create(file)
        (db, stamp, known) = (b, 0, Document())
        try sign()
        Self.settle(folder)
        return b
    }
    /// Says that data were saved here once, also when the file is gone before the first earlier version.
    private func sign() throws { let u = folder.appendingPathComponent(Self.mark); if !Self.isThere(u) { try Data().write(to: u) } }

    /// Writes what is different from the last time, all of it or nothing. A warning when something beside the file went wrong.
    @discardableResult public func save(_ d: Document, revision: Int) throws -> String? {
        try turn.withLock {
            // A slow save never lands after a newer one
            if let l = lastRevision, revision < l { return nil }
            guard d != known || db == nil else { return nil }
            let b = try ready()
            var warning: String?
            if lastCopy.map({ abs(now().timeIntervalSince($0)) >= 3600 }) ?? true, known != Document() { do { try keep() } catch { warning = "An earlier copy could not be made: \(Self.words(error))" } }
            let encoder = JSONEncoder(), old = known
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            try b.whole {
                func write<T: Codable & Identifiable & Equatable & Sendable>(_ kind: Kind, _ a: Shelf<T>, _ z: Shelf<T>) throws where T.ID == ID {
                    try Shelf.compare(a, z) { x in
                        let data = try encoder.encode(x)
                        try b.run("insert or replace into item values (?, ?, ?, ?)", [.int(kind.rawValue), .int(Int64(x.id)), .blob([UInt8](data)), .int(Int64(CRC.of(data)))])
                    } gone: { try b.run("delete from item where kind = ? and id = ?", [.int(kind.rawValue), .int(Int64($0.id))]) }
                }
                try write(.course, old.courses, d.courses); try write(.material, old.materials, d.materials); try write(.passage, old.passages, d.passages); try write(.draft, old.drafts, d.drafts)
                try write(.card, old.cards, d.cards); try write(.lesson, old.lessons, d.lessons); try write(.question, old.questions, d.questions); try write(.result, old.results, d.results)
                if old.settings != d.settings { let s = try encoder.encode(d.settings); try b.run("insert or replace into item values (0, 0, ?, ?)", [.blob([UInt8](s)), .int(Int64(CRC.of(s)))]) }
                let same = d.log.same(old.log)
                // In the first pieces that differ, the beginning is mostly the same too
                let was = old.log.pieces.dropFirst(same).flatMap { $0 }, will = d.log.pieces.dropFirst(same).flatMap { $0 }
                var n = 0
                while n < was.count, n < will.count, was[n] == will[n] { n += 1 }
                for a in was.dropFirst(n) { try b.run("delete from answer where id = ?", [.int(Int64(a.id))]) }
                for a in will.dropFirst(n) { try b.run("insert into answer values (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)", [.int(Int64(a.id)), .int(Int64(a.card)), .int(Int64(a.side)), .int(Int64(a.at)), .int(Int64(a.day.number)), .int(Int64(a.grade.rawValue)), .int(Int64(Self.phases.firstIndex(of: a.phase)!)), a.chance.map { .real($0) } ?? .null, .int(Int64(a.seconds)), .int(Self.sum(a))]) }
                for (n, v) in [("next", String(d.next)), ("stamp", String(stamp + 1)), ("items", String(1 + d.things)), ("answers", String(d.log.count))] { try b.run("update info set value = ? where name = ?", [.text(v), .text(n)]) }
            }
            (stamp, known, lastRevision) = (stamp + 1, d, revision)
            return warning
        }
    }
    /// Waits for what is being written on another thread.
    public func finishWriting() { turn.withLock {} }

    // MARK: Pictures

    /// Before a card names it. A picture that no card names is taken away at the next start.
    public func addPicture(_ data: Data, id: ID) throws {
        try turn.withLock {
            guard !data.isEmpty, data.count <= Limits.picture else { throw Refusal("The picture is too large.") }
            let b = try ready()
            try b.whole { try b.run("insert or replace into picture values (?, ?, ?)", [.int(Int64(id)), .blob([UInt8](data)), .int(Int64(CRC.of(data)))]) }
        }
    }
    public func picture(_ id: ID) -> Data? {
        turn.withLock {
            var out: Data?
            try? db?.query("select data, sum from picture where id = ?", [.int(Int64(id))]) { r in let d = Data(r.blob(0)); if Int64(CRC.of(d)) == r.int(1) { out = d } }
            return out
        }
    }
    /// Pictures that nothing names any more. Only right after loading, when nothing can be undone.
    public func sweepPictures(_ d: Document) throws {
        try turn.withLock {
            guard let b = db, d == known else { return }
            var all = Set<ID>()
            try b.query("select id from picture") { all.insert(Int($0.int(0))) }
            let gone = all.subtracting(d.pictures)
            guard !gone.isEmpty else { return }
            try keep()
            try b.whole { for g in gone { try b.run("delete from picture where id = ?", [.int(Int64(g))]) } }
        }
    }

    // MARK: Older copies

    /// The file as it is now, beside the others. On an APFS disk this takes no room.
    public func keep() throws {
        try turn.withLock {
            guard db != nil, Self.isThere(file) else { return }
            try make(earlier)
            try Self.copy(file, to: free("tutor", in: earlier))
            lastCopy = now()
            let all = copies()
            var days: [String] = [], keep = Set(all.prefix(6).map(\.id))
            for c in all where !days.contains(String(c.stamp.prefix(10))) && days.count < 10 { days.append(String(c.stamp.prefix(10))); keep.insert(c.id) }
            for c in all where !keep.contains(c.id) { try FileManager.default.removeItem(at: c.url) }
        }
    }
    /// The newest first.
    public func copies() -> [Copy] {
        ((try? FileManager.default.contentsOfDirectory(at: earlier, includingPropertiesForKeys: nil)) ?? []).compactMap { u in
            let n = u.lastPathComponent, end = "." + Self.ending
            guard n.hasPrefix("tutor "), n.hasSuffix(end) else { return nil }
            let s = String(n.dropFirst(6).dropLast(end.count))
            return s.count >= 19 && Day(text: String(s.prefix(10))) != nil ? Copy(url: u, stamp: s) : nil
        }.sorted { $0.stamp.compare($1.stamp, options: .numeric) == .orderedDescending }
    }
    /// A safe copy anywhere. It takes the place of what is there only when it is complete.
    public func saveCopy(to u: URL) throws { try turn.withLock { _ = try ready(); try Self.copy(file, to: u) } }
    /// Reads a copy without changing it.
    public static func look(_ u: URL) throws -> Document {
        guard isFile(u) else { throw Refusal("There is no such file any more.") }
        // A copy of the copy: SQLite may want to write beside it
        let place = FileManager.default.temporaryDirectory.appendingPathComponent("novrin-tutor-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: place) }
        let c = place.appendingPathComponent("copy")
        try copy(u, to: c)
        let b = try Database(c)
        defer { b.close() }
        do { return try read(b).0 } catch let n as Newer { throw Refusal(n.text) } catch { throw Refusal(words(error)) }
    }
    /// Puts a copy in the place of the file. What is there now is kept as an earlier version, or as a damaged file. The document is read anew.
    public func bringBack(_ u: URL) throws -> Document {
        try turn.withLock {
            _ = try Self.look(u)
            try make(folder)
            let half = folder.appendingPathComponent(".half-\(UUID().uuidString)")
            try Self.copy(u, to: half)
            if db != nil { try keep() } else if Self.isThere(file) { try setAside() }
            // A save of the state before that still waits must not land on the copy
            let last = lastRevision.map { $0 + 1 }
            db?.close()
            db = nil
            // Belongs to the file before; it must never meet the new one
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: file.path + "-journal"))
            guard rename(half.path, file.path) == 0 else { let e = Self.fault(); try? FileManager.default.removeItem(at: half); throw e }
            try sign()
            Self.settle(folder)
            guard case .document(let d) = load() else { throw Refusal("The copy could not be opened in its new place.") }
            lastCopy = now()
            lastRevision = last
            return d
        }
    }
    /// The user goes on without a damaged file. It is renamed, never deleted. A newer one stays.
    @discardableResult public func setAside() throws -> URL? {
        try turn.withLock {
            if case .trouble(let t, isNewer: true) = load() { throw Refusal(t) }
            db?.close()
            (db, known, lastRevision) = (nil, Document(), nil)
            guard Self.isThere(file) else { mayWrite = true; return nil }
            let kept = free("tutor damaged", in: folder)
            guard renamex_np(file.path, kept.path, UInt32(RENAME_EXCL)) == 0 else { throw Self.fault() }
            let journal = file.path + "-journal"
            // The file cannot be mended without it
            if FileManager.default.fileExists(atPath: journal) { rename(journal, kept.path + "-journal") }
            mayWrite = true
            return kept
        }
    }

    // MARK: The disk

    private static func isThere(_ u: URL) -> Bool { var s = stat(); return lstat(u.path, &s) == 0 }
    /// Not a folder, and not a pipe that could be read without end.
    private static func isFile(_ u: URL) -> Bool { var s = stat(); return stat(u.path, &s) == 0 && s.st_mode & S_IFMT == S_IFREG }
    private func make(_ u: URL) throws { try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
    private func free(_ name: String, in place: URL) -> URL {
        let c = Day.calendar(zone()).dateComponents([.hour, .minute, .second], from: now())
        let stamp = "\(Day(now(), in: zone()).text) \(Day.pad(c.hour ?? 0, 2)).\(Day.pad(c.minute ?? 0, 2)).\(Day.pad(c.second ?? 0, 2))"
        var n = 1
        while true {
            let u = place.appendingPathComponent("\(name) \(stamp)\(n == 1 ? "" : " \(n)").\(Self.ending)")
            if !Self.isThere(u) { return u }
            n += 1
        }
    }
    /// Beside its place, on the disk for certain, then in its place. A clone where the disk can do it.
    private static func copy(_ from: URL, to: URL) throws {
        let half = to.deletingLastPathComponent().appendingPathComponent(".half-\(UUID().uuidString)")
        guard copyfile(from.path, half.path, nil, copyfile_flags_t(COPYFILE_CLONE | COPYFILE_EXCL)) == 0 || copyfile(from.path, half.path, nil, copyfile_flags_t(COPYFILE_DATA | COPYFILE_EXCL)) == 0 else { let e = fault(); unlink(half.path); throw e }
        chmod(half.path, 0o600)
        let f = open(half.path, O_RDONLY | O_CLOEXEC)
        if f >= 0 { if fcntl(f, F_FULLFSYNC) != 0 { fsync(f) }; Darwin.close(f) }
        guard rename(half.path, to.path) == 0 else { let e = fault(); unlink(half.path); throw e }
        settle(to.deletingLastPathComponent())
    }
    /// The names in a folder too, so that they are there after a power cut.
    private static func settle(_ folder: URL) { let f = open(folder.path, O_RDONLY | O_CLOEXEC); if f >= 0 { if fcntl(f, F_FULLFSYNC) != 0 { fsync(f) }; Darwin.close(f) } }
    private static func fault() -> any Error { Refusal(String(cString: strerror(errno))) }
}
extension Document {
    var things: Int { courses.count + materials.count + passages.count + drafts.count + cards.count + lessons.count + questions.count + results.count }
    /// The pictures that something names.
    var pictures: Set<ID> {
        var out = Set<ID>()
        for c in cards { if let p = c.frontPicture { out.insert(p) }; if let p = c.backPicture { out.insert(p) } }
        for d in drafts { if case .card(let c) = d.thing { if let p = c.frontPicture { out.insert(p) }; if let p = c.backPicture { out.insert(p) } } }
        return out
    }
}
extension Array { subscript(safe n: Int) -> Element? { indices.contains(n) ? self[n] : nil } }
