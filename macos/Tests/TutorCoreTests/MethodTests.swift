import Foundation
import Testing
@testable import TutorCore

@Suite struct MethodTests {
    let m = Method(wanted: 90, spreads: false)
    @Test func publishedIntervals() {
        var x = Memory(), day = today, at = noon, got: [Int] = []
        for g in [3, 3, 3, 3, 3, 3, 1, 1, 3, 3, 3, 3, 3] {
            x = m.after(x, Grade(rawValue: g)!, day: day, at: at, seed: 0)
            got.append(x.interval)
            if let d = x.due { day = d; at += x.interval * 86_400 } else { at = x.back! }
        }
        #expect(got == [0, 2, 11, 46, 163, 498, 0, 0, 2, 4, 7, 12, 21])
    }
    @Test func publishedMemory() {
        var x = Memory(), day = today
        for (g, wait) in [(1, 0), (3, 0), (3, 1), (3, 3), (3, 8), (3, 21)] { day = day.adding(days: wait); x = m.after(x, Grade(rawValue: g)!, day: day, at: noon, seed: 0) }
        #expect(isClose(x.stability!, 53.62691)); #expect(isClose(x.difficulty!, 6.3574867))
    }
    @Test func easyKeepsDifficultyInItsRange() {
        var x = Memory()
        for _ in 0..<10 { x = m.after(x, .easy, day: today, at: noon, seed: 0) }
        #expect(x.difficulty == 1)
    }
    @Test func chanceIsNinetyPercentAfterStability() { for s in [1.0, 10, 400] { #expect(isClose(Method.chance(s, days: Int(s)), 0.9, 1e-9)) } }
    @Test func staysInItsLimits() {
        for seed in 0..<300 {
            var dice = Dice(UInt64(seed)), x = Memory(), day = today
            for _ in 0..<60 {
                x = Method(wanted: [80, 90, 95][seed % 3]).after(x, Grade(rawValue: Int(dice.next() % 4) + 1)!, day: day, at: noon, seed: UInt64(seed))
                #expect((try? Check.memory(x)) != nil)
                day = day.adding(days: Int(dice.next() % 900))
            }
        }
    }
    @Test func spreadStaysInThePublishedRange() {
        let y = Method(wanted: 90)
        for seed in 0..<500 { #expect((9...11).contains(y.spread(10, seed: UInt64(seed)))  || (8...12).contains(y.spread(10, seed: UInt64(seed)))); #expect(y.spread(2, seed: UInt64(seed)) == 2); #expect((92...108).contains(y.spread(100, seed: UInt64(seed)))) }
        #expect(Set((0..<200).map { y.spread(100, seed: $0) }).count > 8)
    }
    @Test func sameInputSameResult() { let a = Method(wanted: 90), x = a.after(Memory(), .easy, day: today, at: noon, seed: 5); #expect(a.after(x, .good, day: today.adding(days: 9), at: noon, seed: 5) == a.after(x, .good, day: today.adding(days: 9), at: noon, seed: 5)) }

    // Clocks
    @Test func clockSetBackNeverCountsBackwards() {
        let x = m.after(Memory(), .easy, day: today, at: noon, seed: 0), y = m.after(x, .good, day: today.adding(days: -400), at: noon - 400 * 86_400, seed: 0)
        #expect(y.last == today); #expect(y.stability! >= x.stability!)
    }
    @Test func daysDoNotDependOnSummerTimeOrTravel() {
        // The night when the clock jumps, and the one when it goes back
        let c = Day.calendar(zone)
        for (a, b) in [((2027, 3, 27), (2027, 3, 28)), ((2027, 10, 30), (2027, 10, 31))] {
            let x = c.date(from: DateComponents(year: a.0, month: a.1, day: a.2, hour: 23, minute: 30))!, y = c.date(from: DateComponents(year: b.0, month: b.1, day: b.2, hour: 5))!
            #expect(Day(learning: y, in: zone).number - Day(learning: x, in: zone).number == 1)
        }
        let late = c.date(from: DateComponents(year: 2027, month: 5, day: 3, hour: 2))!
        #expect(Day(learning: late, in: zone) == Day(2027, 5, 2))
        #expect(Day(learning: late, in: TimeZone(identifier: "Asia/Tokyo")!) == Day(2027, 5, 3))
    }
    @Test func waitingStepComesBackAlsoAfterTheClockWasSetBack() {
        var x = Memory(); x = m.after(x, .good, day: today, at: noon, seed: 0)
        #expect(!Plan.isBack(x, noon + 10)); #expect(Plan.isBack(x, noon + 600)); #expect(Plan.isBack(x, noon - 90_000))
    }
    @Test func cardsFromAWrongClockAreMended() throws {
        var d = Document(); let c = d.addCourse("A"), id = d.put(Card(course: c, front: "a", back: "b"))
        try d.answer(Side(id, 0), .easy, day: today.adding(days: 5_000), at: noon, seconds: 1)
        #expect(Plan(d, day: today.adding(days: 60), now: noon).due.isEmpty)
        var n = d
        #expect(n.mendClock(today: today) == 1); #expect(n.mendClock(today: today) == 0)
        #expect(Plan(n, day: today.adding(days: 60), now: noon).due.count == 1)
        #expect(n.log == d.log)
    }

    // Today
    @Test func limitsAndOrder() throws {
        var d = Document(); let c = d.addCourse("A")
        for n in 0..<30 { d.put(Card(course: c, front: "f\(n)", back: "b\(n)")) }
        var p = Plan(d, day: today, now: noon)
        #expect(p.fresh.count == 10); #expect(p.freshBeyond == 20)
        for _ in 0..<10 { try d.answer(p.next!, .easy, day: today, at: noon, seconds: 1); p = Plan(d, day: today, now: noon) }
        #expect(p.isDone); #expect(p.answered == 10); #expect(p.freshBeyond == 20)
        var more = Plan.More(); more.fresh = 5
        #expect(Plan(d, day: today, now: noon, more: more).fresh.count == 5)
        #expect(Plan(d, day: today.adding(days: 1), now: noon + 86_400).fresh.count == 10)
        d.settings.duePerDay = 4
        let q = Plan(d, day: today.adding(days: 40), now: noon + 40 * 86_400)
        #expect(q.due.count == 4); #expect(q.dueBeyond == 6)
    }
    @Test func onlyOneSideOfACardEachDay() throws {
        var d = Document(); let c = d.addCourse("A"), id = d.put(Card(course: c, front: "a", back: "b", both: true))
        #expect(Plan(d, day: today, now: noon).left == 1)
        try d.answer(Side(id, 0), .easy, day: today, at: noon, seconds: 1)
        #expect(Plan(d, day: today, now: noon).isDone)
        #expect(Plan(d, day: today.adding(days: 1), now: noon).fresh == [Side(id, 1)])
    }
    @Test func putAwayAndPause() {
        var d = Document(); let c = d.addCourse("A"), id = d.put(Card(course: c, front: "a", back: "b"))
        var e = d; e.putAway(id, until: today.adding(days: 1))
        #expect(Plan(e, day: today, now: noon).isDone); #expect(!Plan(e, day: today.adding(days: 1), now: noon).isDone)
        d.pause([id], true); #expect(Plan(d, day: today, now: noon).isDone)
    }
    @Test func progressIsHonest() {
        let d = Sample.document(day: today, at: noon), p = Progress(d, day: today)
        #expect(p.fresh + p.learning + p.known + p.paused == p.total)
        #expect(p.expected <= Double(p.seen)); #expect(p.remembered <= p.asked); #expect(p.asked > 0)
        #expect(Progress(Document(), day: today).expected == 0)
    }
    @Test func twentyThousandCards() throws {
        var d = Sample.large(20_000, day: today, at: noon)
        try Check.document(d)
        let clock = ContinuousClock()
        let t = clock.measure { for _ in 0..<5 { _ = Plan(d, day: today, now: noon) } }, p = clock.measure { _ = Progress(d, day: today) }
        let a = try clock.measure { try d.answer(Plan(d, day: today, now: noon).next!, .good, day: today, at: noon, seconds: 2) }
        print("measured: plan \(t / 5), progress \(p), answer with plan \(a)")
        #expect(d.cards.count == 20_000)
    }
}
