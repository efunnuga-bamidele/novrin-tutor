import NovrinUI
import SwiftUI

extension Emblem {
    /// The app itself: two cards, one turned to the other, with a spark; clear at 16 pixels too.
    static let app = Emblem(light: 0xDCCBFF, middle: 0x6A3FE6, dark: 0x25107A, body: square, marks: [
        .init("M60 92l70-20 24 78-70 20Z", stroke: 13), .init("M146 78h34v80", stroke: 12, opacity: 0.75), .init("M106 98l6 16 16 6-16 6-6 16-6-16-16-6 16-6Z"),
    ])
    static let today = Emblem(light: 0xDCCBFF, middle: 0x6A3FE6, dark: 0x25107A, body: circle, marks: [.init("M66 96l64-18 22 72-64 18Z", stroke: 12), .init("M142 82h34v74", stroke: 11, opacity: 0.8)])
    static let courses = Emblem(light: 0xB8FFF2, middle: 0x1F9C90, dark: 0x0A4650, body: square, marks: [.init("M120 84c-16-12-38-15-62-12v88c24-3 46 0 62 12 16-12 38-15 62-12V72c-24-3-46 0-62 12Z", stroke: 12), .init("M120 86v84", stroke: 11, opacity: 0.8)])
    static let quiz = Emblem(light: 0xFFE3A5, middle: 0xD9711D, dark: 0x5C200B, body: diamond, marks: [.init("M98 100a22 22 0 1 1 32 20c-8 4-10 8-10 16", stroke: 14), .init("M120 158a9 9 0 1 0 .1 0Z")])
    static let progress = Emblem(light: 0xCFFFB8, middle: 0x3F9A4A, dark: 0x123F22, body: folded, marks: [.init("M72 160v-34M104 160v-54M136 160v-40M168 160V84", stroke: 15)])
}
extension Section {
    var emblem: Emblem { switch self { case .today: .today; case .courses: .courses; case .quiz: .quiz; case .progress: .progress; case .settings: .settings } }
    var palette: Palette { switch self { case .today: .violet; case .courses: .teal; case .quiz: .orange; case .progress: .green; case .settings: .indigo } }
}
