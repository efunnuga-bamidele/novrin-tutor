#if DEBUG
import Foundation

/// Invented material for the demo, the pictures and the tests.
public enum Sample {
    public static let plants = """
    # The leaf

    A leaf is the place where a green plant makes its food. The plant takes water from the soil and a gas called carbon dioxide from the air. With the light of the sun it makes sugar from them.

    Photosynthesis: the way a green plant makes sugar from water, carbon dioxide and light.

    Chlorophyll: the green colour in a leaf. It catches the light.

    Stomata – tiny openings, mostly on the lower side of the leaf, that let gas in and out.

    # What a plant needs

    A plant needs four things to grow:

    - light
    - water
    - carbon dioxide
    - minerals from the soil

    Most garden plants grow best between 15 and 25 degrees. A sunflower can grow 3 metres high in one summer.

    # From seed to flower

    The life of a bean goes in these steps:

    1. The seed takes up water and swells.
    2. The first root grows down.
    3. The stem breaks through the soil.
    4. The first leaves open.
    5. The plant flowers.

    # Parts and their work

    | Part | Work |
    |---|---|
    | Root | takes up water and holds the plant |
    | Stem | carries water up and sugar down |
    | Flower | makes the seeds |
    """
    static let words = [("la manzana", "the apple"), ("el pan", "the bread"), ("la leche", "the milk"), ("el queso", "the cheese"), ("la naranja", "the orange"), ("el huevo", "the egg"), ("la zanahoria", "the carrot"), ("el pescado", "the fish"), ("la cebolla", "the onion"), ("el arroz", "the rice"), ("la sal", "the salt"), ("el azúcar", "the sugar"), ("la mantequilla", "the butter"), ("el tomate", "the tomato"), ("la uva", "the grape"), ("el pollo", "the chicken")]

    /// `at` is now.
    public static func document(day: Day, at: Int) -> Document {
        var d = Document()
        let bio = d.addCourse("Plants"), es = d.addCourse("Spanish at the market")
        let m = try! d.add(Text.typed(plants), name: "The green book of plants", course: bio, at: at - 40 * 86_400)
        let p = d.passages(of: m)
        func card(_ f: String, _ b: String, _ n: Int, _ o: Origin, both: Bool = false, kind: Card.Kind = .basic) -> ID { d.put(Card(course: bio, kind: kind, front: f, back: b, both: both, passage: p[n].id, origin: o)) }
        var old = [card("What does a leaf make from water, carbon dioxide and light?", "Sugar", 0, .own), card("Chlorophyll", "the green colour in a leaf. It catches the light.", 0, .pattern), card("Stomata", "tiny openings, mostly on the lower side of the leaf, that let gas in and out", 0, .pattern), card("What is the work of the root?", "It takes up water and holds the plant", 3, .model), card("What is the work of the stem?", "It carries water up and sugar down", 3, .model)]
        var fresh = [card("Most garden plants grow best between {{15 and 25}} degrees.", "", 1, .own, kind: .gap), card("Photosynthesis", "the way a green plant makes sugar from water, carbon dioxide and light", 0, .pattern), card("Which gas does a plant take from the air?", "Carbon dioxide", 0, .own)]
        for (n, w) in words.enumerated() { let id = d.put(Card(course: es, front: w.0, back: w.1, both: true, origin: .imported, tags: ["market"])); if n < 11 { old.append(id) } else { fresh.append(id) } }
        // 40 days of learning
        var dice = Dice(7)
        for back in stride(from: 40, through: 1, by: -1) {
            let then = day.adding(days: -back)
            for (n, id) in old.enumerated() where 40 - back >= n * 2 {
                for s in 0..<d.cards[id: id]!.memory.count {
                    var time = at - back * 86_400
                    while true {
                        let x = d.cards[id: id]!.memory[s]
                        guard x.phase == .new && s <= (40 - back) % 3 || x.phase == .learning || x.phase == .relearning || (x.due.map { $0 <= then } ?? false) else { break }
                        let isBad = id == old[2] ? dice.part() < 0.6 : dice.part() < 0.1
                        try! d.answer(Side(id, s), isBad ? .again : dice.part() < 0.15 ? .easy : .good, day: then, at: time, seconds: 4 + Int(dice.part() * 9))
                        time += 700
                    }
                }
            }
        }
        _ = fresh
        for x in Array(d.fresh(Patterns.drafts(p[0], course: bio)).prefix(2) + d.fresh(Patterns.drafts(p[2], course: bio)).prefix(2)) { d.put(x) }
        for w in Suggest.What.allCases { for x in Suggest.read(DemoWriter.answer(w), w, p[0], course: bio) { d.put(x) } }
        d.put(Lesson(course: bio, title: "How a leaf works", text: "A leaf is a small kitchen. Water comes from below, through the root and the stem. Carbon dioxide comes in through tiny openings, the stomata. The green colour, chlorophyll, catches the light. With this light the leaf makes sugar.\n\nTo remember:\n• Water and carbon dioxide go in.\n• Sugar comes out.\n• Without light nothing happens.", passage: p[0].id, origin: .own))
        d.put(Question(course: bio, kind: .choice, prompt: "Where are most of the stomata?", right: ["On the lower side of the leaf"], wrong: ["In the root", "Inside the seed", "On the flower"], explanation: "They let gas in and out, mostly on the lower side.", passage: p[0].id))
        d.put(Question(course: bio, kind: .typed, prompt: "What is the green colour in a leaf called?", right: ["Chlorophyll"], explanation: "Chlorophyll catches the light.", passage: p[0].id))
        d.put(Question(course: bio, kind: .gap, prompt: "A sunflower can grow {{3}} metres high in one summer.", passage: p[1].id))
        d.put(Question(course: bio, kind: .match, prompt: "Which part does which work?", pairs: [Pair("Root", "takes up water"), Pair("Stem", "carries water up"), Pair("Flower", "makes the seeds")], passage: p[3].id))
        d.put(Question(course: bio, kind: .order, prompt: "Put the life of a bean in the right order.", steps: ["The seed swells", "The first root grows", "The stem breaks through the soil", "The plant flowers"], passage: p[2].id))
        for (n, r) in [(9, 5), (6, 7), (2, 8)] { var x = Result(course: bio, at: at - n * 86_400, day: day.adding(days: -n), count: 10, right: r, open: 1, missed: 0, isTest: n == 6, seconds: 240); x.id = d.number(); d.results.put(x) }
        return d
    }
    /// Many cards with a history, for measuring.
    public static func large(_ count: Int, day: Day, at: Int) -> Document {
        var d = Document(), dice = Dice(3)
        let courses = (1...10).map { d.addCourse("Course \($0)") }
        var cards: [Card] = []
        for n in 0..<count {
            var c = Card(id: d.number(), course: courses[n % 10], front: "What is the meaning of the invented word number \(n)?", back: "The meaning \(n * 7) of the word, with some more words to read", both: n % 4 == 0)
            if n % 10 < 7 {
                let last = 1 + Int(dice.part() * 60)
                var m = Method(wanted: 90).after(Memory(), .easy, day: day.adding(days: -last - 9), at: at, seed: 1)
                m = Method(wanted: 90).after(m, .good, day: day.adding(days: -last), at: at, seed: 1)
                c.memory[0] = m
                d.log.append(Answer(id: d.number(), card: c.id, side: 0, at: at - (last + 9) * 86_400, day: day.adding(days: -last - 9), grade: .easy, phase: .new, chance: nil, seconds: 5))
                d.log.append(Answer(id: d.number(), card: c.id, side: 0, at: at - last * 86_400, day: day.adding(days: -last), grade: .good, phase: .known, chance: 0.9, seconds: 5))
            }
            cards.append(c)
        }
        d.cards = Shelf(cards)!
        return d
    }
}

/// An invented model: fixed answers, whatever is asked.
public struct DemoWriter: Writer {
    public var state = ModelState.ready
    /// Milliseconds between two pieces.
    var pause = 15
    public init(state: ModelState = .ready, pause: Int = 15) { (self.state, self.pause) = (state, pause) }
    static func answer(_ w: Suggest.What) -> String {
        switch w {
        case .lesson: #"{"title":"The leaf as a kitchen","text":"A leaf makes food for the plant. It needs water from the soil, carbon dioxide from the air, and light. From these it makes sugar.","remember":["The green colour is called chlorophyll.","Gas goes in and out through the stomata."]}"#
        case .cards: #"{"cards":[{"front":"What catches the light in a leaf?","back":"Chlorophyll"},{"front":"Where does the plant take its water from?","back":"From the soil"},{"front":"How many stomata has a leaf?","back":"About 300 in each square millimetre"}]}"#
        case .questions: #"{"questions":[{"question":"What does a plant take from the air?","answer":"Carbon dioxide","wrong":["Sugar","Minerals","Chlorophyll"],"explanation":"The passage says that this gas comes from the air."}]}"#
        }
    }
    public func write(_ request: Request) -> AsyncThrowingStream<String, any Error> {
        let whole: String = switch request.form {
        case .object("Lesson", _): Self.answer(.lesson)
        case .object("Cards", _): Self.answer(.cards)
        case .object("Quiz", _): Self.answer(.questions)
        default: "Think of a kitchen. The cook needs things from outside: water and a gas from the air. The light of the sun is the fire of the stove. What comes out is sugar, and the plant lives on it."
        }
        return AsyncThrowingStream { out in
            let t = Task.detached {
                var n = 0
                while n < whole.count { n = min(whole.count, n + 24); out.yield(String(whole.prefix(n))); try? await Task.sleep(for: .milliseconds(pause)); if Task.isCancelled { break } }
                out.finish()
            }
            out.onTermination = { _ in t.cancel() }
        }
    }
}
#endif
