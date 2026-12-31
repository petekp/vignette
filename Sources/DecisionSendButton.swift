import AppKit
import SwiftUI

/// What the decision rail's Send says, and how it gets from one title to the next: "Send", or "Change to",
/// stays in its place while the title goes on starting with it, and the words after it come in and go out
/// where the button's edge uncovers them. Words come in once those they would stand on have gone. Every
/// spring keeps its speed when the title changes again on the way.
struct SendTitleMotion {
    enum Face: Equatable {
        case title(String)
        case sending
    }

    /// Where an item sits in the button.
    enum Role: Equatable {
        /// "Send" or "Change to", at the button's leading padding.
        case lead
        /// The words after `lead`, from where it ends.
        case rest(lead: String)
        /// A title that starts with neither, in the middle.
        case whole
        case spinner
    }

    struct Item: Equatable, Identifiable {
        let role: Role
        let text: String
        let width: CGFloat
        fileprivate(set) var opacity: CGFloat = 0
        fileprivate var velocity: CGFloat = 0
        fileprivate(set) var stays = true

        var id: String { "\(role) \(text)" }
    }

    /// One item as it is drawn: how far its leading edge is from the button's, and where it fades, in its own points.
    struct Drawn: Equatable, Identifiable {
        let item: Item
        let x: CGFloat
        let opacity: CGFloat
        /// Fully clear up to the first and past the last, and fully drawn between the middle two.
        let fade: (CGFloat, CGFloat, CGFloat, CGFloat)?

        var id: String { item.id }

        static func == (a: Self, b: Self) -> Bool { a.item == b.item && a.x == b.x && a.opacity == b.opacity }
    }

    static let height: CGFloat = 28
    static let padding: CGFloat = 12
    /// Words are gone this far before the button's edge.
    static let margin: CGFloat = 2
    static let spinnerWidth: CGFloat = 16
    static let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
    private static let leads = ["Send", "Change to"]

    private static let widthDuration = 0.3, widthBounce = 0.12, inDuration = 0.22, outDuration = 0.1
    /// Words that are going hold back the ones after them until they are this faint.
    private static let faint: CGFloat = 0.1
    /// How faint the words that go are when the next take their place at once, with Reduce Motion.
    static let swap: CGFloat = 0.3

    private(set) var items: [Item]
    private(set) var width: CGFloat
    private var widthVelocity: CGFloat = 0
    private var target: CGFloat

    init(_ face: Face) {
        items = Self.items(of: face)
        for index in items.indices { items[index].opacity = 1 }
        target = Self.width(of: items)
        width = target
    }

    private static func measured(_ text: String) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: font]).width
    }

    private static func items(of face: Face) -> [Item] {
        guard case .title(let title) = face else { return [Item(role: .spinner, text: "", width: spinnerWidth)] }
        guard let lead = leads.first(where: { title == $0 || title.hasPrefix($0 + " ") }) else {
            return [Item(role: .whole, text: title, width: measured(title))]
        }
        let rest = String(title.dropFirst(lead.count)), leadItem = Item(role: .lead, text: lead, width: measured(lead))
        return rest.isEmpty ? [leadItem] : [leadItem, Item(role: .rest(lead: lead), text: rest, width: measured(rest))]
    }

    private static func width(of items: [Item]) -> CGFloat { 2 * padding + items.reduce(0) { $0 + $1.width } }

    mutating func show(_ face: Face) {
        let wanted = Self.items(of: face)
        for index in items.indices { items[index].stays = wanted.contains { $0.id == items[index].id } }
        items += wanted.filter { new in !items.contains { $0.id == new.id } }
        target = Self.width(of: wanted)
    }

    /// Moves everything on by `dt` seconds. `motion` scales the width's time and `fades` the words'; 0 is at once.
    mutating func step(_ dt: Double, motion: Double, fades: Double) {
        guard motion > 0 else { return swap(dt, fades: fades) }
        (width, widthVelocity) = Self.step(width, widthVelocity, to: target, Self.widthDuration * motion, bounce: Self.widthBounce, dt)
        for index in items.indices where !items[index].stays { fade(index, to: 0, Self.outDuration * fades, dt) }
        items.removeAll { !$0.stays && $0.opacity < 0.004 }
        for index in items.indices where items[index].stays {
            let waits = items.contains { !$0.stays && $0.opacity > Self.faint && Self.overlap($0, items[index]) }
            fade(index, to: waits ? 0 : 1, (waits ? Self.outDuration : Self.inDuration) * fades, dt)
        }
    }

    /// The words that go fade first. The width and the next words then change in one frame, so none is empty or holds two titles.
    private mutating func swap(_ dt: Double, fades: Double) {
        for index in items.indices where !items[index].stays { fade(index, to: 0, Self.outDuration * fades, dt) }
        items.removeAll { !$0.stays && $0.opacity <= Self.swap }
        let waits = items.contains { !$0.stays }
        if !waits { (width, widthVelocity) = (target, 0) }
        for index in items.indices where items[index].stays && !(waits && items[index].opacity == 0) {
            items[index].opacity = max(Self.swap, items[index].opacity)
            fade(index, to: 1, Self.inDuration * fades, dt)
        }
    }

    private mutating func fade(_ index: Int, to target: CGFloat, _ duration: Double, _ dt: Double) {
        (items[index].opacity, items[index].velocity) = Self.step(items[index].opacity, items[index].velocity, to: target, duration, bounce: 0, dt)
    }

    /// Whether two items stand on each other: all do but a lead and the words after it.
    private static func overlap(_ a: Item, _ b: Item) -> Bool {
        a.role != .rest(lead: b.text) && b.role != .rest(lead: a.text)
    }

    private static func step(_ value: CGFloat, _ velocity: CGFloat, to target: CGFloat, _ duration: Double, bounce: Double,
                             _ dt: Double) -> (CGFloat, CGFloat) {
        guard duration > 0 else { return (target, 0) }
        let next = Tween.spring(value: value, velocity: velocity, target: target, omega: Tween.omega(swiftUI: duration), damping: 1 - bounce, dt: dt)
        return (next.value, next.velocity)
    }

    var isAtRest: Bool {
        Tween.settled(value: width, velocity: widthVelocity, target: target)
            && items.allSatisfy { $0.stays && Tween.settled(value: $0.opacity, velocity: $0.velocity, target: 1) }
    }

    mutating func settle() { step(0, motion: 0, fades: 0) }

    var drawn: [Drawn] {
        items.map { item in
            Drawn(item: item, x: x(of: item), opacity: min(1, max(0, item.opacity)), fade: fade(of: item))
        }
    }

    private func x(of item: Item) -> CGFloat {
        switch item.role {
        case .lead: Self.padding
        case .rest(let lead): Self.padding + Self.measured(lead)
        case .whole, .spinner: (width - item.width) / 2
        }
    }

    private func fade(of item: Item) -> (CGFloat, CGFloat, CGFloat, CGFloat)? {
        let edge = width - x(of: item), far = CGFloat.greatestFiniteMagnitude
        switch item.role {
        case .lead, .rest:
            return edge - Self.padding >= item.width ? nil : (-far, -far, edge - Self.padding, edge - Self.margin)
        case .whole:
            let left = -x(of: item)
            return left <= -Self.padding ? nil : (left + Self.margin, left + Self.padding, edge - Self.padding, edge - Self.margin)
        case .spinner:
            return nil
        }
    }
}

/// Runs the motion on the display's refreshes while there is any.
@MainActor
private final class SendTitleClock: ObservableObject {
    @Published private(set) var title: SendTitleMotion
    private var face: SendTitleMotion.Face
    private var link: ScreenLink?
    private var last: CFTimeInterval?

    init(_ face: SendTitleMotion.Face) {
        self.face = face
        title = SendTitleMotion(face)
    }

    func show(_ face: SendTitleMotion.Face) {
        guard face != self.face else { return }
        self.face = face
        title.show(face)
        if NSScreen.screens.isEmpty { return title.settle() }
        guard link == nil else { return }
        last = CACurrentMediaTime()
        link = ScreenLink(self, #selector(refreshed), name: "decision-send")
    }

    func stop() {
        link?.invalidate()
        link = nil
        if !title.isAtRest { title.settle() }
    }

    @objc private func refreshed(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        var next = title
        next.step(now - (last ?? now), motion: Settings.shared.motionScale, fades: Settings.shared.fadeScale)
        last = now
        title = next
        if next.isAtRest { stop() }
    }
}

struct DecisionSendButton: View {
    enum Look { case quiet, ready, warning }

    let face: SendTitleMotion.Face
    let look: Look
    let enabled: Bool
    let action: () -> Void
    @StateObject private var clock: SendTitleClock
    @Environment(\.colorScheme) private var colorScheme

    private static let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)

    init(face: SendTitleMotion.Face, look: Look, enabled: Bool, action: @escaping () -> Void) {
        self.face = face
        self.look = look
        self.enabled = enabled
        self.action = action
        _clock = StateObject(wrappedValue: SendTitleClock(face))
    }

    private var fill: Color {
        switch look {
        case .quiet: .primary.opacity(colorScheme == .dark ? 0.13 : 0.1)
        case .ready: .accentColor
        case .warning: Color(nsColor: .systemRed)
        }
    }

    private var words: Color {
        guard look == .quiet else { return .white }
        return colorScheme == .dark ? .white.opacity(0.6) : .black.opacity(0.5)
    }

    var body: some View {
        let title = clock.title
        Button(action: action) {
            ZStack(alignment: .leading) {
                ForEach(title.drawn) { drawn in
                    part(drawn).frame(width: drawn.item.width, alignment: .leading)
                        .mask { Fade(stops: drawn.fade, width: drawn.item.width) }
                        .opacity(drawn.opacity)
                        .offset(x: drawn.x)
                }
            }
            .frame(width: title.width, height: SendTitleMotion.height, alignment: .leading)
            .foregroundStyle(words)
            .background(fill)
            .animation(Anim.spring(0.25 * Settings.shared.fadeScale), value: look)
            .clipShape(Self.shape)
            .contentShape(Self.shape)
        }
        .buttonStyle(FilledStyle())
        .disabled(!enabled)
        .accessibilityLabel(spoken)
        .onChange(of: face) { clock.show(face) }
        .onDisappear { clock.stop() }
    }

    /// The plain style dims a disabled button at once, while `look` changes on a fade.
    private struct FilledStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.opacity(configuration.isPressed ? 0.8 : 1)
        }
    }

    private var spoken: String {
        if case .title(let words) = face { words } else { "Sending" }
    }

    @ViewBuilder private func part(_ drawn: SendTitleMotion.Drawn) -> some View {
        if drawn.item.role == .spinner {
            ProgressView().controlSize(.small).tint(.white)
        } else {
            Text(drawn.item.text).font(Font(SendTitleMotion.font as CTFont)).lineLimit(1).fixedSize()
        }
    }

    /// Fades words out towards the button's edges.
    private struct Fade: View {
        let stops: (CGFloat, CGFloat, CGFloat, CGFloat)?
        let width: CGFloat

        /// A gradient the window server draws. A `Canvas` here had the words painted again at each step.
        var body: some View {
            LinearGradient(stops: gradient, startPoint: .leading, endPoint: .trailing).padding(-SendTitleMotion.padding)
        }

        private var gradient: [Gradient.Stop] {
            guard let stops else { return [.init(color: .black, location: 0), .init(color: .black, location: 1)] }
            let span = width + 2 * SendTitleMotion.padding
            return [(stops.0, 0), (stops.1, 1), (max(stops.1, stops.2), 1), (max(stops.1, stops.3), 0)].map { place, alpha in
                .init(color: .black.opacity(alpha), location: min(1, max(0, (place + SendTitleMotion.padding) / span)))
            }
        }
    }
}
