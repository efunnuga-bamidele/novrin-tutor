import Foundation
@testable import TutorCore

let zone = TimeZone(identifier: "Europe/Berlin")!
let today = Day(2026, 12, 30)!
let noon = 1_798_628_400
func folder() -> URL { let u = FileManager.default.temporaryDirectory.appendingPathComponent("novrin-tutor-test-\(UUID().uuidString)", isDirectory: true); try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }
func drop(_ u: URL) { try? FileManager.default.removeItem(at: u) }
func isClose(_ a: Double, _ b: Double, _ e: Double = 1e-4) -> Bool { abs(a - b) <= e }
func passage(_ s: String, heading: String = "") -> Passage { Passage(id: 9, material: 8, number: 1, heading: heading, text: s) }
/// A model that says what it is told.
struct Fake: Writer {
    var state = ModelState.ready
    let says: @Sendable (Request) throws -> String
    var hangs = false
    func write(_ r: Request) -> AsyncThrowingStream<String, any Error> {
        AsyncThrowingStream { out in do { out.yield(try says(r)); if !hangs { out.finish() } } catch { out.finish(throwing: error) } }
    }
}
