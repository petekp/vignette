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
    enum Role: Hashable {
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

        struct ID: Hashable {
            let role: Role
            let text: String
        }

        var id: ID { ID(role: role, text: text) }
    }

    static let height: CGFloat = 28
    static let padding: CGFloat = 12
    /// Words fade from `padding` to this far before the button's edge.
    static let margin: CGFloat = 2
    static let spinnerWidth: CGFloat = 16
    static let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
    private static let leads = ["Send", "Change to"], leadWidths = Dictionary(uniqueKeysWithValues: leads.map { ($0, measured($0)) })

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

    func opacity(of id: Item.ID) -> CGFloat { min(1, max(0, items.first { $0.id == id }?.opacity ?? 0)) }

    /// How far an item's leading edge is from the button's.
    func x(of item: Item) -> CGFloat {
        switch item.role {
        case .lead: Self.padding
        case .rest(let lead): Self.padding + (Self.leadWidths[lead] ?? 0)
        case .whole, .spinner: (width - item.width) / 2
        }
    }
}

/// The title's way to its rest, worked out when it changes: a step for each refresh.
struct SendTitleRun {
    static let step = 1.0 / 120
    /// Longer than any way.
    private static let mostSteps = 600

    let start: CFTimeInterval
    let steps: [SendTitleMotion]
    let rest: SendTitleMotion
    private let motion: Double, fades: Double

    init(_ title: SendTitleMotion, from start: CFTimeInterval = 0, motion: Double = 0, fades: Double = 0) {
        var steps: [SendTitleMotion] = [], next = title
        while !next.isAtRest, steps.count < Self.mostSteps {
            steps.append(next)
            next.step(Self.step, motion: motion, fades: fades)
        }
        next.settle()
        (self.start, self.steps, rest, self.motion, self.fades) = (start, steps, next, motion, fades)
    }

    func title(at time: CFTimeInterval) -> SendTitleMotion {
        let passed = max(0, time - start), index = Int(passed / Self.step)
        guard steps.indices.contains(index) else { return rest }
        var title = steps[index]
        title.step(passed - Double(index) * Self.step, motion: motion, fades: fades)
        return title
    }
}

struct DecisionSendButton: NSViewRepresentable {
    enum Look { case quiet, ready, warning }

    let face: SendTitleMotion.Face
    let look: Look
    let action: () -> Void

    func makeNSView(context: Context) -> SendButtonView { SendButtonView(face, look) }

    func updateNSView(_ view: SendButtonView, context: Context) {
        view.onPress = action
        view.show(face, look, isEnabled: context.environment.isEnabled)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SendButtonView, context: Context) -> CGSize? { nsView.restSize }
}
