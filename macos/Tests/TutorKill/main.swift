#if DEBUG
import Foundation
import TutorCore

// Answers cards without end and says after each one that it is on the disk. The test kills it.
let keeper = Keeper(folder: URL(fileURLWithPath: CommandLine.arguments[1]))
var d: Document
switch keeper.load() {
case .fresh: d = Sample.document(day: Day(2026, 12, 30)!, at: 1_798_628_400)
case .document(let x): d = x
default: exit(3)
}
var n = 0
while n < 100_000 {
    n += 1
    try d.answer(Side(d.cards[n % d.cards.count].id, 0), .good, day: Day(2026, 12, 30)!, at: 1_798_628_400 + n, seconds: 1)
    try keeper.save(d, revision: n)
    print(d.log.count)
    fflush(stdout)
}
#endif
