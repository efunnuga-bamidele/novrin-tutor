import Foundation
import Testing
@testable import TutorCore

/// Asks Apple's model on this Mac about the invented plants. Only with `NOVRIN_REAL_MODEL=1`, because not every Mac has it and it takes a while.
@Suite(.serialized) struct RealModelTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["NOVRIN_REAL_MODEL"] != nil)) func writes() async throws {
        let w = Writers.system()
        print("STATE", w.state, w.state.words ?? "")
        guard w.state == .ready else { return }
        let d = Sample.document(day: Day(2026, 12, 30)!, at: 1_798_628_400), p = d.passages(of: d.materials[0].id)[0]
        for k in Suggest.What.allCases {
            let t = ContinuousClock.now
            do {
                let found = try await Suggest.drafts(k, p, course: 1, by: w)
                print("REAL", k, found.count, "in", ContinuousClock.now - t)
                for f in found { print("   ", f.thing, f.warnings); #expect(f.origin == .model) }
            } catch { print("REAL", k, "error", error.localizedDescription) }
        }
        for e in Explain.allCases { do { print("REAL", e, try await Suggest.ask(w, e.request(p, asked: "Stomata", right: "tiny openings in the leaf"), sofar: { _ in })) } catch { print("REAL", e, "error", error.localizedDescription) } }
    }
}
