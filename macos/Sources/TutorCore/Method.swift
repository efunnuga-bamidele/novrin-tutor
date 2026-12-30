import Foundation

/// FSRS-6 with its published standard weights: github.com/open-spaced-repetition (MIT licence), written anew. See docs/design.md.
public struct Method: Sendable {
    static let w = [0.212, 1.2931, 2.3065, 8.2956, 6.4133, 0.8334, 3.0194, 0.001, 1.8722, 0.1666, 0.796, 1.4835, 0.0614, 0.2629, 1.6483, 0.6014, 1.8729, 0.5425, 0.0912, 0.0658, 0.1542]
    static let factor = pow(0.9, -1 / w[20]) - 1
    static let longest = 36_500, least = 0.001
    /// Seconds.
    static let first = [60, 600], again = [600]
    /// The part that should still be known.
    public let wanted: Double
    /// Moves long intervals a little.
    let spreads: Bool
    public init(wanted: Int, spreads: Bool = true) { (self.wanted, self.spreads) = (Double(min(max(wanted, 80), 95)) / 100, spreads) }

    public static func chance(_ stability: Double, days: Int) -> Double { pow(1 + factor * Double(max(0, days)) / stability, -w[20]) }
    /// How likely it is known on this day. Nil before the first answer.
    public static func chance(_ m: Memory, on day: Day) -> Double? {
        guard let s = m.stability, let l = m.last else { return nil }
        return chance(s, days: day.number - l.number)
    }

    private static func startDifficulty(_ g: Double) -> Double { w[4] - exp(w[5] * (g - 1)) + 1 }
    private static func kept(_ d: Double) -> Double { min(max(d, 1), 10) }
    private static func nextDifficulty(_ d: Double, _ g: Double) -> Double { kept(w[7] * startDifficulty(4) + (1 - w[7]) * (d - w[6] * (g - 3) * (10 - d) / 9)) }
    private static func sameDay(_ s: Double, _ g: Double) -> Double {
        let c = exp(w[17] * (g - 3 + w[18])) * pow(s, -w[19])
        return max(least, s * (g >= 2 ? max(c, 1) : c))
    }
    private static func nextStability(_ s: Double, _ d: Double, _ r: Double, _ g: Grade) -> Double {
        if g == .again { return max(least, min(w[11] * pow(d, -w[12]) * (pow(s + 1, w[13]) - 1) * exp(w[14] * (1 - r)), s / exp(w[17] * w[18]))) }
        return max(least, s * (1 + exp(w[8]) * (11 - d) * pow(s, -w[9]) * (exp(w[10] * (1 - r)) - 1) * (g == .hard ? w[15] : 1) * (g == .easy ? w[16] : 1)))
    }
    func days(_ stability: Double) -> Int {
        let x = stability / Self.factor * (pow(wanted, -1 / Self.w[20]) - 1)
        return x >= Double(Self.longest) ? Self.longest : max(1, Int(x.rounded(.toNearestOrEven)))
    }
    /// The published ranges; which day in them follows from the seed.
    func spread(_ n: Int, seed: UInt64) -> Int {
        guard spreads, Double(n) >= 2.5 else { return n }
        var delta = 1.0
        for (a, b, f) in [(2.5, 7, 0.15), (7, 20, 0.1), (20, Double.infinity, 0.05)] { delta += f * max(min(Double(n), b) - a, 0) }
        let high = min(Int((Double(n) + delta).rounded(.toNearestOrEven)), Self.longest), low = min(max(2, Int((Double(n) - delta).rounded(.toNearestOrEven))), high)
        var dice = Dice(seed)
        return min(low + Int(dice.part() * Double(high - low + 1)), high)
    }

    /// The memory after an answer. The same input always gives the same result, so a button can say what it will do.
    public func after(_ m: Memory, _ g: Grade, day: Day, at: Int, seed: UInt64) -> Memory {
        var n = m
        let grade = Double(g.rawValue)
        // Never before the last answer, whatever the clock says
        let day = max(day, m.last ?? day), passed = m.last.map { day.number - $0.number } ?? 0
        if let s = m.stability, let d = m.difficulty {
            n.stability = passed < 1 ? Self.sameDay(s, grade) : Self.nextStability(s, d, Self.chance(s, days: passed), g)
            n.difficulty = Self.nextDifficulty(d, grade)
        } else {
            n.stability = Self.w[g.rawValue - 1]
            n.difficulty = Self.kept(Self.startDifficulty(grade))
        }
        n.last = day
        n.count += 1
        n.away = nil
        func known() { (n.phase, n.step, n.back, n.wait) = (.known, 0, nil, nil); n.interval = spread(days(n.stability!), seed: seed &* 0x1_0000_01B3 &+ UInt64(n.count)) }
        func wait(_ seconds: Int, step: Int, _ p: Memory.Phase) { (n.phase, n.step, n.back, n.wait, n.interval) = (p, step, at + seconds, seconds, 0) }
        switch m.phase {
        case .known:
            if g == .again { n.lapses += 1; wait(Self.again[0], step: 0, .relearning) } else { known() }
        case .new, .learning, .relearning:
            let steps = m.phase == .relearning ? Self.again : Self.first, phase = m.phase == .relearning ? Memory.Phase.relearning : .learning
            switch g {
            case .again: wait(steps[0], step: 0, phase)
            case .hard: wait(m.step == 0 ? (steps.count == 1 ? steps[0] * 3 / 2 : (steps[0] + steps[1]) / 2) : steps[min(m.step, steps.count - 1)], step: m.step, phase)
            case .good: if m.step + 1 >= steps.count { known() } else { wait(steps[m.step + 1], step: m.step + 1, phase) }
            case .easy: known()
            }
        }
        return n
    }
    public static func seed(_ card: ID, _ side: Int) -> UInt64 { UInt64(truncatingIfNeeded: card) << 1 | UInt64(side & 1) }
}
