import NovrinUI
import TutorCore
import SwiftUI

/// Names that two modules have; here these are meant.
typealias State = SwiftUI.State
typealias Text = SwiftUI.Text
typealias Settings = TutorCore.Settings
typealias Document = TutorCore.Document
typealias Card = TutorCore.Card
typealias Method = TutorCore.Method
typealias ID = TutorCore.ID

/// Work that takes a while or waits for the disk gets a thread of its own, so that neither the window nor other tasks wait for it.
func apart<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
    try await withCheckedThrowingContinuation { (c: CheckedContinuation<T, any Error>) in
        let t = Thread { c.resume(with: Swift.Result { try body() }) }
        t.stackSize = 8 << 20
        t.qualityOfService = .userInitiated
        t.start()
    }
}

/// The colours of the panes. The window around them keeps the family's colours; the panes are paper in light and dark glass in dark.
struct Skin: Equatable {
    let isLight: Bool
    static let light = Skin(isLight: true), dark = Skin(isLight: false)
    var ink: Color { isLight ? Tone.ink : .white }
    var soft: Color { isLight ? Tone.inkSecondary : .white.opacity(0.78) }
    var faint: Color { isLight ? Tone.ink.opacity(0.1) : .white.opacity(0.15) }
    var alarm: Color { isLight ? Color(hex: 0xA84300) : Tone.warning }
    var good: Color { isLight ? Color(hex: 0x23703A) : Color(hex: 0xB6FF9A) }
    func accent(_ p: Palette) -> Color { isLight ? p.main : p.bright }
}
private struct SkinKey: EnvironmentKey { static let defaultValue = Skin.dark }
extension EnvironmentValues { var skin: Skin { get { self[SkinKey.self] } set { self[SkinKey.self] = newValue } } }

struct Pane<Content: View>: View {
    var title: String?
    @ViewBuilder let content: Content
    @Environment(\.skin) private var skin
    @Environment(\.palette) private var palette
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(skin.soft).accessibilityAddTraits(.isHeader) }
            content
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .topLeading).foregroundStyle(skin.ink)
        .background { if skin.isLight { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Tone.paper) } else { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(palette.dark.opacity(0.5)).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.07))).overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Tone.edge)) } }
        .environment(\.colorScheme, skin.isLight ? .light : .dark).tint(skin.accent(palette))
    }
}
struct Note: View {
    let text: String
    @Environment(\.skin) private var skin
    init(_ text: String) { self.text = text }
    var body: some View { Text(verbatim: text).font(.system(size: 12.5)).foregroundStyle(skin.soft).fixedSize(horizontal: false, vertical: true) }
}
struct PaneButton: ViewModifier {
    @Environment(\.skin) private var skin
    func body(content: Self.Content) -> some View { if skin.isLight { content.buttonStyle(PaperButton()) } else { content.buttonStyle(.chip) } }
}
/// The one thing to do next.
struct MainButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.palette) private var palette
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold)).lineLimit(1).foregroundStyle(.white).padding(.horizontal, 16).frame(height: 32)
            .background(configuration.isPressed ? palette.deep : palette.main, in: .rect(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.white.opacity(0.35))).opacity(enabled ? 1 : 0.45)
    }
}
/// A small picture as a button, with its name for VoiceOver.
struct IconButton: View {
    let name: String, icon: String
    let action: () -> Void
    @Environment(\.skin) private var skin
    init(_ name: String, _ icon: String, action: @escaping () -> Void) { (self.name, self.icon, self.action) = (name, icon, action) }
    var body: some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(skin.soft).frame(width: 24, height: 24).contentShape(.rect) }
            .buttonStyle(.plain).help(name).accessibilityLabel(name)
    }
}

/// Something that lasts until it is put right, or is dismissed.
struct Banner: View {
    let text: String
    var dismiss: (() -> Void)?
    @Environment(\.palette) private var palette
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Tone.warning).accessibilityHidden(true)
            Text(verbatim: text).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let dismiss { Button("Dismiss", action: dismiss).buttonStyle(.chip) }
        }
        .padding(.horizontal, 16).padding(.vertical, 10).background(palette.dark.opacity(0.65), in: .rect(cornerRadius: 12)).padding(.horizontal, 24)
    }
}
/// Something that is wrong, or to be looked at, right where it belongs.
struct Hint: View {
    let text: String
    var isBad = true
    @Environment(\.skin) private var skin
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: isBad ? "exclamationmark.triangle.fill" : "info.circle").accessibilityHidden(true)
            Text(verbatim: text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 13, weight: .medium)).foregroundStyle(isBad ? skin.alarm : skin.soft)
    }
}

/// A page's heading and its panes.
struct Scroll<Content: View>: View {
    let title: String
    var note: String?
    @ViewBuilder let content: Content
    var body: some View {
        // The width does not depend on whether there is a scroll bar: otherwise the bar makes the content narrower and so less high, needs to go, comes back, and the window never comes to rest
        GeometryReader { g in
            let width = max(200, min(980, g.size.width - 56))
            ScrollView {
                VStack(spacing: 14) {
                    PageHead(title, note: note).padding(.bottom, 4)
                    content
                }
                .frame(width: width).padding(.bottom, 28).padding(.leading, max(28, (g.size.width - width) / 2)).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
/// A labelled setting; the control has the same name for VoiceOver.
struct SettingLine<Control: View>: View {
    let title: String
    var note: String?
    @ViewBuilder let control: Control
    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.system(size: 14, weight: .medium))
                if let note { Note(note) }
            }
            Spacer(minLength: 8)
            control
        }
        .frame(minHeight: 34)
    }
}
// MARK: Fields

struct FieldBox: ViewModifier {
    var isBad = false, isFocused = false
    @Environment(\.skin) private var skin
    func body(content: Self.Content) -> some View {
        content.textFieldStyle(.plain).font(.system(size: 13.5)).padding(.horizontal, 9).padding(.vertical, 6.5)
            .background(skin.ink.opacity(0.06), in: .rect(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(isBad ? skin.alarm : skin.ink.opacity(isFocused ? 0.5 : 0.2), lineWidth: isBad ? 1.6 : 1))
    }
}
/// A label over its control.
struct Labelled<Control: View>: View {
    let title: String
    @ViewBuilder let control: Control
    @Environment(\.skin) private var skin
    init(_ title: String, @ViewBuilder control: () -> Control) { (self.title, self.control) = (title, control()) }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: title).font(.system(size: 11.5, weight: .medium)).foregroundStyle(skin.soft).lineLimit(1).accessibilityHidden(true)
            control
        }
    }
}
/// A menu that shows what is chosen.
struct Choice<T: Hashable>: View {
    let title: String, all: [(T, String)], value: T
    let change: (T) -> Void
    init(_ title: String, _ all: [(T, String)], _ value: T, change: @escaping (T) -> Void) { (self.title, self.all, self.value, self.change) = (title, all, value, change) }
    var body: some View {
        Picker(title, selection: Binding { value } set: { if $0 != value { change($0) } }) { ForEach(all, id: \.0) { Text(verbatim: $0.1).tag($0.0) } }
            .labelsHidden().pickerStyle(.menu).accessibilityLabel(title)
    }
}
// MARK: Fields of a form

/// Text for the form. When it is too long nothing is cut: the field says so, and the form cannot be used until it is shorter.
struct TextLine: View {
    let title: String
    var example = ""
    @Binding var text: String
    var most = Limits.text
    var lines = 1...1
    @State private var key = UUID()
    @FocusState private var isFocused: Bool
    @Environment(\.skin) private var skin
    @Environment(TutorModel.self) private var model
    init(_ title: String, _ text: Binding<String>, example: String = "", most: Int = Limits.text, lines: ClosedRange<Int> = 1...1) { (self.title, _text, self.example, self.most, self.lines) = (title, text, example, most, lines) }
    private func look() { let new = text.count > most ? title : nil; if model.unread[key] != new { model.unread[key] = new } }
    var body: some View {
        let isLong = text.count > most
        VStack(alignment: .leading, spacing: 4) {
            TextField(title, text: Binding { text } set: { if $0 != text { model.isTouched = true }; text = $0; look() }, prompt: Text(verbatim: example).foregroundStyle(skin.soft.opacity(0.75)), axis: lines.upperBound > 1 ? .vertical : .horizontal)
                .lineLimit(lines).focused($isFocused).modifier(FieldBox(isBad: isLong, isFocused: isFocused)).accessibilityLabel(title)
            if isLong { Hint(text: "\(text.count - most) characters too long. At most \(most) fit.") }
        }
        .onChange(of: text, initial: true) { look() }
        .onDisappear { model.unread[key] = nil }
    }
}
/// A line of a list with its two buttons.
struct Row<Content: View>: View {
    let name: String
    var edit: (() -> Void)?, delete: (() -> Void)?
    @ViewBuilder let content: Content
    @Environment(\.skin) private var skin
    var body: some View {
        HStack(spacing: 10) {
            content.font(.system(size: 13.5))
            if let edit { IconButton("Change \(name)", "pencil", action: edit) }
            if let delete { IconButton("Remove \(name)", "trash", action: delete) }
        }
        .frame(minHeight: 28).overlay(alignment: .bottom) { Rectangle().fill(skin.faint).frame(height: 1).offset(y: 5) }
    }
}
/// The first lines of a long list.
struct Longer<T: Identifiable, Line: View>: View {
    let all: [T]
    var step = 40
    @ViewBuilder let line: (T) -> Line
    @State private var most = 0
    var body: some View {
        let n = max(step, most)
        ForEach(all.prefix(n)) { line($0) }
        if all.count > n { HStack { Note("\(n) of \(all.count)"); Spacer(); Button("Show 200 More") { most = n + 200 }.modifier(PaneButton()) } }
    }
}
/// The names of buttons beside each other; they go to the next line when there is no room.
struct Flow: Layout {
    var gap: CGFloat = 8
    private func lay(_ width: CGFloat, _ views: Subviews) -> (size: CGSize, at: [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, high: CGFloat = 0, wide: CGFloat = 0, at: [CGPoint] = []
        for v in views {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { (x, y) = (0, y + high + gap); high = 0 }
            at.append(CGPoint(x: x, y: y))
            x += s.width + gap
            (high, wide) = (max(high, s.height), max(wide, x - gap))
        }
        return (CGSize(width: wide, height: y + high), at)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { lay(proposal.width ?? 600, subviews).size }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, lay(b.width, subviews).at) { v.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) }
    }
}
